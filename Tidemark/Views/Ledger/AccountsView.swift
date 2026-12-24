import SwiftUI
import SwiftData

struct AccountsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @State private var feeds = LedgerFeeds()
    private var transactions: [Transaction] { feeds.records.rows(context) }
    private var accounts: [Account] { feeds.accounts.rows(context) }
    private var rates: [CurrencyRate] { feeds.rates.rows(context) }

    @State private var selectedID: UUID?
    @State private var editingAccount: Account?
    @State private var creating = false
    @State private var editingRecord: Transaction?
    @State private var showArchived = false
    @State private var reconciling = false
    @AppStorage("collapsedAccountGroups") private var collapsedRaw = ""

    private var collapsed: Set<String> { Set(collapsedRaw.split(separator: ",").map(String.init)) }

    private func toggle(_ group: AccountGroup) {
        var set = collapsed
        if set.contains(group.rawValue) { set.remove(group.rawValue) } else { set.insert(group.rawValue) }
        collapsedRaw = set.sorted().joined(separator: ",")
    }

    var body: some View { page.ledgerFeeds(feeds, app: app, section: .accounts) }

    @ViewBuilder private var page: some View {
        let _ = app.amountsHidden
        let snapshot = feeds.derived(app.baseCurrency) {
            PerfLog.time("accounts.snapshot") {
                LedgerSnapshot(transactions: transactions, accounts: accounts, rates: rates, code: app.baseCurrency)
            }
        }
        let visible = snapshot.accounts.filter { showArchived || !$0.isArchived }

        GeometryReader { geometry in
            let wide = geometry.size.width >= 900
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if wide {
                        HStack(alignment: .top, spacing: DS.gridGap) {
                            VStack(spacing: 12) {
                                summary(snapshot)
                                groups(visible, snapshot: snapshot)
                            }
                            .frame(maxWidth: 560)
                            detail(snapshot: snapshot)
                        }
                    } else {
                        summary(snapshot)
                        groups(visible, snapshot: snapshot)
                    }
                }
                .padding(.horizontal, wide ? DS.pagePadding : DS.phoneMargin)
                .padding(.top, wide ? 38 : PageTitle<EmptyView>.pageTop)
                .padding(.bottom, 36)
                .frame(maxWidth: 1300, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .background(DS.page)
        .sheet(item: $editingAccount) { account in
            AccountEditor(account: account, currentBalance: snapshot.balances[account.id] ?? account.openingBalance)
                #if os(iOS)
                .presentationDragIndicator(.visible)
                #endif
        }
        .sheet(isPresented: $creating) {
            AccountEditor(account: nil, currentBalance: 0)
                #if os(iOS)
                .presentationDragIndicator(.visible)
                #endif
        }
        #if os(iOS) && DEBUG
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.openAccountEditor)) { _ in creating = true }
        #endif
        .sheet(isPresented: $reconciling) {
            ReconcileSheet(accounts: snapshot.accounts, balances: snapshot.balances)
                #if os(iOS)
                .presentationDragIndicator(.visible)
                #endif
        }
        .sheet(item: $editingRecord) { RecordDetailView(transaction: $0) }
        #if os(iOS)
        .sheet(item: Binding(get: { snapshot.accounts.first { $0.id == selectedID } },
                             set: { selectedID = $0?.id })) { account in
            AccountDetailSheet(account: account,
                               balance: snapshot.balances[account.id] ?? 0,
                               records: transactions.filter { $0.account?.id == account.id || $0.transferAccount?.id == account.id },
                               onDeleted: { selectedID = nil })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        #endif
    }

    private var header: some View {
        PageTitle(title: tr("Assets")) {
            Menu {
                Button(tr("Reconcile…")) { reconciling = true }
                Toggle(tr("Show archived"), isOn: $showArchived)
            } label: {
                RoundIcon(symbol: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            Button {
                Haptics.light()
                creating = true
            } label: {
                RoundIcon(symbol: "plus", active: true)
            }
            .buttonStyle(PressOpacityButtonStyle())
            .help(tr("Add account"))
        }
        .padding(.bottom, 4)
    }

    private func summary(_ snapshot: LedgerSnapshot) -> some View {
        let net = snapshot.netAssets
        var lent: Decimal = 0
        var borrowed: Decimal = 0
        for account in snapshot.accounts where account.includeInNetWorth && !account.isArchived {
            let value = snapshot.converter.toBase(snapshot.balances[account.id] ?? 0, account.currencyCode)
            if account.group == .receivable { lent += value }
            if account.group == .payable { borrowed += -value }
        }
        return VStack(spacing: TS.cardSpacing) {
            HeroCard(label: tr("Net Assets"), value: Fmt.money(net.assets - net.debts, snapshot.code)) {
                InlineFigure(label: tr("Total"), value: Fmt.money(net.assets, snapshot.code))
                InlineFigure(label: tr("Debts"), value: Fmt.money(net.debts, snapshot.code))
            }
            if borrowed > 0 || lent > 0 {
                HStack(spacing: TS.cardSpacing) {
                    smallCard(tr("Total Borrowing"), Fmt.money(Swift.max(0, borrowed), snapshot.code),
                              icon: "arrow.down", tint: DS.tile, iconColor: FlowPalette.expense)
                    smallCard(tr("Total Lending"), Fmt.money(Swift.max(0, lent), snapshot.code),
                              icon: "arrow.up", tint: DS.tile, iconColor: FlowPalette.income)
                }
            }
        }
    }

    private func smallCard(_ title: String, _ value: String, icon: String, tint: Color, iconColor: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 26, height: 26)
                .background(tint)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(TS.caption)
                    .foregroundStyle(DS.textTertiary)
                    .lineLimit(1)
                Text(value)
                    .font(TS.rowFigure)
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, TS.rowInsetH - 2)
        .padding(.vertical, TS.rowInsetV)
        .frame(maxWidth: .infinity)
        .background(DS.panel)
        .clipShape(RoundedRectangle(cornerRadius: DS.tileRadius, style: .continuous))
    }

    private func baseValue(_ account: Account, _ snapshot: LedgerSnapshot) -> Decimal {
        snapshot.converter.toBase(snapshot.balances[account.id] ?? 0, account.currencyCode)
    }

    @ViewBuilder
    private func groups(_ visible: [Account], snapshot: LedgerSnapshot) -> some View {
        if visible.isEmpty {
            Text(tr("No accounts yet. They are created when you import records, or add one here."))
                .font(DS.body)
                .foregroundStyle(DS.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 120)
        }
        ForEach(AccountGroup.allCases) { group in
            let members = visible.filter { $0.group == group }
                .sorted {
                    let a = Swift.abs(baseValue($0, snapshot).doubleValue)
                    let b = Swift.abs(baseValue($1, snapshot).doubleValue)
                    return a == b ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : a > b
                }
            if !members.isEmpty {
                let isDebtGroup = group == .credit || group == .payable
                let total = members.filter { $0.includeInNetWorth && !$0.isArchived }
                    .reduce(Decimal(0)) { $0 + baseValue($1, snapshot) }
                let displayTotal = isDebtGroup ? Swift.max(0, -total) : total
                let folded = collapsed.contains(group.rawValue)
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        Haptics.light()
                        withAnimation(.snappy(duration: 0.22)) { toggle(group) }
                    } label: {
                        HStack(spacing: 4) {
                            Text(group.displayName)
                                .font(TS.title.weight(.medium))
                                .foregroundStyle(DS.textPrimary)
                            Text("(\(members.count))")
                                .font(TS.label)
                                .foregroundStyle(DS.textTertiary)
                            Spacer(minLength: 8)
                            Text("\(isDebtGroup ? tr("Owed") : tr("Balance")): \(Fmt.money(displayTotal, snapshot.code))")
                                .font(TS.label)
                                .foregroundStyle(DS.textTertiary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11))
                                .foregroundStyle(DS.textTertiary)
                                .rotationEffect(.degrees(folded ? -90 : 0))
                        }
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressOpacityButtonStyle(scale: 0.99))
                    if !folded {
                        VStack(spacing: 0) {
                            ForEach(Array(members.enumerated()), id: \.element.id) { index, account in
                                accountRow(account, snapshot: snapshot)
                                if index < members.count - 1 {
                                    Divider().overlay(DS.border.opacity(0.5)).padding(.leading, TS.rowInsetH + TS.rowIcon + 12)
                                }
                            }
                        }
                        .background(DS.panel)
                        .clipShape(RoundedRectangle(cornerRadius: TS.cardRadius, style: .continuous))
                        .transition(.opacity)
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    private func subtitleLines(_ account: Account) -> [String] {
        var lines: [String] = []
        if !account.note.isEmpty { lines.append(account.note) }
        if !account.cardNumber.isEmpty { lines.append(account.cardNumber) }
        var type = account.typeLabel.isEmpty ? account.guessedTypeLabel : account.typeLabel
        if account.group == .credit, let days = account.daysToBilling() {
            type = "\(type.isEmpty ? "" : "[\(type)] ")\(trf("Billing in %d days", days))"
        }
        if !type.isEmpty { lines.append(type) }
        return lines
    }

    private func accountRow(_ account: Account, snapshot: LedgerSnapshot) -> some View {
        let selected = selectedID == account.id
        let balance = snapshot.balances[account.id] ?? 0
        let isDebt = account.group == .credit || account.group == .payable
        let owed = Swift.max(0, -balance)
        return Button {
            Haptics.light()
            selectedID = selected ? nil : account.id
        } label: {
            HStack(alignment: .center, spacing: 12) {
                AccountIcon(account: account, size: TS.rowIcon)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(account.name)
                            .font(TS.title)
                            .foregroundStyle(DS.textPrimary)
                            .lineLimit(1)
                        if !account.includeInNetWorth { TagChip(text: tr("Not counted"), color: DS.textSecondary) }
                        if account.isArchived { TagChip(text: tr("Archived"), color: DS.textSecondary) }
                    }
                    ForEach(subtitleLines(account), id: \.self) { line in
                        Text(line)
                            .font(TS.caption)
                            .foregroundStyle(DS.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.money(isDebt ? owed : balance, account.currencyCode))
                        .font(TS.rowFigure)
                        .foregroundStyle(!isDebt && balance < 0 ? FlowPalette.expense : DS.textPrimary)
                        .lineLimit(1)
                        .fixedSize()
                    if account.group == .credit, let limit = account.creditLimit {
                        Text("\(tr("Avl Credit")): \(Fmt.money(limit - owed, account.currencyCode))")
                            .font(TS.caption)
                            .foregroundStyle(DS.textTertiary)
                            .lineLimit(1)
                            .fixedSize()
                    } else if account.group == .payable && owed > 0 {
                        Text(tr("Owed"))
                            .font(TS.caption)
                            .foregroundStyle(DS.textTertiary)
                    }
                }
            }
            .padding(.horizontal, TS.rowInsetH)
            .padding(.vertical, TS.rowInsetV)
            .background(selected ? DS.tile : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressButtonStyle())
        .contextMenu {
            Button(tr("Edit…")) { editingAccount = account }
            Button(account.isArchived ? tr("Unarchive") : tr("Archive")) {
                Haptics.selection()
                account.isArchived.toggle()
                account.updatedAt = Date()
                try? context.save()
            }
        }
    }

    @ViewBuilder
    private func detail(snapshot: LedgerSnapshot) -> some View {
        if let account = snapshot.accounts.first(where: { $0.id == selectedID }) {
            accountDetail(account, snapshot: snapshot)
                .frame(maxWidth: .infinity)
        } else {
            Text(tr("Select an account to see its records"))
                .font(DS.body)
                .foregroundStyle(DS.textTertiary)
                .frame(maxWidth: .infinity, minHeight: 300)
        }
    }

    private func accountDetail(_ account: Account, snapshot: LedgerSnapshot) -> some View {
        let records = transactions.filter { $0.account?.id == account.id || $0.transferAccount?.id == account.id }
        let balance = snapshot.balances[account.id] ?? 0
        let isDebt = account.group == .credit || account.group == .payable
        return Panel(title: account.name, accessory: {
            Button(tr("Edit…")) { editingAccount = account }
                .buttonStyle(GhostButtonStyle())
        }) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    StatTile(title: isDebt ? tr("Owed") : tr("Balance"),
                             value: isDebt ? Swift.max(0, -balance) : balance,
                             code: account.currencyCode)
                    StatTile(title: tr("Records"), value: Decimal(records.count), code: "", isCount: true)
                }
                RecordList(transactions: records, showsDate: true, editing: $editingRecord)
            }
        }
    }
}

