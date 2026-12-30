import SwiftUI
import SwiftData

struct BalanceSheet: View {
    let holding: Holding
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var input = EntryInput()
    @State private var date = Date()
    @State private var pickingDate = false
    @State private var hint: String?
    @State private var hintTask: Task<Void, Never>?
    @State private var shakeTrigger: CGFloat = 0

    private var currency: String { holding.asset?.currencyCode ?? "CNY" }

    private var latestSnapshot: HoldingSnapshot? {
        holding.snapshots.max(by: { $0.date < $1.date })
    }

    var body: some View {
        if holding.isDeleted || holding.modelContext == nil {
            Color.clear
        } else {
            VStack(spacing: 10) {
                ModalBar(
                    title: tr("Update balance"),
                    subtitle: holding.asset?.displayName ?? "—",
                    leading: .close
                )

                AmountPad(
                    input: input,
                    currency: currency,
                    allowsZero: true,
                    allowsNegative: false,
                    hint: hint,
                    shakeTrigger: shakeTrigger
                ) {
                    VStack(spacing: 0) {
                        Hairline()
                        HStack(spacing: 10) {
                            Button {
                                Haptics.light()
                                pickingDate = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "calendar")
                                        .font(.system(size: 12.5, weight: .medium))
                                    Text(Fmt.compactDate(date))
                                        .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                                }
                                .foregroundStyle(DS.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(Capsule().fill(DS.tile))
                            }
                            .buttonStyle(PressOpacityButtonStyle())

                            Spacer()

                            if let prev = latestSnapshot {
                                Text("\(tr("Previous")) \(Fmt.money(prev.marketValue, currency, maskable: false))")
                                    .font(.system(size: 12.5).monospacedDigit())
                                    .foregroundStyle(DS.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(height: 44)
                    }
                } onCommit: { value in
                    guard let value, value >= 0 else {
                        showHint(tr("Enter a valid number"))
                        return
                    }
                    save(value: value)
                }
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                .padding(.bottom, 12)
            }
            .background(DS.page)
            #if os(macOS)
            .frame(width: 400, height: 470)
            #endif
            .onAppear {
                if let latest = latestSnapshot?.marketValue {
                    input.set(amount: latest)
                    input.replacesOnType = true
                }
            }
            .onChange(of: input.expression) { _, _ in
                if hint != nil {
                    hintTask?.cancel()
                    hint = nil
                }
            }
            .sheet(isPresented: $pickingDate) {
                DateQuickSheet(title: tr("Valuation date"), date: $date, includesTime: false)
                    #if os(iOS)
                    .presentationDetents([.height(470), .large])
                    .presentationDragIndicator(.visible)
                    #endif
            }
        }
    }

    private func showHint(_ message: String) {
        Haptics.warning()
        hintTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            hint = message
            shakeTrigger += 1
        }
        hintTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { hint = nil }
        }
    }

    private func save(value: Decimal) {
        guard !holding.isDeleted, holding.modelContext != nil else {
            dismiss()
            return
        }
        let calendar = Calendar.current
        if let sameDay = holding.snapshots.first(where: { calendar.isDate($0.date, inSameDayAs: date) }) {
            sameDay.marketValue = value
            sameDay.sourceRaw = DataSource.manual.rawValue
        } else {
            let snap = HoldingSnapshot(holding: nil, date: date, marketValue: value,
                                       quantity: holding.quantity, costBasis: holding.costBasis,
                                       source: .manual)
            context.insert(snap)
            snap.holding = holding
        }
        if !holding.isActive && value > 0 {
            holding.isActive = true
        }
        holding.lastUpdated = Date()
        try? context.save()
        Haptics.success()
        dismiss()
    }
}

