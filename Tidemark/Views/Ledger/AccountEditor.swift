import SwiftUI
import SwiftData

struct AccountTypePreset: Identifiable, Hashable {
    let label: String
    let group: AccountGroup
    var kind: AccountKind? = nil
    let brand: AccountBrand
    var asksCardNumber = false

    var id: String { label }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.label == rhs.label }
    func hash(into hasher: inout Hasher) { hasher.combine(label) }

    static let all: [AccountTypePreset] = [
        .init(label: "Cash", group: .fund, kind: .cash, brand: .symbol("wallet.bifold.fill", color: 0xF5B83D)),
        .init(label: "Debit Card", group: .fund, brand: .symbol("creditcard.fill", color: 0xF5B83D), asksCardNumber: true),
        .init(label: "Alipay", group: .fund, brand: .glyph("acct-alipay", color: 0x1677FF)),
        .init(label: "Yu'E Bao", group: .fund, brand: .glyph("acct-alipay", color: 0xFF6A00)),
        .init(label: "WeChat Wallet", group: .fund, brand: .glyph("acct-wechat", color: 0x07C160)),
        .init(label: "QQ Wallet", group: .fund, brand: .glyph("acct-qq", color: 0x12B7F5)),
        .init(label: "Douyin Wallet", group: .fund, brand: .glyph("acct-tiktok", color: 0x000000)),
        .init(label: "Meituan Wallet", group: .fund, brand: .glyph("acct-meituan", color: 0xFFC300)),
        .init(label: "Apple Cash", group: .fund, brand: .glyph("acct-applepay", color: 0x000000)),
        .init(label: "PayPal", group: .fund, brand: .glyph("acct-paypal", color: 0x003087)),
        .init(label: "Wise", group: .fund, brand: .glyph("acct-wise", color: 0x163300)),
        .init(label: "Revolut", group: .fund, brand: .glyph("acct-revolut", color: 0x0075EB)),
        .init(label: "N26", group: .fund, brand: .glyph("acct-n26", color: 0x36A18B)),
        .init(label: "Monzo", group: .fund, brand: .glyph("acct-monzo", color: 0xFF4F40)),
        .init(label: "Venmo", group: .fund, brand: .glyph("acct-venmo", color: 0x008CFF)),
        .init(label: "Cash App", group: .fund, brand: .glyph("acct-cashapp", color: 0x00C244)),
        .init(label: "Payoneer", group: .fund, brand: .glyph("acct-payoneer", color: 0xFF4800)),
        .init(label: "Kakao Pay", group: .fund, brand: .glyph("acct-kakao", color: 0x3C1E1E)),
        .init(label: "LINE Pay", group: .fund, brand: .glyph("acct-line", color: 0x06C755)),
        .init(label: "Naver Pay", group: .fund, brand: .glyph("acct-naver", color: 0x03C75A)),
        .init(label: "GrabPay", group: .fund, brand: .glyph("acct-grab", color: 0x00B14F)),
        .init(label: "GoPay", group: .fund, brand: .glyph("acct-gojek", color: 0x00AA13)),
        .init(label: "Credit Card", group: .credit, brand: .symbol("creditcard.fill", color: 0x8E8A96), asksCardNumber: true),
        .init(label: "Huabei", group: .credit, brand: .glyph("acct-alipay", color: 0x1677FF)),
        .init(label: "Douyin Monthly", group: .credit, brand: .glyph("acct-tiktok", color: 0x000000)),
        .init(label: "Meituan Monthly", group: .credit, brand: .glyph("acct-meituan", color: 0xFFC300)),
        .init(label: "Visa", group: .credit, brand: .glyph("acct-visa", color: 0x1A1F71), asksCardNumber: true),
        .init(label: "Mastercard", group: .credit, brand: .mastercard, asksCardNumber: true),
        .init(label: "American Express", group: .credit, brand: .glyph("acct-americanexpress", color: 0x2E77BC), asksCardNumber: true),
        .init(label: "JCB", group: .credit, brand: .glyph("acct-jcb", color: 0x0B4EA2), asksCardNumber: true),
        .init(label: "Discover", group: .credit, brand: .glyph("acct-discover", color: 0xFF6000), asksCardNumber: true),
        .init(label: "Diners Club", group: .credit, brand: .glyph("acct-dinersclub", color: 0x004C97), asksCardNumber: true),
        .init(label: "Klarna", group: .credit, brand: .glyph("acct-klarna", color: 0x17120F)),
        .init(label: "Membership Card", group: .recharge, brand: .symbol("person.text.rectangle.fill", color: 0xE07A2F)),
        .init(label: "Transit Card", group: .recharge, brand: .symbol("tram.fill", color: 0x2E8BFF)),
        .init(label: "Meal Card", group: .recharge, brand: .symbol("fork.knife", color: 0xF08C2E)),
        .init(label: "Phone Credit", group: .recharge, brand: .symbol("phone.fill", color: 0x34C759)),
        .init(label: "Gas Card", group: .recharge, brand: .symbol("fuelpump.fill", color: 0xE5484D)),
        .init(label: "Gift Card", group: .recharge, brand: .symbol("gift.fill", color: 0xD94F9A)),
        .init(label: "Lend", group: .receivable, brand: .symbol("arrow.up.right", color: 0xC4276A)),
        .init(label: "Deposit", group: .receivable, brand: .symbol("lock.fill", color: 0x8E8E93)),
        .init(label: "Reimbursement", group: .receivable, brand: .symbol("arrow.uturn.left", color: 0x30B0C7)),
        .init(label: "Borrow", group: .payable, brand: .symbol("arrow.down.left", color: 0x8E8A96)),
        .init(label: "Loan", group: .payable, brand: .symbol("building.columns.fill", color: 0x3A3740)),
        .init(label: "Mortgage", group: .payable, brand: .symbol("house.fill", color: 0x8E8A96)),
    ]
}