#if os(iOS)
private struct AccountDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let account: Account
    let balance: Decimal
    let records: [Transaction]
    let onDeleted: () -> Void

    @State private var editingAccount = false
    @State private var editingRecord: Transaction?

    private var isDebt: Bool { account.group == .credit || account.group == .payable }
    private var displayBalance: Decimal { isDebt ? Swift.max(0, -balance) : balance }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 8) {
                    AccountIcon(account: account, size: 24)
                    Text(account.name)
                        .font(.system(size: 17, weight: .medium).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 70)
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(DS.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(DS.tile)
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                    Spacer()
                    Button(tr("Edit")) {
                        Haptics.light()
                        editingAccount = true
                    }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(DS.accentText)
                    .buttonStyle(PressOpacityButtonStyle())
                }
            }
            .padding(.horizontal, DS.phoneMargin)
            .padding(.top, 18)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        StatTile(title: isDebt ? tr("Owed") : tr("Balance"),
                                 value: displayBalance, code: account.currencyCode)
                        if account.group == .credit, let limit = account.creditLimit {
                            StatTile(title: tr("Avl Credit"),
                                     value: limit - displayBalance, code: account.currencyCode)
                        } else {
                            StatTile(title: tr("Records"), value: Decimal(records.count), code: "", isCount: true)
                        }
                    }
                    VStack(spacing: 0) {
                        RecordList(transactions: records, showsDate: true, editing: $editingRecord)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(DS.panel)
                    .clipShape(RoundedRectangle(cornerRadius: DS.panelRadius, style: .continuous))
                }
                .padding(.horizontal, DS.phoneMargin)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .background(DS.page)
        .sheet(isPresented: $editingAccount) {
            AccountEditor(account: account, currentBalance: balance, onDeleted: onDeleted)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingRecord) { RecordDetailView(transaction: $0) }
    }
}
#endif

