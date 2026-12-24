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
    @State private var deleting: RecordPreset?
    @State private var recordedToast: String?
    @State private var toastTask: Task<Void, Never>?
    var showsDone = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsDone {
                HStack {
                    Text(tr("Periodic Records"))
                        .font(DS.title(20))
                        .foregroundStyle(DS.textPrimary)
                    Spacer()
                    addMenu
                    Button(tr("Done")) { dismiss() }
                        .buttonStyle(GhostButtonStyle())
                        .keyboardShortcut(.cancelAction)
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
                .background(DS.panel)
                .clipShape(Capsule())
                .transition(.opacity)
            }
            if presets.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(DS.textTertiary)
                    Text(tr("No periodic records or templates yet."))
                        .font(DS.body)
                        .foregroundStyle(DS.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach([PresetType.recurring, .instalment, .template]) { type in
                            let group = presets.filter { PresetType($0) == type }
                            if !group.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(type.title)
                                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                                        .foregroundStyle(DS.textSecondary)
                                        .padding(.leading, 4)
                                    VStack(spacing: 0) {
                                        ForEach(Array(group.enumerated()), id: \.element.id) { index, item in
                                            row(item, type: type)
                                            if index < group.count - 1 {
                                                Divider().overlay(DS.border.opacity(0.5)).padding(.leading, 58)
                                            }
                                        }
                                    }
                                    .background(DS.panel)
                                    .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(showsDone ? 20 : 0)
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
        .confirmationDialog(deleting.map { trf("Delete “%@”?", $0.name) } ?? tr("Delete"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) {
                if let preset = deleting {
                    Haptics.medium()
                    context.delete(preset)
                    try? context.save()
                }
                deleting = nil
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
            Label(tr("Add"), systemImage: "plus")
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(DS.accentText)
                .frame(minHeight: 34)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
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
                                 subcategory: preset.subcategory, note: preset.note,
                                 account: from, transferAccount: to)
        record.presetID = preset.id
        context.insert(record)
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
                                .font(.system(size: 15, weight: .regular).monospacedDigit())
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
                        .font(DS.money(14))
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
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(DS.accentText)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(Capsule().fill(DS.accentDark))
                }
                .buttonStyle(PressOpacityButtonStyle())
            }
        }
        .padding(.horizontal, 14)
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
            Button(tr("Delete"), role: .destructive) { deleting = preset }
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
    @State private var amountText: String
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
    @State private var countText: String
    @State private var totalText = ""
    @State private var stats = EntryStats()
    @State private var pickingAccount: AccountSlot?
    @State private var confirmingDelete = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case name, total, amount, note, count }

    private enum AccountSlot: String, Identifiable {
        case from, to
        var id: String { rawValue }
    }

    private static let kinds: [TransactionKind] = [.expense, .income, .transfer, .liabilityPayment]
    private static let frequencies: [Frequency] = [.weekly, .monthly, .quarterly, .yearly]
    private static var currencies: [String] {
        let first = ["CNY", "USD", "EUR", "HKD", "JPY", "GBP"]
        return first + Fmt.currencySymbols.keys.filter { !first.contains($0) }.sorted()
    }

    init(preset: RecordPreset?, type: PresetType) {
        self.preset = preset
        let text: (Decimal) -> String = { $0 == 0 ? "" : NSDecimalNumber(decimal: $0).stringValue }
        _type = State(initialValue: type)
        _name = State(initialValue: preset?.name ?? "")
        _kind = State(initialValue: preset?.kind ?? (type == .instalment ? .liabilityPayment : .expense))
        _amountText = State(initialValue: preset.map { text($0.amount) } ?? "")
        _currency = State(initialValue: preset?.currencyCode ?? "CNY")
        _category = State(initialValue: preset?.category ?? "")
        _subcategory = State(initialValue: preset?.subcategory ?? "")
        _accountID = State(initialValue: preset?.accountID)
        _transferAccountID = State(initialValue: preset?.transferAccountID)
        _note = State(initialValue: preset?.note ?? "")
        _frequency = State(initialValue: preset?.schedule ?? .monthly)
        _start = State(initialValue: preset?.startDate ?? Date())
        _hasEnd = State(initialValue: preset?.endDate != nil)
        _end = State(initialValue: preset?.endDate ?? Calendar.current.date(byAdding: .year, value: 1, to: Date())!)
        _countText = State(initialValue: preset?.occurrenceLimit.map(String.init) ?? "12")
    }

    private var accounts: [Account] { allAccounts.filter { $0.isLedgerAccount && !$0.isArchived } }
    private var isFlow: Bool { kind == .expense || kind == .income }
    private var categoryList: [String] {
        var list = stats.categories[kind] ?? []
        if !category.isEmpty && !list.contains(category) { list.insert(category, at: 0) }
        return list
    }

    private var subcategoryList: [String] {
        var list = stats.subcategories[kind]?[category] ?? []
        if !subcategory.isEmpty && !list.contains(subcategory) { list.insert(subcategory, at: 0) }
        return list
    }

    private static func decimal(_ text: String) -> Decimal? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        guard let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")), value > 0 else { return nil }
        return value
    }

    private var count: Int? { Int(countText.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil } }
    private var canSave: Bool {
        Self.decimal(amountText) != nil
            && (type != .instalment || count != nil)
            && (isFlow || (accountID != nil && transferAccountID != nil && accountID != transferAccountID))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(tr("Cancel")) { dismiss() }
                    .buttonStyle(GhostButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text(preset == nil ? tr("New") + " · " + type.title : type.title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                Spacer()
                Button(tr("Save")) { save() }
                    .buttonStyle(AccentButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("", selection: $type) {
                        ForEach(PresetType.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    VStack(spacing: 0) {
                        row(tr("Type")) {
                            Picker("", selection: $kind) {
                                ForEach(Self.kinds, id: \.self) { Text($0.displayName).tag($0) }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .tint(DS.textSecondary)
                        }
                        divider
                        row(tr("Name")) {
                            TextField(tr("e.g. Rent"), text: $name)
                                .textFieldStyle(.plain)
                                .multilineTextAlignment(.trailing)
                                .focused($focusedField, equals: .name)
                        }
                        if type == .instalment {
                            divider
                            row(tr("Total")) {
                                HStack(spacing: 8) {
                                    TextField("0.00", text: $totalText)
                                        .textFieldStyle(.plain)
                                        .multilineTextAlignment(.trailing)
                                        .amountKeyboard()
                                        .focused($focusedField, equals: .total)
                                    Button(tr("Split")) {
                                        if let total = Self.decimal(totalText), let count {
                                            Haptics.light()
                                            amountText = NSDecimalNumber(decimal: (total / Decimal(count)).rounded(2)).stringValue
                                        }
                                    }
                                    .buttonStyle(GhostButtonStyle())
                                    .disabled(Self.decimal(totalText) == nil || count == nil)
                                }
                            }
                        }
                        divider
                        row(type == .instalment ? tr("Each payment") : tr("Amount")) {
                            TextField("0.00", text: $amountText)
                                .textFieldStyle(.plain)
                                .multilineTextAlignment(.trailing)
                                .amountKeyboard()
                                .focused($focusedField, equals: .amount)
                        }
                        divider
                        row(tr("Currency")) {
                            Picker("", selection: $currency) {
                                ForEach(Self.currencies, id: \.self) { code in
                                    Text("\(code) \(Fmt.symbol(for: code).trimmingCharacters(in: .whitespaces))").tag(code)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .tint(DS.textSecondary)
                        }
                    }
                    .background(DS.panel)
                    .clipShape(RoundedRectangle(cornerRadius: DS.panelRadius, style: .continuous))

                    VStack(spacing: 0) {
                        if isFlow {
                            row(tr("Category")) {
                                Picker("", selection: $category) {
                                    Text("—").tag("")
                                    ForEach(categoryList, id: \.self) { item in
                                        Text(CategoryName.label(item)).tag(item)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .tint(DS.textSecondary)
                            }
                            if !subcategoryList.isEmpty {
                                divider
                                row(tr("Subcategory")) {
                                    Picker("", selection: $subcategory) {
                                        Text(tr("No subcategory")).tag("")
                                        ForEach(subcategoryList, id: \.self) { item in
                                            Text(CategoryName.label(item)).tag(item)
                                        }
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.menu)
                                    .tint(DS.textSecondary)
                                }
                            }
                            divider
                        }
                        accountRow(isFlow ? tr("Account") : tr("From"), slot: .from, id: accountID)
                        if !isFlow {
                            divider
                            accountRow(tr("To"), slot: .to, id: transferAccountID)
                        }
                        divider
                        row(tr("Note")) {
                            TextField(tr("Optional"), text: $note)
                                .textFieldStyle(.plain)
                                .multilineTextAlignment(.trailing)
                                .focused($focusedField, equals: .note)
                        }
                    }
                    .background(DS.panel)
                    .clipShape(RoundedRectangle(cornerRadius: DS.panelRadius, style: .continuous))

                    if type != .template {
                        VStack(spacing: 0) {
                            row(tr("Repeats")) {
                                Picker("", selection: $frequency) {
                                    ForEach(Self.frequencies, id: \.self) { Text($0.displayName).tag($0) }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .tint(DS.textSecondary)
                            }
                            divider
                            row(tr("First on")) {
                                DatePicker("", selection: $start, displayedComponents: .date)
                                    .labelsHidden()
                                    .tint(DS.accentText)
                            }
                            divider
                            if type == .instalment {
                                row(tr("Payments")) {
                                    TextField("12", text: $countText)
                                        .textFieldStyle(.plain)
                                        .multilineTextAlignment(.trailing)
                                        .integerKeyboard()
                                        .focused($focusedField, equals: .count)
                                }
                            } else {
                                row(tr("Ends")) {
                                    HStack(spacing: 10) {
                                        if hasEnd {
                                            DatePicker("", selection: $end, in: start..., displayedComponents: .date)
                                                .labelsHidden()
                                                .tint(DS.accentText)
                                        }
                                        Toggle("", isOn: $hasEnd)
                                            .labelsHidden()
                                            .toggleStyle(.switch)
                                            .tint(DS.accent)
                                    }
                                }
                            }
                        }
                        .background(DS.panel)
                        .clipShape(RoundedRectangle(cornerRadius: DS.panelRadius, style: .continuous))

                        Text(tr("Records are added on each due date, including dates already past. Deleting one does not bring it back."))
                            .font(.system(size: 12.5).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                            .padding(.horizontal, 6)
                    }

                    if let preset {
                        Button {
                            Haptics.light()
                            confirmingDelete = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "trash").font(.system(size: 15, weight: .medium))
                                Text(tr("Delete")).font(.system(size: 16, weight: .medium))
                            }
                            .foregroundStyle(FlowPalette.expense)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(DS.panel)
                            .clipShape(RoundedRectangle(cornerRadius: DS.panelRadius, style: .continuous))
                        }
                        .buttonStyle(PressOpacityButtonStyle(scale: 0.98))
                        .confirmationDialog(trf("Delete “%@”?", preset.name),
                                            isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button(tr("Delete"), role: .destructive) {
                                Haptics.medium()
                                context.delete(preset)
                                try? context.save()
                                dismiss()
                            }
                            Button(tr("Cancel"), role: .cancel) {}
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 500, height: 620)
        #endif
        .onAppear {
            if preset == nil { currency = app.baseCurrency }
            stats = EntryStats.latest ?? EntryStats.load(context)
        }
        .onChange(of: kind) { _, _ in
            category = ""
            subcategory = ""
        }
        .onChange(of: category) { _, _ in
            if !subcategoryList.contains(subcategory) { subcategory = "" }
        }
        .onChange(of: start) { _, next in
            if end < next { end = next }
        }
        .sheet(item: $pickingAccount) { slot in
            AccountPickerSheet(title: slot == .to ? tr("To") : (isFlow ? tr("Account") : tr("From")),
                               selected: slot == .to ? transferAccountID : accountID) { chosen in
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
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if focusedField != nil {
                    Spacer()
                    Button(tr("Done")) { focusedField = nil }
                        .foregroundStyle(DS.accentText)
                }
            }
        }
        #endif
    }

    private var divider: some View {
        Divider().overlay(DS.border.opacity(0.5)).padding(.leading, 18)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 15.5).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .fixedSize()
            Spacer(minLength: 8)
            content()
                .font(.system(size: 15.5).monospacedDigit())
                .foregroundStyle(DS.textSecondary)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 52)
    }

    private func accountRow(_ title: String, slot: AccountSlot, id: UUID?) -> some View {
        let chosen = allAccounts.first { $0.id == id }
        return Button {
            focusedField = nil
            Haptics.light()
            pickingAccount = slot
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 15.5).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                if let chosen {
                    AccountIcon(account: chosen, size: 22)
                    Text(chosen.name)
                        .font(.system(size: 15.5).monospacedDigit())
                        .foregroundStyle(DS.textSecondary)
                } else {
                    Text("—")
                        .font(.system(size: 15.5).monospacedDigit())
                        .foregroundStyle(DS.textTertiary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundStyle(DS.textTertiary)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressButtonStyle())
    }

    private func save() {
        guard let amount = Self.decimal(amountText) else { return }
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
            target.endDate = hasEnd ? end : nil
        case .instalment:
            target.schedule = frequency
            target.occurrenceLimit = count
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