struct AccountEditor: View {
    let account: Account?
    let currentBalance: Decimal
    var onDeleted: (() -> Void)? = nil
    @State private var path: [AccountTypePreset] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let account {
                AccountForm(account: account, preset: nil, currentBalance: currentBalance, onDeleted: onDeleted)
            } else {
                NavigationStack(path: $path) {
                    AccountTypePicker()
                        .navigationDestination(for: AccountTypePreset.self) { preset in
                            AccountForm(account: nil, preset: preset, currentBalance: 0, onSaved: { dismiss() })
                                #if os(iOS)
                                .toolbar(.hidden, for: .navigationBar)
                                #endif
                        }
                }
            }
        }
        #if os(macOS)
        .frame(width: 460, height: 660)
        #endif
        #if os(iOS) && DEBUG
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.pushAccountType)) { _ in
            path = [AccountTypePreset.all[1]]
        }
        #endif
    }
}

struct AccountTypePicker: View {
    @State private var folded: Set<AccountGroup> = []
    @State private var query = ""

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private func presets(for group: AccountGroup) -> [AccountTypePreset] {
        let inGroup = AccountTypePreset.all.filter { $0.group == group }
        guard !trimmedQuery.isEmpty else { return inGroup }
        return inGroup.filter {
            $0.label.lowercased().contains(trimmedQuery) || tr($0.label).lowercased().contains(trimmedQuery)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ModalBar(title: tr("Choose Type"), leading: .close)

            SearchField(placeholder: tr("Search"), text: $query)
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(AccountGroup.allCases) { group in
                        let items = presets(for: group)
                        if !items.isEmpty {
                            let isFolded = trimmedQuery.isEmpty && folded.contains(group)
                            Button {
                                Haptics.light()
                                withAnimation(.snappy(duration: 0.2)) {
                                    if folded.contains(group) { folded.remove(group) } else { folded.insert(group) }
                                }
                            } label: {
                                HStack {
                                    Text(group.displayName)
                                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(DS.textPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                                        .foregroundStyle(DS.textTertiary)
                                        .rotationEffect(.degrees(isFolded ? -90 : 0))
                                }
                                .padding(.horizontal, 4)
                                .padding(.top, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressOpacityButtonStyle(scale: 0.99))
                            if !isFolded {
                                FormCard {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { index, preset in
                                        if index > 0 { FormDivider(inset: 66) }
                                        NavigationLink(value: preset) {
                                            HStack(spacing: 14) {
                                                AccountBrandBadge(brand: preset.brand, size: 36)
                                                Text(tr(preset.label))
                                                    .font(.system(size: 15.5, weight: .medium).monospacedDigit())
                                                    .foregroundStyle(DS.textPrimary)
                                                Spacer()
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                                                    .foregroundStyle(DS.textTertiary)
                                            }
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 12)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(RowPressButtonStyle())
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(DS.page)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }
}

struct AccountForm: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allAccounts: [Account]

    let account: Account?
    let preset: AccountTypePreset?
    let currentBalance: Decimal
    let onSaved: (() -> Void)?
    let onDeleted: (() -> Void)?

    private enum PadField: String, Identifiable {
        case balance, creditLimit
        var id: String { rawValue }
    }

    @State private var name: String
    @State private var group: AccountGroup
    @State private var cardNumber: String
    @State private var typeLabel: String
    @State private var creditLimitValue: Decimal?
    @State private var billingDay: Int?
    @State private var repaymentDay: Int?
    @State private var currency: String
    @State private var balanceValue: Decimal
    @State private var note: String
    @State private var counted: Bool
    @State private var archived: Bool
    @State private var canDelete = false
    @State private var pickingCurrency = false
    @State private var activePad: PadField?

    init(account: Account?, preset: AccountTypePreset?, currentBalance: Decimal,
         onSaved: (() -> Void)? = nil, onDeleted: (() -> Void)? = nil) {
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        self.account = account
        self.preset = preset
        self.currentBalance = currentBalance
        let group = account?.group ?? preset?.group ?? .fund
        _name = State(initialValue: account?.name ?? "")
        _group = State(initialValue: group)
        _cardNumber = State(initialValue: account?.cardNumber ?? "")
        _typeLabel = State(initialValue: account?.typeLabel ?? preset.map { tr($0.label) } ?? "")
        _creditLimitValue = State(initialValue: account?.creditLimit)
        _billingDay = State(initialValue: account?.billingDay)
        _repaymentDay = State(initialValue: account?.repaymentDay)
        _currency = State(initialValue: account?.currencyCode ?? "CNY")
        let owes = group == .credit || group == .payable
        let shown = (owes ? -currentBalance : currentBalance).rounded(2)
        _balanceValue = State(initialValue: account == nil ? 0 : shown)
        _note = State(initialValue: account?.note ?? "")
        _counted = State(initialValue: account?.includeInNetWorth ?? true)
        _archived = State(initialValue: account?.isArchived ?? false)
    }

    private var owes: Bool { group == .credit || group == .payable }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    private var conflictingAccount: Account? {
        allAccounts.first {
            !$0.isDeleted && $0.id != account?.id && $0.name.trimmingCharacters(in: .whitespaces).lowercased() == trimmedName.lowercased()
        }
    }

    private var nameTaken: Bool { conflictingAccount != nil }

    private var resolvedKind: AccountKind {
        if let kind = preset?.kind { return kind }
        guard group == .fund else { return group.kind }
        let text = "\(name) \(typeLabel)".lowercased()
        if account?.kind == .cash || text.contains("cash") || text.contains("现金") { return .cash }
        return .payment
    }

    private var badge: AccountBrand {
        AccountBrand.match(name: trimmedName, typeLabel: typeLabel, currency: currency, isCash: resolvedKind == .cash)
            ?? preset?.brand ?? .symbol("building.columns.fill", color: 0x6B6C70)
    }

    private var canSave: Bool { !trimmedName.isEmpty && !nameTaken }

    private var showsCardNumber: Bool {
        preset?.asksCardNumber ?? true || !cardNumber.isEmpty
    }

    var body: some View {
        if let account, (account.isDeleted || account.modelContext == nil) {
            Color.clear
        } else {
            VStack(spacing: 0) {
                ModalBar(
                    title: account == nil ? tr("Add account") : tr("Edit account"),
                    leading: account == nil ? .back : .close
                ) {
                    ModalCommitButton(title: tr("Save"), enabled: canSave) {
                        save()
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(spacing: 10) {
                            AccountBrandBadge(brand: badge, size: 60)
                            Text(typeLabel.isEmpty ? group.displayName : typeLabel)
                                .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)

                        FormCard {
                            FormTextRow(
                                title: tr("Name"),
                                text: $name,
                                prompt: tr("e.g. BOC, WeChat"),
                                error: conflictingAccount.map {
                                    $0.isArchived
                                        ? tr("An archived account already has this name.")
                                        : tr("Another account already has this name.")
                                }
                            )
                            FormDivider()
                            FormRow(
                                title: owes ? tr("Owed now") : tr("Balance"),
                                value: Fmt.money(balanceValue, currency, maskable: false),
                                action: { activePad = .balance }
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
                            if account != nil {
                                FormDivider()
                                Menu {
                                    ForEach(AccountGroup.allCases) { item in
                                        Button {
                                            Haptics.selection()
                                            group = item
                                        } label: {
                                            if group == item {
                                                Label(item.displayName, systemImage: "checkmark")
                                            } else {
                                                Text(item.displayName)
                                            }
                                        }
                                    }
                                } label: {
                                    FormRow(title: tr("Group"), value: group.displayName, showsChevron: true)
                                }
                                .buttonStyle(RowPressButtonStyle())
                            }
                        }

                        if account != nil {
                            FormNote(text: tr("Changing this moves the opening balance; records stay as they are."))
                        }

                        FormCard {
                            if showsCardNumber {
                                FormTextRow(title: tr("Card number"), text: $cardNumber, prompt: tr("Optional"))
                                FormDivider()
                            }
                            FormTextRow(title: tr("Type"), text: $typeLabel, prompt: tr("Optional"))
                            FormDivider()
                            FormTextRow(title: tr("Description"), text: $note, prompt: tr("Optional"))
                        }

                        if group == .credit {
                            FormCard {
                                FormRow(
                                    title: tr("Credit limit"),
                                    value: creditLimitValue.map { Fmt.money($0, currency, maskable: false) } ?? tr("Optional"),
                                    isPlaceholder: creditLimitValue == nil,
                                    action: { activePad = .creditLimit }
                                )
                                FormDivider()
                                dayPickerRow(title: tr("Statement day"), selection: $billingDay)
                                FormDivider()
                                dayPickerRow(title: tr("Payment day"), selection: $repaymentDay)
                            }
                        }

                        FormCard {
                            FormToggleRow(title: tr("Count in net worth"), isOn: $counted)
                            if account != nil {
                                FormDivider()
                                FormToggleRow(title: tr("Archived"), isOn: $archived)
                            }
                        }

                        if canDelete, let account {
                            DestructiveCardButton(
                                title: tr("Delete account"),
                                confirmTitle: trf("Delete “%@”?", account.name)
                            ) {
                                let target = account
                                onDeleted?()
                                dismissAll()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                    guard !target.isDeleted, target.modelContext != nil else { return }
                                    context.delete(target)
                                    try? context.save()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
            .background(DS.page)
            .onAppear {
                if account == nil { currency = app.baseCurrency }
                if let account {
                    let id = account.id
                    let desc = FetchDescriptor<Transaction>(predicate: #Predicate {
                        $0.account?.id == id || $0.transferAccount?.id == id
                    })
                    canDelete = ((try? context.fetchCount(desc)) ?? 1) == 0
                }
            }
            .sheet(isPresented: $pickingCurrency) {
                CurrencyPickerSheet(selected: currency) { currency = $0 }
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    #endif
            }
            .sheet(item: $activePad) { field in
                switch field {
                case .balance:
                    AmountPadSheet(
                        title: owes ? tr("Owed now") : tr("Balance"),
                        subtitle: trimmedName.isEmpty ? nil : trimmedName,
                        currency: currency,
                        initial: balanceValue,
                        allowsZero: true,
                        allowsNegative: !owes
                    ) { if let v = $0 { balanceValue = v } }
                    #if os(iOS)
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                    #endif
                case .creditLimit:
                    AmountPadSheet(
                        title: tr("Credit limit"),
                        subtitle: trimmedName.isEmpty ? nil : trimmedName,
                        currency: currency,
                        initial: creditLimitValue,
                        allowsZero: false,
                        allowsEmpty: true
                    ) { creditLimitValue = $0 }
                    #if os(iOS)
                    .presentationDetents([.height(440)])
                    .presentationDragIndicator(.visible)
                    #endif
                }
            }
        }
    }

    private func dayPickerRow(title: String, selection: Binding<Int?>) -> some View {
        Menu {
            Button {
                Haptics.selection()
                selection.wrappedValue = nil
            } label: {
                if selection.wrappedValue == nil {
                    Label(tr("None"), systemImage: "checkmark")
                } else {
                    Text(tr("None"))
                }
            }
            Divider()
            ForEach(1...31, id: \.self) { day in
                Button {
                    Haptics.selection()
                    selection.wrappedValue = day
                } label: {
                    if selection.wrappedValue == day {
                        Label("\(day)", systemImage: "checkmark")
                    } else {
                        Text("\(day)")
                    }
                }
            }
        } label: {
            FormRow(
                title: title,
                value: selection.wrappedValue.map(String.init) ?? tr("Optional"),
                isPlaceholder: selection.wrappedValue == nil,
                showsChevron: true
            )
        }
        .buttonStyle(RowPressButtonStyle())
    }

    private func save() {
        guard canSave else { return }
        let target = account ?? Account(name: trimmedName, kind: resolvedKind, currencyCode: currency)
        target.name = trimmedName
        target.group = group
        target.kind = resolvedKind
        target.cardNumber = cardNumber.trimmingCharacters(in: .whitespaces)
        target.typeLabel = typeLabel.trimmingCharacters(in: .whitespaces)
        target.creditLimit = group == .credit ? creditLimitValue : nil
        target.billingDay = group == .credit ? billingDay : nil
        target.repaymentDay = group == .credit ? repaymentDay : nil
        target.currencyCode = currency
        target.note = note
        target.includeInNetWorth = counted
        target.isArchived = archived
        target.updatedAt = Date()
        let entered = owes ? -balanceValue : balanceValue
        target.openingBalance += entered - currentBalance.rounded(2)
        if account == nil { context.insert(target) }
        try? context.save()
        Haptics.success()
        dismissAll()
    }

    private func dismissAll() {
        if let onSaved { onSaved() } else { dismiss() }
    }
}