struct AccountIcon: View {
    let account: Account
    var size: CGFloat = 36

    private var tint: Color {
        switch account.group {
        case .fund: return DS.lime
        case .credit: return DS.violet
        case .recharge: return DS.violetSoft
        case .receivable: return DS.limeSoft
        case .payable: return DS.violetDeep
        }
    }

    var body: some View {
        if let brand = account.brand {
            AccountBrandBadge(brand: brand, size: size)
        } else {
            Text(String(account.name.prefix(1)).uppercased())
                .font(.system(size: size * 0.4, weight: .medium).monospacedDigit())
                .foregroundStyle(account.group == .payable ? Color.white : DS.ink)
                .frame(width: size, height: size)
                .background(tint)
                .clipShape(Circle())
        }
    }
}

struct ReconcileSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let accounts: [Account]
    let balances: [UUID: Decimal]

    @State private var texts: [UUID: String] = [:]
    @State private var archived: Set<UUID> = []
    @State private var showArchived = false

    private static func parse(_ text: String) -> Decimal? {
        Decimal(string: text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ""),
                locale: Locale(identifier: "en_US_POSIX"))
    }

    private func isDebt(_ account: Account) -> Bool { account.group == .credit || account.group == .payable }
    private func computed(_ account: Account) -> Decimal { (balances[account.id] ?? 0).rounded(2) }
    private func displayedComputed(_ account: Account) -> Decimal {
        let raw = computed(account)
        return isDebt(account) ? -raw : raw
    }

    private var visibleAccounts: [Account] {
        accounts.filter { showArchived || !$0.isArchived }
    }

    private var valid: Bool {
        visibleAccounts.allSatisfy { Self.parse(texts[$0.id] ?? "") != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(tr("Cancel")) { dismiss() }
                    .buttonStyle(GhostButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text(tr("Reconcile accounts"))
                    .font(.system(size: 17, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                Button(tr("Save")) { save() }
                    .buttonStyle(AccentButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!valid)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(tr("Enter what each account really holds today. The difference goes into its opening balance; records are not touched."))
                            .font(DS.caption)
                            .foregroundStyle(DS.textSecondary)
                        Spacer(minLength: 8)
                    }
                    Toggle(tr("Show archived"), isOn: $showArchived)
                        .toggleStyle(.switch)
                        .tint(DS.accent)
                        .font(.system(size: 14).monospacedDigit())
                        .foregroundStyle(DS.textSecondary)

                    VStack(spacing: 0) {
                        ForEach(Array(visibleAccounts.enumerated()), id: \.element.id) { index, account in
                            let current = displayedComputed(account)
                            let parsed = Self.parse(texts[account.id] ?? "")
                            let diff = parsed.map { $0 - current } ?? 0
                            let invalid = parsed == nil
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    AccountIcon(account: account, size: 28)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(account.name)
                                            .font(.system(size: 15, weight: .medium).monospacedDigit())
                                            .foregroundStyle(DS.textPrimary)
                                            .lineLimit(1)
                                        Text("\(isDebt(account) ? tr("Owed") : tr("Ledger says")) \(Fmt.money(current, account.currencyCode, maskable: false))")
                                            .font(.system(size: 12).monospacedDigit())
                                            .foregroundStyle(DS.textTertiary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 6)
                                    if diff != 0 && !invalid {
                                        Text(Fmt.money(diff, account.currencyCode, showSign: true, maskable: false))
                                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                                            .foregroundStyle(DS.accentText)
                                    }
                                }
                                HStack(spacing: 10) {
                                    TextField("", text: Binding(get: { texts[account.id] ?? "" },
                                                                set: { texts[account.id] = $0 }))
                                        .textFieldStyle(.plain)
                                        .signedAmountKeyboard()
                                        .font(.system(size: 15).monospacedDigit())
                                        .foregroundStyle(DS.textPrimary)
                                        .padding(.horizontal, 12)
                                        .frame(height: 36)
                                        .background(DS.tile)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .strokeBorder(invalid ? FlowPalette.expense : .clear, lineWidth: 1)
                                        )
                                    Toggle(tr("Archived"), isOn: Binding(
                                        get: { archived.contains(account.id) },
                                        set: { if $0 { archived.insert(account.id) } else { archived.remove(account.id) } }))
                                        .toggleStyle(LimeCheckboxStyle())
                                        .font(.system(size: 13).monospacedDigit())
                                        .foregroundStyle(DS.textSecondary)
                                        .fixedSize()
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            if index < visibleAccounts.count - 1 {
                                Divider().overlay(DS.border.opacity(0.5)).padding(.leading, 54)
                            }
                        }
                    }
                    .background(DS.panel)
                    .clipShape(RoundedRectangle(cornerRadius: DS.panelRadius, style: .continuous))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 560, height: 560)
        #endif
        .onAppear {
            for account in accounts {
                texts[account.id] = NSDecimalNumber(decimal: displayedComputed(account)).stringValue
                if account.isArchived { archived.insert(account.id) }
            }
        }
    }

    private func save() {
        for account in visibleAccounts {
            guard let entered = Self.parse(texts[account.id] ?? "") else { continue }
            let actual = isDebt(account) ? -entered : entered
            let difference = actual - computed(account)
            let isArchived = archived.contains(account.id)
            guard difference != 0 || isArchived != account.isArchived else { continue }
            account.openingBalance += difference
            account.isArchived = isArchived
            account.updatedAt = Date()
        }
        try? context.save()
        Haptics.success()
        dismiss()
    }
}
