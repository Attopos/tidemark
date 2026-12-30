import SwiftUI
import SwiftData

enum PresetType: String, CaseIterable, Identifiable {
    case template, recurring, instalment
    var id: String { rawValue }

    var title: String {
        switch self {
        case .template: return tr("Template")
        case .recurring: return tr("Recurring")
        case .instalment: return tr("Instalments")
        }
    }

    init(_ preset: RecordPreset) {
        if preset.schedule == nil { self = .template }
        else if preset.occurrenceLimit != nil { self = .instalment }
        else { self = .recurring }
    }
}

struct PresetsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \RecordPreset.createdAt) private var presets: [RecordPreset]
    @Query private var accounts: [Account]

    @State private var editing: RecordPreset?
    @State private var creating: PresetType?
    @State private var deleting: (preset: RecordPreset, name: String)?
    @State private var recordedToast: String?
    @State private var toastTask: Task<Void, Never>?
    var showsDone = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsDone {
                ModalBar(title: tr("Periodic Records"), leading: .close) {
                    addMenu
                }
            } else {
                HStack {
                    Spacer()
                    addMenu
                }
            }
            if let recordedToast {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(FlowPalette.income)
                    Text(recordedToast)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(DS.textPrimary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .surfaceCard(radius: 18)
                .padding(.horizontal, showsDone ? ModalBar<EmptyView, EmptyView>.margin : 0)
                .transition(.opacity)
            }
            if presets.isEmpty {
                EmptyStateView(
                    icon: "calendar.badge.clock",
                    title: tr("No periodic records or templates yet.")
                )
                .surfaceCard(radius: DS.radiusCard)
                .padding(.horizontal, showsDone ? ModalBar<EmptyView, EmptyView>.margin : 0)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach([PresetType.recurring, .instalment, .template]) { type in
                            let group = presets.filter { PresetType($0) == type }
                            if !group.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(type.title)
                                        .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(DS.textSecondary)
                                        .padding(.leading, 4)
                                    FormCard {
                                        ForEach(Array(group.enumerated()), id: \.element.id) { index, item in
                                            if index > 0 { FormDivider(inset: 60) }
                                            row(item, type: type)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, showsDone ? ModalBar<EmptyView, EmptyView>.margin : 0)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(minWidth: showsDone ? 520 : nil, minHeight: showsDone ? 540 : nil)
        .background(showsDone ? DS.page : Color.clear)
        .sheet(item: $editing) {
            PresetEditor(preset: $0, type: PresetType($0))
                #if os(iOS)
                .presentationDragIndicator(.visible)
                #endif
        }
        .sheet(item: $creating) {
            PresetEditor(preset: nil, type: $0)
                #if os(iOS)
                .presentationDragIndicator(.visible)
                #endif
        }
        .confirmationDialog(
            deleting.map { trf("Delete “%@”?", $0.name) } ?? tr("Delete"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button(tr("Delete"), role: .destructive) {
                let target = deleting?.preset
                deleting = nil
                if let target, !target.isDeleted, target.modelContext != nil {
                    Haptics.medium()
                    context.delete(target)
                    try? context.save()
                }
            }
            Button(tr("Cancel"), role: .cancel) { deleting = nil }
        }
    }

    private var addMenu: some View {
        Menu {
            ForEach(PresetType.allCases) { type in
                Button(type.title) { creating = type }
            }
        } label: {
            RoundIcon(symbol: "plus", active: true)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(tr("Add"))
    }

    private func subtitle(_ preset: RecordPreset, type: PresetType) -> String {
        var parts: [String] = []
        let fromName = accounts.first { $0.id == preset.accountID }?.name
        let toName = accounts.first { $0.id == preset.transferAccountID }?.name
        if let fromName, let toName {
            parts.append("\(fromName) → \(toName)")
        } else if let fromName {
            parts.append(fromName)
        }
        if let frequency = preset.schedule {
            parts.append(frequency.displayName)
            if let limit = preset.occurrenceLimit {
                parts.append(trf("%d of %d done", max(0, preset.generatedThrough + 1), limit))
            }
            if preset.isActive, let next = PresetScheduler.occurrence(
                preset.generatedThrough + 1, start: preset.startDate, frequency: frequency,
                endDate: preset.endDate, limit: preset.occurrenceLimit) {
                parts.append("\(tr("Next")) \(Fmt.compactDate(next))")
            } else if !preset.isActive {
                parts.append(type == .instalment && preset.generatedThrough + 1 >= (preset.occurrenceLimit ?? 0)
                             ? tr("Finished") : tr("Paused"))
            }
        }
        return parts.joined(separator: " · ")
    }

    private func recordNow(_ preset: RecordPreset) {
        let from = accounts.first { $0.id == preset.accountID }
        let to = accounts.first { $0.id == preset.transferAccountID }
        let record = Transaction(date: Date(), kind: preset.kind, amount: preset.amount,
                                 currencyCode: preset.currencyCode, category: preset.category,
                                 subcategory: preset.subcategory, note: preset.note)
        record.presetID = preset.id
        context.insert(record)
        record.account = from
        record.transferAccount = to
        try? context.save()
        Haptics.success()
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            recordedToast = "\(tr("Recorded")) · \(preset.name)"
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { recordedToast = nil }
        }
    }

    private func row(_ preset: RecordPreset, type: PresetType) -> some View {
        let inactive = type != .template && !preset.isActive
        let signedAmount = preset.kind == .expense ? -preset.amount : preset.amount
        return HStack(spacing: 12) {
            Button {
                Haptics.light()
                editing = preset
            } label: {
                HStack(spacing: 12) {
                    CategoryIcon(name: preset.subcategory.isEmpty ? preset.category : preset.subcategory,
                                 kind: preset.kind, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(preset.name)
                                .font(.system(size: 15, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.textPrimary)
                                .lineLimit(1)
                            if inactive {
                                TagChip(text: type == .instalment && preset.generatedThrough + 1 >= (preset.occurrenceLimit ?? 0)
                                        ? tr("Finished") : tr("Paused"), color: DS.textSecondary)
                            }
                        }
                        Text(subtitle(preset, type: type))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(Fmt.money(signedAmount, preset.currencyCode, showSign: preset.kind == .income))
                        .font(DS.money(14.5))
                        .foregroundStyle(FlowPalette.amountColor(preset.kind))
                        .fixedSize()
                }
                .opacity(inactive ? 0.55 : 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressButtonStyle())

            if type == .template {
                Button { recordNow(preset) } label: {
                    Text(tr("Record now"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(DS.accentText)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(Capsule().fill(DS.accentDark))
                }
                .buttonStyle(PressOpacityButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contextMenu {
            if type == .template {
                Button(tr("Record now")) { recordNow(preset) }
            }
            Button(tr("Edit…")) { editing = preset }
            if type != .template {
                Button(preset.isActive ? tr("Pause") : tr("Resume")) {
                    Haptics.selection()
                    preset.isActive.toggle()
                    preset.updatedAt = Date()
                    try? context.save()
                    PresetScheduler.run(in: context)
                }
            }
            Button(tr("Delete"), role: .destructive) {
                deleting = (preset, preset.name)
            }
        }
    }
}

struct PresetEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.createdAt) private var allAccounts: [Account]

    let preset: RecordPreset?
    @State private var type: PresetType
    @State private var name: String
    @State private var kind: TransactionKind
    @State private var amountValue: Decimal?
    @State private var totalValue: Decimal?
    @State private var currency: String
    @State private var category: String
    @State private var subcategory: String
    @State private var accountID: UUID?
    @State private var transferAccountID: UUID?
    @State private var note: String
    @State private var frequency: Frequency
    @State private var start: Date
    @State private var hasEnd: Bool
    @State private var end: Date
    @State private var paymentCount: Int

    @State private var pickingAccount: AccountSlot?
    @State private var pickingCurrency = false
    @State private var pickingCategory = false
    @State private var pickingDate: DateSlot?
    @State private var activePad: PadField?

    private enum AccountSlot: String, Identifiable {
        case from, to
        var id: String { rawValue }
    }

    private enum DateSlot: String, Identifiable {
        case start, end
        var id: String { rawValue }
    }

    private enum PadField: String, Identifiable {
        case amount, total, count
        var id: String { rawValue }
    }

    private static let kinds: [TransactionKind] = [.expense, .income, .transfer, .liabilityPayment]
    private static let frequencies: [Frequency] = [.weekly, .monthly, .quarterly, .yearly]

    init(preset: RecordPreset?, type: PresetType) {
        self.preset = preset
        let startValue = preset?.startDate ?? Date()
        let defaultEnd = Calendar.current.date(byAdding: .year, value: 1, to: startValue) ?? startValue
        let clampedEnd = max(startValue, preset?.endDate ?? defaultEnd)

        _type = State(initialValue: type)
        _name = State(initialValue: preset?.name ?? "")
        _kind = State(initialValue: preset?.kind ?? (type == .instalment ? .liabilityPayment : .expense))
        _amountValue = State(initialValue: (preset?.amount ?? 0) > 0 ? preset?.amount : nil)
        _totalValue = State(initialValue: nil)
        _currency = State(initialValue: preset?.currencyCode ?? "CNY")
        _category = State(initialValue: preset?.category ?? "")
        _subcategory = State(initialValue: preset?.subcategory ?? "")
        _accountID = State(initialValue: preset?.accountID)
        _transferAccountID = State(initialValue: preset?.transferAccountID)
        _note = State(initialValue: preset?.note ?? "")
        _frequency = State(initialValue: preset?.schedule ?? .monthly)
        _start = State(initialValue: startValue)
        _hasEnd = State(initialValue: preset?.endDate != nil)
        _end = State(initialValue: clampedEnd)
        _paymentCount = State(initialValue: max(1, preset?.occurrenceLimit ?? 12))
    }

    private var isFlow: Bool { kind == .expense || kind == .income }

    private var categoryLabel: String {
        let parts = [category, subcategory].filter { !$0.isEmpty }.map(CategoryName.label)
        return parts.isEmpty ? tr("Optional") : parts.joined(separator: " · ")
    }

    private var canSave: Bool {
        guard let amountValue, amountValue > 0 else { return false }
        if type == .instalment && paymentCount <= 0 { return false }
        if !isFlow {
            return accountID != nil && transferAccountID != nil && accountID != transferAccountID
        }
        return true
    }

    var body: some View {
        if let preset, (preset.isDeleted || preset.modelContext == nil) {
            Color.clear
        } else {
            VStack(spacing: 0) {
                ModalBar(
                    title: preset == nil ? "\(tr("New")) · \(type.title)" : type.title,
                    leading: .close
                ) {
                    ModalCommitButton(title: tr("Save"), enabled: canSave) {
                        save()
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        SegmentedCapsule(options: PresetType.allCases, selection: $type) {
                            $0.title
                        }

                        FormCard {
                            Menu {
                                ForEach(Self.kinds, id: \.self) { item in
                                    Button {
                                        Haptics.selection()
                                        kind = item
                                    } label: {
                                        if kind == item {
                                            Label(item.displayName, systemImage: "checkmark")
                                        } else {
                                            Text(item.displayName)
                                        }
                                    }
                                }
                            } label: {
                                FormRow(title: tr("Type"), value: kind.displayName, showsChevron: true)
                            }
                            .buttonStyle(RowPressButtonStyle())

                            FormDivider()
                            FormTextRow(title: tr("Name"), text: $name, prompt: tr("e.g. Rent"))

                            if type == .instalment {
                                FormDivider()
                                FormRow(
                                    title: tr("Total"),
                                    value: totalValue.map { Fmt.money($0, currency, maskable: false) } ?? tr("Optional"),
                                    isPlaceholder: totalValue == nil,
                                    action: { activePad = .total }
                                )
                            }

                            FormDivider()
                            FormRow(
                                title: type == .instalment ? tr("Each payment") : tr("Amount"),
                                value: amountValue.map { Fmt.money($0, currency, maskable: false) } ?? "0.00",
                                isPlaceholder: amountValue == nil,
                                action: { activePad = .amount }
                            )

                            FormDivider()
                            FormRow(title: tr("Currency"), showsChevron: true) {
                                pickingCurrency = true
                            } trailing: {
                                HStack(spacing: 8) {
                                    CurrencyBadge(code: currency, size: 22)
                                    Text(currency)
                                        .font(.system(size: 15, weight: .medium).monospacedDigit())
                                        .foregroundStyle(DS.textPrimary)
                                }
                            }
                        }

                        FormCard {
                            if isFlow {
                                FormRow(title: tr("Category"), showsChevron: true) {
                                    pickingCategory = true
                                } trailing: {
                                    HStack(spacing: 8) {
                                        if !category.isEmpty {
                                            CategoryIcon(name: subcategory.isEmpty ? category : subcategory, kind: kind, size: 24)
                                        }
                                        Text(categoryLabel)
                                            .font(.system(size: 15, weight: category.isEmpty ? .regular : .medium).monospacedDigit())
                                            .foregroundStyle(category.isEmpty ? DS.textTertiary : DS.textPrimary)
                                    }
                                }
                                FormDivider()
                            }
                            accountRow(isFlow ? tr("Account") : tr("From"), slot: .from, id: accountID)
                            if !isFlow {
                                FormDivider()
                                accountRow(tr("To"), slot: .to, id: transferAccountID)
                            }
                            FormDivider()
                            FormTextRow(title: tr("Note"), text: $note, prompt: tr("Optional"))
                        }

                        if !isFlow && (accountID == nil || transferAccountID == nil) {
                            FormNote(text: tr("Choose both From and To accounts."))
                        }

                        if type != .template {
                            FormCard {
                                Menu {
                                    ForEach(Self.frequencies, id: \.self) { item in
                                        Button {
                                            Haptics.selection()
                                            frequency = item
                                        } label: {
                                            if frequency == item {
                                                Label(item.displayName, systemImage: "checkmark")
                                            } else {
                                                Text(item.displayName)
                                            }
                                        }
                                    }
                                } label: {
                                    FormRow(title: tr("Repeats"), value: frequency.displayName, showsChevron: true)
                                }
                                .buttonStyle(RowPressButtonStyle())

                                FormDivider()
                                FormRow(
                                    title: tr("First on"),
                                    value: Fmt.compactDate(start),
                                    action: { pickingDate = .start }
                                )

                                FormDivider()
                                if type == .instalment {
                                    FormRow(
                                        title: tr("Payments"),
                                        value: "\(paymentCount)",
                                        action: { activePad = .count }
                                    )
                                } else {
                                    FormToggleRow(title: tr("Ends"), isOn: $hasEnd)
                                    if hasEnd {
                                        FormDivider()
                                        FormRow(
                                            title: tr("End"),
                                            value: Fmt.compactDate(end),
                                            action: { pickingDate = .end }
                                        )
                                    }
                                }
                            }

                            FormNote(text: tr("Records are added on each due date, including dates already past. Deleting one does not bring it back."))
                        }

                        if let preset {
                            DestructiveCardButton(
                                title: tr("Delete"),
                                confirmTitle: trf("Delete “%@”?", preset.name)
                            ) {
                                let target = preset
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                    guard !target.isDeleted, target.modelContext != nil else { return }
                                    context.delete(target)
                                    try? context.save()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
            .background(DS.page)
            #if os(macOS)
            .frame(width: 500, height: 640)
            #endif
            .onAppear {
                if preset == nil { currency = app.baseCurrency }
            }
            .onChange(of: kind) { _, _ in
                category = ""
                subcategory = ""
            }
            .onChange(of: start) { _, next in
                if end < next { end = next }
            }
            .onChange(of: hasEnd) { _, next in
                if next && end < start { end = start }
            }
            .sheet(item: $pickingAccount) { slot in
                AccountPickerSheet(
                    title: slot == .to ? tr("To") : (isFlow ? tr("Account") : tr("From")),
                    selected: slot == .to ? transferAccountID : accountID
                ) { chosen in
                    if slot == .to {
                        if chosen.id == accountID { accountID = transferAccountID }
                        transferAccountID = chosen.id
                    } else {
                        if !isFlow && chosen.id == transferAccountID { transferAccountID = accountID }
                        accountID = chosen.id
                    }
                }
                #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #endif
            }
            .sheet(isPresented: $pickingCurrency) {
                CurrencyPickerSheet(selected: currency) { currency = $0 }
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    #endif
            }
            .sheet(isPresented: $pickingCategory) {
                CategoryPickerSheet(kind: kind, category: category, subcategory: subcategory) { pickedCat, pickedSub in
                    category = pickedCat
                    subcategory = pickedSub
                }
                #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #endif
            }
            .sheet(item: $pickingDate) { slot in
                switch slot {
                case .start:
                    DateQuickSheet(title: tr("First on"), date: $start, includesTime: false)
                        #if os(iOS)
                        .presentationDetents([.height(470), .large])
                        .presentationDragIndicator(.visible)
                        #endif
                case .end:
                    DateQuickSheet(
                        title: tr("End"),
                        date: Binding(
                            get: { max(start, end) },
                            set: { end = max(start, $0) }
                        ),
                        includesTime: false
                    )
                    #if os(iOS)
                    .presentationDetents([.height(470), .large])
                    .presentationDragIndicator(.visible)
                    #endif
                }
            }
            .sheet(item: $activePad) { field in
                switch field {
                case .amount:
                    AmountPadSheet(
                        title: type == .instalment ? tr("Each payment") : tr("Amount"),
                        currency: currency,
                        initial: amountValue,
                        allowsZero: false
                    ) { amountValue = $0 }
                    #if os(iOS)
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                    #endif
                case .total:
                    AmountPadSheet(
                        title: tr("Total"),
                        currency: currency,
                        initial: totalValue,
                        allowsZero: false,
                        allowsEmpty: true
                    ) { next in
                        totalValue = next
                        if let next, paymentCount > 0 {
                            amountValue = (next / Decimal(paymentCount)).rounded(2)
                        }
                    }
                    #if os(iOS)
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                    #endif
                case .count:
                    AmountPadSheet(
                        title: tr("Payments"),
                        currency: "",
                        plainNumber: true,
                        maxDecimals: 0,
                        initial: Decimal(paymentCount),
                        allowsZero: false
                    ) { next in
                        if let next {
                            let c = max(1, NSDecimalNumber(decimal: next).intValue)
                            paymentCount = c
                            if let totalValue {
                                amountValue = (totalValue / Decimal(c)).rounded(2)
                            }
                        }
                    }
                    #if os(iOS)
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                    #endif
                }
            }
        }
    }

    private func accountRow(_ title: String, slot: AccountSlot, id: UUID?) -> some View {
        let chosen = allAccounts.first { $0.id == id }
        return FormRow(title: title, showsChevron: true) {
            pickingAccount = slot
        } trailing: {
            if let chosen {
                HStack(spacing: 8) {
                    AccountIcon(account: chosen, size: 22)
                    Text(chosen.name)
                        .font(.system(size: 15, weight: .medium).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                }
            } else {
                Text(tr("Optional"))
                    .font(.system(size: 15).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
            }
        }
    }

    private func save() {
        guard let amount = amountValue, amount > 0 else { return }
        let target = preset ?? RecordPreset(name: "", kind: kind, amount: amount)
        let fallbackName = CategoryName.label(subcategory.isEmpty ? (category.isEmpty ? kind.displayName : category) : subcategory)
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        target.name = trimmed.isEmpty ? fallbackName : trimmed
        target.kind = kind
        target.amount = amount
        target.currencyCode = currency
        target.category = isFlow ? category : (kind == .liabilityPayment ? "Repayment" : "Transfer")
        target.subcategory = isFlow ? subcategory : ""
        target.accountID = accountID
        target.transferAccountID = isFlow ? nil : transferAccountID
        target.note = note
        let previousLimit = target.occurrenceLimit
        switch type {
        case .template:
            target.schedule = nil
            target.occurrenceLimit = nil
            target.endDate = nil
        case .recurring:
            target.schedule = frequency
            target.occurrenceLimit = nil
            target.endDate = hasEnd ? max(start, end) : nil
        case .instalment:
            target.schedule = frequency
            target.occurrenceLimit = max(1, paymentCount)
            target.endDate = nil
        }
        target.startDate = start
        if type != .template {
            if preset == nil {
                target.isActive = true
            } else if type == .instalment, let newLimit = target.occurrenceLimit,
                      let oldLimit = previousLimit, newLimit > oldLimit, newLimit > target.generatedThrough + 1 {
                target.isActive = true
            }
        }
        target.updatedAt = Date()
        if preset == nil { context.insert(target) }
        try? context.save()
        PresetScheduler.run(in: context)
        Haptics.success()
        dismiss()
    }
}