struct HoldingEditorSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allAccounts: [Account]

    let holding: Holding?

    @State private var name: String = ""
    @State private var customName: String = ""
    @State private var symbol: String = ""
    @State private var currency: String = "CNY"
    @State private var exposureSelection: Exposure? = nil
    @State private var platformName: String = ""
    @State private var marketValue: Decimal? = nil
    @State private var quantity: Decimal? = nil
    @State private var costBasis: Decimal? = nil
    @State private var valuationDate: Date = Date()

    @State private var pickingCurrency = false
    @State private var pickingDate = false
    @State private var activePad: PadField?

    private enum PadField: String, Identifiable {
        case value, quantity, cost
        var id: String { rawValue }
    }

    private var portfolioAccountNames: [String] {
        var names = ["Alipay Funds", "Binance"]
        for acc in allAccounts where !acc.isLedgerAccount && !acc.name.isEmpty {
            if !names.contains(where: { $0.caseInsensitiveCompare(acc.name) == .orderedSame }) {
                names.append(acc.name)
            }
        }
        return names
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedSymbol: String {
        let raw = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.allSatisfy(\.isASCII) ? raw.uppercased() : raw
    }

    private var resolvedExposure: Exposure {
        if let exposureSelection { return exposureSelection }
        let cls = derivedAssetClass
        return Exposure.guess(name: trimmedName, symbol: trimmedSymbol, assetClass: cls)
    }

    private var derivedAssetClass: AssetClass {
        switch exposureSelection {
        case .crypto: return .crypto
        case .bond: return .bond
        case .cash: return .cash
        case .usEquity, .chinaEquity, .intlEquity, .gold: return .equity
        case .other, nil:
            if platformName.caseInsensitiveCompare("Binance") == .orderedSame {
                return BinanceScreenshotParser.assetClass(name: trimmedName, code: trimmedSymbol)
            }
            return AssetClass.guessFund(name: trimmedName)
        }
    }

    var body: some View {
        if let holding, (holding.isDeleted || holding.modelContext == nil) {
            Color.clear
        } else {
            VStack(spacing: 0) {
                ModalBar(
                    title: holding == nil ? tr("Add holding") : tr("Edit holding"),
                    leading: .close
                ) {
                    ModalCommitButton(title: tr("Save"), enabled: !trimmedName.isEmpty) {
                        save()
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(spacing: 8) {
                            AssetIcon(
                                name: trimmedName.isEmpty ? "A" : trimmedName,
                                symbol: trimmedSymbol,
                                color: resolvedExposure.markColor,
                                size: 56
                            )
                            Text(resolvedExposure.displayName)
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)

                        FormCard {
                            FormTextRow(
                                title: tr("Asset name"),
                                text: $name,
                                prompt: tr("e.g. QQQ, Bitcoin, 沪深300")
                            )
                            if holding != nil {
                                FormDivider()
                                FormTextRow(
                                    title: tr("Display name"),
                                    text: $customName,
                                    prompt: tr("Optional")
                                )
                            }
                            FormDivider()
                            FormTextRow(
                                title: tr("Code"),
                                text: $symbol,
                                prompt: tr("Optional (005827, BTC, QQQ)")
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
                            FormDivider()
                            Menu {
                                Button {
                                    Haptics.selection()
                                    exposureSelection = nil
                                } label: {
                                    if exposureSelection == nil {
                                        Label(tr("Automatic"), systemImage: "checkmark")
                                    } else {
                                        Text(tr("Automatic"))
                                    }
                                }
                                Divider()
                                ForEach(Exposure.allCases) { item in
                                    Button {
                                        Haptics.selection()
                                        exposureSelection = item
                                    } label: {
                                        if exposureSelection == item {
                                            Label(item.displayName, systemImage: "checkmark")
                                        } else {
                                            Text(item.displayName)
                                        }
                                    }
                                }
                            } label: {
                                FormRow(title: tr("Exposure"), showsChevron: true) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(resolvedExposure.markColor)
                                            .frame(width: 8, height: 8)
                                        Text(exposureSelection?.displayName ?? "\(tr("Automatic")) (\(resolvedExposure.displayName))")
                                            .font(.system(size: 15, weight: .medium).monospacedDigit())
                                            .foregroundStyle(DS.textPrimary)
                                    }
                                }
                            }
                            .buttonStyle(RowPressButtonStyle())
                            FormDivider()
                            Menu {
                                Button {
                                    Haptics.selection()
                                    platformName = ""
                                } label: {
                                    if platformName.isEmpty {
                                        Label(tr("None"), systemImage: "checkmark")
                                    } else {
                                        Text(tr("None"))
                                    }
                                }
                                Divider()
                                ForEach(portfolioAccountNames, id: \.self) { item in
                                    Button {
                                        Haptics.selection()
                                        platformName = item
                                    } label: {
                                        if platformName == item {
                                            Label(item, systemImage: "checkmark")
                                        } else {
                                            Text(item)
                                        }
                                    }
                                }
                            } label: {
                                FormRow(
                                    title: tr("Platform"),
                                    value: platformName.isEmpty ? tr("None") : platformName,
                                    isPlaceholder: platformName.isEmpty,
                                    showsChevron: true
                                )
                            }
                            .buttonStyle(RowPressButtonStyle())
                        }

                        FormCard {
                            FormRow(
                                title: tr("Value"),
                                value: marketValue.map { Fmt.money($0, currency, maskable: false) } ?? tr("Optional"),
                                isPlaceholder: marketValue == nil,
                                action: { activePad = .value }
                            )
                            FormDivider()
                            FormRow(
                                title: tr("Quantity"),
                                value: quantity.map(Fmt.quantity) ?? tr("Optional"),
                                isPlaceholder: quantity == nil,
                                action: { activePad = .quantity }
                            )
                            FormDivider()
                            FormRow(
                                title: tr("Cost basis"),
                                value: costBasis.map { Fmt.money($0, currency, maskable: false) } ?? tr("Optional"),
                                isPlaceholder: costBasis == nil,
                                action: { activePad = .cost }
                            )
                            if holding == nil && marketValue != nil {
                                FormDivider()
                                FormRow(
                                    title: tr("Valuation date"),
                                    value: Fmt.compactDate(valuationDate),
                                    action: { pickingDate = true }
                                )
                            }
                        }

                        if holding == nil {
                            FormNote(text: tr("Optional — leave Value empty to update prices directly from screenshots."))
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
            .frame(width: 460, height: 640)
            #endif
            .onAppear(perform: load)
            .sheet(isPresented: $pickingCurrency) {
                CurrencyPickerSheet(selected: currency) { currency = $0 }
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    #endif
            }
            .sheet(isPresented: $pickingDate) {
                DateQuickSheet(title: tr("Valuation date"), date: $valuationDate, includesTime: false)
                    #if os(iOS)
                    .presentationDetents([.height(470), .large])
                    .presentationDragIndicator(.visible)
                    #endif
            }
            .sheet(item: $activePad) { field in
                switch field {
                case .value:
                    AmountPadSheet(
                        title: tr("Value"),
                        subtitle: trimmedName.isEmpty ? nil : trimmedName,
                        currency: currency,
                        initial: marketValue,
                        allowsZero: true,
                        allowsEmpty: true
                    ) { marketValue = $0 }
                    #if os(iOS)
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                    #endif
                case .quantity:
                    AmountPadSheet(
                        title: tr("Quantity"),
                        subtitle: trimmedName.isEmpty ? nil : trimmedName,
                        currency: "",
                        plainNumber: true,
                        maxDecimals: 6,
                        initial: quantity,
                        allowsZero: true,
                        allowsEmpty: true
                    ) { quantity = $0 }
                    #if os(iOS)
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                    #endif
                case .cost:
                    AmountPadSheet(
                        title: tr("Cost basis"),
                        subtitle: trimmedName.isEmpty ? nil : trimmedName,
                        currency: currency,
                        initial: costBasis,
                        allowsZero: true,
                        allowsEmpty: true
                    ) { costBasis = $0 }
                    #if os(iOS)
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                    #endif
                }
            }
        }
    }

    private func load() {
        if let holding {
            let asset = holding.asset
            name = asset?.name ?? ""
            customName = asset?.customName ?? ""
            symbol = asset?.symbol ?? ""
            currency = asset?.currencyCode ?? app.baseCurrency
            exposureSelection = asset?.exposureRaw.flatMap(Exposure.init(rawValue:))
            platformName = holding.account?.name ?? ""
            let latest = holding.snapshots.max(by: { $0.date < $1.date })
            marketValue = latest?.marketValue
            quantity = holding.quantity ?? latest?.quantity
            costBasis = holding.costBasis ?? latest?.costBasis
        } else {
            currency = app.baseCurrency
        }
    }

    private func resolveAccount() -> Account? {
        let trimmed = platformName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = allAccounts.first(where: {
            !$0.isLedgerAccount && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            return existing
        }
        let kind: AccountKind = (derivedAssetClass == .crypto || trimmed.caseInsensitiveCompare("Binance") == .orderedSame)
            ? .crypto : .investment
        let created = Account(name: trimmed, kind: kind, currencyCode: currency, source: .manual, includeInNetWorth: true)
        context.insert(created)
        return created
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        let account = resolveAccount()
        let calendar = Calendar.current

        if let holding {
            guard !holding.isDeleted, holding.modelContext != nil else {
                dismiss()
                return
            }
            let asset: Asset
            if let existingAsset = holding.asset {
                asset = existingAsset
            } else {
                let newAsset = Asset(name: trimmedName, symbol: trimmedSymbol,
                                     assetClass: derivedAssetClass, currencyCode: currency)
                context.insert(newAsset)
                holding.asset = newAsset
                asset = newAsset
            }
            asset.name = trimmedName
            let trimmedCustom = customName.trimmingCharacters(in: .whitespacesAndNewlines)
            asset.customName = (trimmedCustom.isEmpty || trimmedCustom == trimmedName) ? nil : trimmedCustom
            asset.symbol = trimmedSymbol
            asset.currencyCode = currency
            asset.assetClass = derivedAssetClass
            asset.exposureRaw = exposureSelection?.rawValue

            holding.account = account
            holding.quantity = quantity
            holding.costBasis = costBasis
            holding.lastUpdated = Date()

            if let mv = marketValue, mv >= 0 {
                let latest = holding.snapshots.max(by: { $0.date < $1.date })
                if latest?.marketValue != mv {
                    let today = Date()
                    if let sameDay = holding.snapshots.first(where: { calendar.isDate($0.date, inSameDayAs: today) }) {
                        sameDay.marketValue = mv
                        sameDay.quantity = quantity
                        sameDay.costBasis = costBasis
                        if let costBasis { sameDay.unrealizedPL = mv - costBasis }
                        sameDay.sourceRaw = DataSource.manual.rawValue
                    } else {
                        let snap = HoldingSnapshot(
                            holding: nil,
                            date: today,
                            marketValue: mv,
                            quantity: quantity,
                            costBasis: costBasis,
                            unrealizedPL: costBasis.map { mv - $0 },
                            source: .manual
                        )
                        context.insert(snap)
                        snap.holding = holding
                    }
                }
            }
        } else {
            let asset = Asset(
                name: trimmedName,
                symbol: trimmedSymbol,
                assetClass: derivedAssetClass,
                currencyCode: currency
            )
            asset.exposureRaw = exposureSelection?.rawValue
            context.insert(asset)

            let created = Holding(
                asset: nil,
                account: nil,
                quantity: quantity,
                costBasis: costBasis,
                source: .manual
            )
            context.insert(created)
            created.asset = asset
            created.account = account

            if let mv = marketValue, mv >= 0 {
                let snap = HoldingSnapshot(
                    holding: nil,
                    date: valuationDate,
                    marketValue: mv,
                    quantity: quantity,
                    costBasis: costBasis,
                    unrealizedPL: costBasis.map { mv - $0 },
                    source: .manual
                )
                context.insert(snap)
                snap.holding = created
            }
        }

        try? context.save()
        Haptics.success()
        dismiss()
    }
}

struct HoldingDetailSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.amountsHidden) private var amountsHidden
    let holding: Holding
    var onDeleted: (() -> Void)? = nil

    @State private var updatingBalance = false
    @State private var editingHolding = false
    @State private var editingQuantity = false
    @State private var editingCost = false
    @State private var confirmingSold = false

    private var currency: String { holding.asset?.currencyCode ?? "CNY" }
    private var exposure: Exposure { holding.asset?.exposure ?? .other }
    private var sortedSnapshots: [HoldingSnapshot] {
        holding.snapshots.sorted { $0.date > $1.date }
    }
    private var latestSnapshot: HoldingSnapshot? { sortedSnapshots.first }

    var body: some View {
        let _ = amountsHidden
        if holding.isDeleted || holding.modelContext == nil {
            Color.clear
        } else {
            VStack(spacing: 0) {
                ModalBar(title: tr("Holding"), leading: .close) {
                    Button(tr("Edit")) {
                        Haptics.light()
                        editingHolding = true
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.accentText)
                    .buttonStyle(PressOpacityButtonStyle())
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        heroCard
                        detailsCard
                        if !sortedSnapshots.isEmpty {
                            snapshotsCard
                        }
                        if holding.isActive && latestSnapshot != nil {
                            soldButton
                        }
                        DestructiveCardButton(
                            title: tr("Delete holding"),
                            confirmTitle: trf("Delete “%@”?", holding.asset?.displayName ?? ""),
                            message: tr("Its valuation history is removed too. To keep the history, use Mark as sold.")
                        ) {
                            let target = holding
                            onDeleted?()
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                guard !target.isDeleted, target.modelContext != nil else { return }
                                context.delete(target)
                                try? context.save()
                            }
                        }
                    }
                    .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
            .background(DS.page)
            #if os(macOS)
            .frame(width: 480, height: 640)
            #endif
            .sheet(isPresented: $updatingBalance) {
                BalanceSheet(holding: holding)
                    #if os(iOS)
                    .presentationDetents([.height(460)])
                    .presentationDragIndicator(.visible)
                    #endif
            }
            .sheet(isPresented: $editingHolding) {
                HoldingEditorSheet(holding: holding)
                    #if os(iOS)
                    .presentationDragIndicator(.visible)
                    #endif
            }
            .sheet(isPresented: $editingQuantity) {
                AmountPadSheet(
                    title: tr("Quantity"),
                    subtitle: holding.asset?.displayName,
                    currency: "",
                    plainNumber: true,
                    maxDecimals: 6,
                    initial: holding.quantity ?? latestSnapshot?.quantity,
                    allowsZero: true,
                    allowsEmpty: true
                ) { next in
                    holding.quantity = next
                    holding.lastUpdated = Date()
                    try? context.save()
                }
                #if os(iOS)
                .presentationDetents([.height(440)])
                .presentationDragIndicator(.visible)
                #endif
            }
            .sheet(isPresented: $editingCost) {
                AmountPadSheet(
                    title: tr("Cost basis"),
                    subtitle: holding.asset?.displayName,
                    currency: currency,
                    initial: holding.costBasis ?? latestSnapshot?.costBasis,
                    allowsZero: true,
                    allowsEmpty: true
                ) { next in
                    holding.costBasis = next
                    if let latest = latestSnapshot, let next {
                        latest.costBasis = next
                        latest.unrealizedPL = latest.marketValue - next
                    }
                    holding.lastUpdated = Date()
                    try? context.save()
                }
                #if os(iOS)
                .presentationDetents([.height(440)])
                .presentationDragIndicator(.visible)
                #endif
            }
            .confirmationDialog(
                trf("Mark “%@” as sold?", holding.asset?.displayName ?? ""),
                isPresented: $confirmingSold,
                titleVisibility: .visible
            ) {
                Button(tr("Mark as sold"), role: .destructive) {
                    Haptics.medium()
                    holding.close(on: Date(), source: .manual, in: context)
                    try? context.save()
                    dismiss()
                }
                Button(tr("Cancel"), role: .cancel) {}
            }
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AssetIcon(
                    name: holding.asset?.name ?? "—",
                    symbol: holding.asset?.symbol ?? "",
                    color: exposure.markColor,
                    size: 42
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(holding.asset?.displayName ?? "—")
                        .font(.system(size: 16.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                    let meta = [
                        holding.asset?.symbol,
                        holding.account?.name,
                        exposure.displayName
                    ].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
                    Text(meta)
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(DS.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if !holding.isActive {
                    TagChip(text: tr("Sold"), color: DS.textSecondary)
                }
            }

            Hairline()

            Button {
                Haptics.light()
                updatingBalance = true
            } label: {
                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    if let latest = latestSnapshot {
                        Text(Fmt.money(latest.marketValue, currency))
                            .font(DS.money(34, weight: .semibold))
                            .tracking(-0.6)
                            .foregroundStyle(DS.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                    } else {
                        Text(tr("no valuation"))
                            .font(.system(size: 22, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DS.warning)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Image(systemName: "pencil")
                            .font(.system(size: 11, weight: .semibold))
                        Text(tr("Update balance"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(DS.accentText)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Capsule().fill(DS.accentDark))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressOpacityButtonStyle(scale: 0.99))

            if let pl = latestSnapshot?.unrealizedPL {
                let plColor = pl >= 0 ? FlowPalette.income : FlowPalette.expense
                HStack(spacing: 6) {
                    Text(tr("Unrealized P/L"))
                        .foregroundStyle(DS.textSecondary)
                    Text(Fmt.money(pl, currency, showSign: true))
                        .fontWeight(.medium)
                        .foregroundStyle(plColor)
                    if let rate = latestSnapshot?.returnRate {
                        Text("(\(Fmt.percent(rate.doubleValue)))")
                            .foregroundStyle(plColor)
                    }
                }
                .font(.system(size: 12.5).monospacedDigit())
            }
        }
        .padding(18)
        .surfaceCard(radius: DS.radiusCard)
    }

    private var detailsCard: some View {
        let qty = holding.quantity ?? latestSnapshot?.quantity
        let cost = holding.costBasis ?? latestSnapshot?.costBasis
        return FormCard {
            Menu {
                ForEach(Exposure.allCases) { item in
                    Button {
                        Haptics.selection()
                        holding.asset?.exposure = item
                        try? context.save()
                    } label: {
                        if holding.asset?.exposure == item && holding.asset?.exposureRaw != nil {
                            Label(item.displayName, systemImage: "checkmark")
                        } else {
                            Text(item.displayName)
                        }
                    }
                }
                Divider()
                Button {
                    Haptics.selection()
                    holding.asset?.exposureRaw = nil
                    try? context.save()
                } label: {
                    if holding.asset?.exposureRaw == nil {
                        Label(tr("Automatic"), systemImage: "checkmark")
                    } else {
                        Text(tr("Automatic"))
                    }
                }
            } label: {
                FormRow(title: tr("Exposure"), showsChevron: true) {
                    HStack(spacing: 6) {
                        Circle().fill(exposure.markColor).frame(width: 8, height: 8)
                        Text(exposure.displayName)
                            .font(.system(size: 15, weight: .medium).monospacedDigit())
                            .foregroundStyle(DS.textPrimary)
                    }
                }
            }
            .buttonStyle(RowPressButtonStyle())

            FormDivider()
            FormRow(
                title: tr("Quantity"),
                value: qty.map(Fmt.quantity) ?? "—",
                isPlaceholder: qty == nil,
                action: { editingQuantity = true }
            )
            FormDivider()
            FormRow(
                title: tr("Cost basis"),
                value: cost.map { Fmt.money($0, currency) } ?? "—",
                isPlaceholder: cost == nil,
                action: { editingCost = true }
            )
            if let nav = latestSnapshot?.unitNAV {
                FormDivider()
                FormRow(
                    title: tr("Unit price"),
                    value: Fmt.money(nav, currency),
                    showsChevron: false
                )
            }
        }
    }

    private var snapshotsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("History"))
                .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.textSecondary)
                .padding(.leading, 4)
            FormCard {
                ForEach(Array(sortedSnapshots.prefix(10).enumerated()), id: \.element.id) { index, snap in
                    if index > 0 { FormDivider() }
                    HStack {
                        Text(Fmt.dateMedium.string(from: snap.date))
                            .font(.system(size: 14.5).monospacedDigit())
                            .foregroundStyle(DS.textSecondary)
                        Spacer()
                        Text(Fmt.money(snap.marketValue, currency))
                            .font(DS.money(15, weight: .medium))
                            .foregroundStyle(DS.textPrimary)
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 46)
                }
            }
        }
    }

    private var soldButton: some View {
        Button {
            Haptics.light()
            confirmingSold = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "archivebox")
                    .font(.system(size: 14.5, weight: .medium))
                Text(tr("Mark as sold"))
                    .font(.system(size: 15.5, weight: .medium).monospacedDigit())
            }
            .foregroundStyle(DS.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .surfaceCard(radius: DS.radiusCard)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.98))
    }
}
