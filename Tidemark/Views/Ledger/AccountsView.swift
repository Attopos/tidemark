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
                InlineFigure(label: tr("Debts"), value: Fmt.money(net.debts, snapshot.code),
                             valueColor: net.debts > 0 ? FlowPalette.expense : DS.textPrimary)
            }
            if borrowed > 0 || lent > 0 {
                HStack(spacing: TS.cardSpacing) {
                    smallCard(tr("Total Borrowing"), Fmt.money(Swift.max(0, borrowed), snapshot.code),
                              icon: "arrow.down.left", iconColor: FlowPalette.expense)
                    smallCard(tr("Total Lending"), Fmt.money(Swift.max(0, lent), snapshot.code),
                              icon: "arrow.up.right", iconColor: FlowPalette.income)
                }
            }
        }
    }

    private func smallCard(_ title: String, _ value: String, icon: String, iconColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(iconColor)
                Text(title)
                    .font(TS.caption)
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(TS.figure)
                .foregroundStyle(DS.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(radius: DS.radiusCard)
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
                        HStack(spacing: 5) {
                            Text(group.displayName)
                                .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(DS.textPrimary)
                            Text("\(members.count)")
                                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.textTertiary)
                            Spacer(minLength: 8)
                            Text("\(isDebtGroup ? tr("Owed") : tr("Balance")) \(Fmt.money(displayTotal, snapshot.code))")
                                .font(TS.label)
                                .foregroundStyle(DS.textSecondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DS.textTertiary)
                                .rotationEffect(.degrees(folded ? -90 : 0))
                        }
                        .padding(.horizontal, 4)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressOpacityButtonStyle(scale: 0.99))
                    if !folded {
                        VStack(spacing: 0) {
                            ForEach(Array(members.enumerated()), id: \.element.id) { index, account in
                                accountRow(account, snapshot: snapshot)
                                if index < members.count - 1 {
                                    Hairline(inset: TS.rowInsetH + TS.rowIcon + 12)
                                }
                            }
                        }
                        .surfaceCard(radius: DS.radiusCard)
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
                    let subtitle = subtitleLines(account).joined(separator: " · ")
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(TS.caption)
                            .foregroundStyle(DS.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)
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
        if account.isDeleted || account.modelContext == nil {
            Color.clear
        } else {
            VStack(spacing: 0) {
                ModalBar(title: account.name, leading: .close) {
                    AccountIcon(account: account, size: 24)
                } trailing: {
                    Button(tr("Edit")) {
                        Haptics.light()
                        editingAccount = true
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.accentText)
                    .buttonStyle(PressOpacityButtonStyle())
                }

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
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .surfaceCard(radius: DS.radiusCard)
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
}
#endif

struct AccountIcon: View {
    let account: Account
    var size: CGFloat = 36

    var body: some View {
        if let brand = account.brand {
            AccountBrandBadge(brand: brand, size: size)
        } else {
            Text(String(account.name.prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .frame(width: size, height: size)
                .background(DS.tile)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(DS.border.opacity(0.6), lineWidth: 0.5))
        }
    }
}

struct ReconcileSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let accounts: [Account]
    let balances: [UUID: Decimal]

    @State private var values: [UUID: Decimal] = [:]
    @State private var archived: Set<UUID> = []
    @State private var showArchived = false
    @State private var editingAccount: Account?

    private func isDebt(_ account: Account) -> Bool { account.group == .credit || account.group == .payable }
    private func computed(_ account: Account) -> Decimal { (balances[account.id] ?? 0).rounded(2) }
    private func displayedComputed(_ account: Account) -> Decimal {
        let raw = computed(account)
        return isDebt(account) ? -raw : raw
    }

    private var visibleAccounts: [Account] {
        accounts.filter { !$0.isDeleted && $0.modelContext != nil && (showArchived || !$0.isArchived) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ModalBar(title: tr("Reconcile accounts"), leading: .close) {
                ModalCommitButton(title: tr("Save")) {
                    save()
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FormNote(text: tr("Tap any account to enter what it actually holds today. The difference adjusts its opening balance; records stay untouched."))

                    FormCard {
                        FormToggleRow(title: tr("Show archived"), isOn: $showArchived)
                    }

                    if !visibleAccounts.isEmpty {
                        FormCard {
                            ForEach(Array(visibleAccounts.enumerated()), id: \.element.id) { index, account in
                                if index > 0 { FormDivider(inset: 56) }
                                let current = displayedComputed(account)
                                let entered = values[account.id] ?? current
                                let diff = entered - current
                                let isArch = archived.contains(account.id)
                                Button {
                                    Haptics.light()
                                    editingAccount = account
                                } label: {
                                    HStack(spacing: 12) {
                                        AccountIcon(account: account, size: 32)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(account.name)
                                                    .font(.system(size: 15.5, weight: .medium).monospacedDigit())
                                                    .foregroundStyle(DS.textPrimary)
                                                    .lineLimit(1)
                                                if isArch {
                                                    TagChip(text: tr("Archived"), color: DS.textSecondary)
                                                }
                                            }
                                            Text("\(isDebt(account) ? tr("Owed") : tr("Ledger says")) \(Fmt.money(current, account.currencyCode, maskable: false))")
                                                .font(.system(size: 12).monospacedDigit())
                                                .foregroundStyle(DS.textTertiary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 8)
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(Fmt.money(entered, account.currencyCode, maskable: false))
                                                .font(DS.money(15.5, weight: diff != 0 ? .semibold : .medium))
                                                .foregroundStyle(diff != 0 ? DS.accentText : DS.textPrimary)
                                            if diff != 0 {
                                                Text(Fmt.money(diff, account.currencyCode, showSign: true, maskable: false))
                                                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                                    .foregroundStyle(DS.accentText)
                                            }
                                        }
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(DS.textTertiary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .frame(minHeight: 58)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(RowPressButtonStyle())
                                .contextMenu {
                                    Button(isArch ? tr("Unarchive") : tr("Archive")) {
                                        Haptics.selection()
                                        if isArch { archived.remove(account.id) } else { archived.insert(account.id) }
                                    }
                                    if diff != 0 {
                                        Button(tr("Reset")) {
                                            Haptics.light()
                                            values[account.id] = current
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 540, height: 560)
        #endif
        .onAppear {
            for account in accounts {
                values[account.id] = displayedComputed(account)
                if account.isArchived { archived.insert(account.id) }
            }
        }
        .sheet(item: $editingAccount) { account in
            let current = displayedComputed(account)
            AmountPadSheet(
                title: account.name,
                subtitle: "\(isDebt(account) ? tr("Owed") : tr("Ledger says")) \(Fmt.money(current, account.currencyCode, maskable: false))",
                currency: account.currencyCode,
                initial: values[account.id] ?? current,
                allowsZero: true,
                allowsNegative: !isDebt(account)
            ) { entered in
                if let entered {
                    values[account.id] = entered
                }
            }
            #if os(iOS)
            .presentationDetents([.height(450)])
            .presentationDragIndicator(.visible)
            #endif
        }
    }

    private func save() {
        for account in visibleAccounts {
            let entered = values[account.id] ?? displayedComputed(account)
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
