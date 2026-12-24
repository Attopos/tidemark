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

private struct SheetHeader<Trailing: View>: View {
    let title: String
    var back: Bool
    @ViewBuilder var trailing: Trailing
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Text(title)
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: back ? "chevron.left" : "xmark")
                        .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(DS.tile)
                        .clipShape(Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PressOpacityButtonStyle())
                .accessibilityLabel(tr(back ? "Back" : "Close"))
                Spacer()
                trailing
            }
        }
        .padding(.horizontal, AccountForm.margin)
        .padding(.top, 18)
        .padding(.bottom, 12)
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
            SheetHeader(title: tr("Choose Type"), back: false) { EmptyView() }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(DS.textTertiary)
                TextField(tr("Search"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DS.textTertiary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(DS.tile)
            .clipShape(RoundedRectangle(cornerRadius: DS.radiusInner, style: .continuous))
            .padding(.horizontal, AccountForm.margin)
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
                                VStack(spacing: 0) {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { index, preset in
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
                                        if index < items.count - 1 {
                                            Hairline(inset: 66)
                                        }
                                    }
                                }
                                .surfaceCard(radius: DS.radiusCard)
                            }
                        }
                    }
                }
                .padding(.horizontal, AccountForm.margin)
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

    static var margin: CGFloat {
        #if os(iOS)
        DS.phoneMargin
        #else
        22
        #endif
    }

    private static var currencies: [String] {
        let first = ["CNY", "USD", "EUR", "HKD", "JPY", "GBP"]
        return first + Fmt.currencySymbols.keys.filter { !first.contains($0) }.sorted()
    }

    @State private var name: String
    @State private var group: AccountGroup
    @State private var cardNumber: String
    @State private var typeLabel: String
    @State private var limitText: String
    @State private var billingText: String
    @State private var repaymentText: String
    @State private var currency: String
    @State private var balanceText: String
    @State private var note: String
    @State private var counted: Bool
    @State private var archived: Bool
    @State private var canDelete = false
    @State private var confirmingDelete = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case name, balance, cardNumber, typeLabel, note, limit, billing, repayment }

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
        _limitText = State(initialValue: account?.creditLimit.map { NSDecimalNumber(decimal: $0).stringValue } ?? "")
        _billingText = State(initialValue: account?.billingDay.map(String.init) ?? "")
        _repaymentText = State(initialValue: account?.repaymentDay.map(String.init) ?? "")
        _currency = State(initialValue: account?.currencyCode ?? "CNY")
        let owes = group == .credit || group == .payable
        let shown = (owes ? -currentBalance : currentBalance).rounded(2)
        _balanceText = State(initialValue: account == nil ? "" : NSDecimalNumber(decimal: shown).stringValue)
        _note = State(initialValue: account?.note ?? "")
        _counted = State(initialValue: account?.includeInNetWorth ?? true)
        _archived = State(initialValue: account?.isArchived ?? false)
    }

    private var owes: Bool { group == .credit || group == .payable }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    private var conflictingAccount: Account? {
        allAccounts.first {
            $0.id != account?.id && $0.name.trimmingCharacters(in: .whitespaces).lowercased() == trimmedName.lowercased()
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

    private var balance: Decimal? {
        let text = balanceText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        if text.isEmpty { return 0 }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    private func parsedDay(_ text: String) -> (valid: Bool, value: Int?) {
        let cleaned = text.trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty { return (true, nil) }
        guard let v = Int(cleaned), (1...31).contains(v) else { return (false, nil) }
        return (true, v)
    }

    private var parsedLimit: (valid: Bool, value: Decimal?) {
        let cleaned = limitText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        if cleaned.isEmpty { return (true, nil) }
        guard let v = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")), v >= 0 else { return (false, nil) }
        return (true, v)
    }

    private var creditFieldsValid: Bool {
        guard group == .credit else { return true }
        return parsedLimit.valid && parsedDay(billingText).valid && parsedDay(repaymentText).valid
    }

    private var canSave: Bool { !trimmedName.isEmpty && !nameTaken && balance != nil && creditFieldsValid }

    private var showsCardNumber: Bool {
        preset?.asksCardNumber ?? true || !cardNumber.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: account == nil ? tr("Add account") : tr("Edit account"), back: account == nil) {
                Button { save() } label: {
                    Text(tr("Save"))
                        .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(canSave ? DS.heroInk : DS.textTertiary)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .background(canSave ? DS.accent : DS.tile)
                        .clipShape(Capsule())
                }
                .buttonStyle(PressOpacityButtonStyle())
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 10) {
                        AccountBrandBadge(brand: badge, size: 64)
                        Text(typeLabel.isEmpty ? group.displayName : typeLabel)
                            .font(.system(size: 14).monospacedDigit())
                            .foregroundStyle(DS.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)

                    card {
                        textRow(tr("Name"), text: $name, prompt: tr("e.g. BOC, WeChat"), field: .name)
                        if let conflict = conflictingAccount {
                            Text(conflict.isArchived
                                 ? tr("An archived account already has this name.")
                                 : tr("Another account already has this name."))
                                .font(.system(size: 12.5).monospacedDigit())
                                .foregroundStyle(FlowPalette.expense)
                                .padding(.horizontal, 18)
                                .padding(.bottom, 10)
                        }
                        divider
                        textRow(owes ? tr("Owed now") : tr("Balance"), text: $balanceText, prompt: "0.00",
                                keyboard: .signedAmount, field: .balance)
                        if balance == nil {
                            Text(tr("Enter a valid number"))
                                .font(.system(size: 12.5).monospacedDigit())
                                .foregroundStyle(FlowPalette.expense)
                                .padding(.horizontal, 18)
                                .padding(.bottom, 10)
                        }
                        divider
                        HStack {
                            label(tr("Currency"))
                            Spacer()
                            Picker("", selection: $currency) {
                                ForEach(Self.currencies, id: \.self) { code in
                                    Text("\(code) \(Fmt.symbol(for: code).trimmingCharacters(in: .whitespaces))").tag(code)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .tint(DS.textSecondary)
                            .fixedSize()
                        }
                        .padding(.horizontal, 18)
                        .frame(minHeight: 54)
                        if account != nil {
                            divider
                            HStack {
                                label(tr("Group"))
                                Spacer()
                                Picker("", selection: $group) {
                                    ForEach(AccountGroup.allCases) { item in
                                        Text(item.displayName).tag(item)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .tint(DS.textSecondary)
                                .fixedSize()
                            }
                            .padding(.horizontal, 18)
                            .frame(minHeight: 54)
                        }
                    }

                    if account != nil {
                        Text(tr("Changing this moves the opening balance; records stay as they are."))
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                            .padding(.horizontal, 18)
                    }

                    card {
                        if showsCardNumber {
                            textRow(tr("Card number"), text: $cardNumber, prompt: tr("Optional"), field: .cardNumber)
                            divider
                        }
                        textRow(tr("Type"), text: $typeLabel, prompt: tr("Optional"), field: .typeLabel)
                        divider
                        textRow(tr("Description"), text: $note, prompt: tr("Optional"), field: .note)
                    }

                    if group == .credit {
                        card {
                            textRow(tr("Credit limit"), text: $limitText, prompt: tr("Optional"),
                                    keyboard: .amount, field: .limit)
                            if !parsedLimit.valid {
                                Text(tr("Enter a valid number"))
                                    .font(.system(size: 12.5).monospacedDigit())
                                    .foregroundStyle(FlowPalette.expense)
                                    .padding(.horizontal, 18)
                                    .padding(.bottom, 10)
                            }
                            divider
                            textRow(tr("Statement day"), text: $billingText, prompt: "1–31",
                                    keyboard: .integer, field: .billing)
                            if !parsedDay(billingText).valid {
                                Text(tr("Enter a day between 1 and 31"))
                                    .font(.system(size: 12.5).monospacedDigit())
                                    .foregroundStyle(FlowPalette.expense)
                                    .padding(.horizontal, 18)
                                    .padding(.bottom, 10)
                            }
                            divider
                            textRow(tr("Payment day"), text: $repaymentText, prompt: "1–31",
                                    keyboard: .integer, field: .repayment)
                            if !parsedDay(repaymentText).valid {
                                Text(tr("Enter a day between 1 and 31"))
                                    .font(.system(size: 12.5).monospacedDigit())
                                    .foregroundStyle(FlowPalette.expense)
                                    .padding(.horizontal, 18)
                                    .padding(.bottom, 10)
                            }
                        }
                    }

                    card {
                        toggleRow(tr("Count in net worth"), isOn: $counted)
                        if account != nil {
                            divider
                            toggleRow(tr("Archived"), isOn: $archived)
                        }
                    }

                    if canDelete, let account {
                        Button {
                            Haptics.light()
                            confirmingDelete = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "trash").font(.system(size: 15, weight: .medium))
                                Text(tr("Delete account")).font(.system(size: 15.5, weight: .semibold).monospacedDigit())
                            }
                            .foregroundStyle(DS.accentText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(FlowPalette.expense.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: DS.radiusCard, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: DS.radiusCard, style: .continuous)
                                    .strokeBorder(FlowPalette.expense.opacity(0.24), lineWidth: 0.5)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressOpacityButtonStyle(scale: 0.98))
                        .confirmationDialog(trf("Delete “%@”?", account.name),
                                            isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button(tr("Delete"), role: .destructive) {
                                Haptics.medium()
                                onDeleted?()
                                dismissAll()
                                context.delete(account)
                                try? context.save()
                            }
                            Button(tr("Cancel"), role: .cancel) {}
                        }
                    }
                }
                .padding(.horizontal, Self.margin)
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
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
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

    fileprivate enum KeyboardKind { case text, amount, signedAmount, integer }

    private var divider: some View {
        Hairline(inset: 18)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .surfaceCard(radius: DS.radiusCard)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16).monospacedDigit())
            .foregroundStyle(DS.textPrimary)
            .fixedSize()
    }

    private func textRow(_ title: String, text: Binding<String>, prompt: String,
                         keyboard: KeyboardKind = .text, field: Field) -> some View {
        HStack(spacing: 14) {
            label(title)
            TextField("", text: text, prompt: Text(prompt).foregroundStyle(DS.textTertiary))
                .textFieldStyle(.plain)
                .font(.system(size: 16).monospacedDigit())
                .foregroundStyle(DS.textSecondary)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .focused($focusedField, equals: field)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
                .modifier(FieldKeyboard(kind: keyboard))
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 54)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { label(title) }
            .toggleStyle(.switch)
            .tint(DS.accent)
            .padding(.horizontal, 18)
            .frame(minHeight: 54)
    }

    private func save() {
        guard canSave, let balance else { return }
        let target = account ?? Account(name: trimmedName, kind: resolvedKind, currencyCode: currency)
        target.name = trimmedName
        target.group = group
        target.kind = resolvedKind
        target.cardNumber = cardNumber.trimmingCharacters(in: .whitespaces)
        target.typeLabel = typeLabel.trimmingCharacters(in: .whitespaces)
        target.creditLimit = group == .credit ? parsedLimit.value : nil
        target.billingDay = group == .credit ? parsedDay(billingText).value : nil
        target.repaymentDay = group == .credit ? parsedDay(repaymentText).value : nil
        target.currencyCode = currency
        target.note = note
        target.includeInNetWorth = counted
        target.isArchived = archived
        target.updatedAt = Date()
        let entered = owes ? -balance : balance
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

private struct FieldKeyboard: ViewModifier {
    let kind: AccountForm.KeyboardKind
    func body(content: Content) -> some View {
        switch kind {
        case .text: content
        case .amount: content.amountKeyboard()
        case .signedAmount: content.signedAmountKeyboard()
        case .integer: content.integerKeyboard()
        }
    }
}
