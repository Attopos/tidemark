import SwiftUI
import SwiftData

@Observable
final class EntryInput {
    var expression = ""
    var note = ""
    var replacesOnType = false

    static let operators: Set<Character> = ["+", "−", "×", "÷"]

    var hasOperator: Bool { expression.contains { Self.operators.contains($0) } }
    var amount: Decimal? { Self.evaluate(expression) }
    var signedAmount: Decimal? { Self.evaluateSigned(expression) }
    var activeTrailingOperator: Character? {
        guard let last = expression.last, Self.operators.contains(last) else { return nil }
        return last
    }

    static func evaluateSigned(_ expression: String) -> Decimal? {
        guard !expression.isEmpty else { return nil }
        let posix = Locale(identifier: "en_US_POSIX")
        var terms: [Decimal] = []
        var term: Decimal?
        var pendingProduct: Character?
        var sign: Decimal = 1
        var number = ""
        var sawNumber = false
        func takeNumber() -> Bool {
            guard !number.isEmpty else { return true }
            guard let value = Decimal(string: number, locale: posix) else { return false }
            sawNumber = true
            number = ""
            switch pendingProduct {
            case "×": term = (term ?? 0) * value
            case "÷": guard value != 0 else { return false }; term = (term ?? 0) / value
            default: term = sign * value
            }
            pendingProduct = nil
            return true
        }
        for character in expression {
            switch character {
            case "+", "−":
                guard takeNumber() else { return nil }
                if let term { terms.append(term) }
                term = nil
                sign = character == "+" ? 1 : -1
            case "×", "÷":
                guard takeNumber() else { return nil }
                pendingProduct = character
            default:
                number.append(character)
            }
        }
        guard takeNumber(), sawNumber else { return nil }
        if let term { terms.append(term) }
        return terms.reduce(0, +).rounded(2)
    }

    static func evaluate(_ expression: String) -> Decimal? {
        guard let total = evaluateSigned(expression), total > 0 else { return nil }
        return total
    }

    func formattedDisplay(currency: String) -> String {
        if expression.isEmpty { return Fmt.money(0, currency, maskable: false) }
        if hasOperator {
            if let total = signedAmount { return Fmt.money(total, currency, maskable: false) }
            return "\(Fmt.symbol(for: currency))—"
        }
        let parts = expression.split(separator: ".", omittingEmptySubsequences: false)
        let wholeDigits = String(parts.first ?? "")
        let groupedWhole: String
        if let decimal = Decimal(string: wholeDigits, locale: Locale(identifier: "en_US_POSIX")) {
            let formatted = Fmt.money(decimal, currency, wholeDigits: true, maskable: false)
            groupedWhole = formatted
        } else {
            groupedWhole = "\(Fmt.symbol(for: currency))\(wholeDigits)"
        }
        if parts.count > 1 { return "\(groupedWhole).\(parts[1])" }
        return groupedWhole
    }

    static func press(_ key: String, on expression: inout String) {
        let currentNumber = expression.split(whereSeparator: { operators.contains($0) }).last.map(String.init) ?? ""
        let atStart = expression.last.map { operators.contains($0) } ?? true
        switch key {
        case "⌫":
            if !expression.isEmpty { expression.removeLast() }
        case "+×", "−÷", "+", "−", "×", "÷":
            let pair: (Character, Character) = key.hasPrefix("+") || key == "×" ? ("+", "×") : ("−", "÷")
            guard let last = expression.last, last != "." else { return }
            if key.count == 1 {
                let symbol = Character(key)
                if operators.contains(last) { expression.removeLast() }
                expression.append(symbol)
            } else if last == pair.0 { expression.removeLast(); expression.append(pair.1) }
            else if last == pair.1 { expression.removeLast(); expression.append(pair.0) }
            else if operators.contains(last) { expression.removeLast(); expression.append(pair.0) }
            else { expression.append(pair.0) }
        case ".":
            if atStart { expression += "0." }
            else if !currentNumber.contains(".") { expression.append(".") }
        default:
            if !atStart, let dot = currentNumber.firstIndex(of: ".") {
                if currentNumber.distance(from: dot, to: currentNumber.endIndex) > 2 { return }
            } else if !atStart && currentNumber.count >= 10 {
                return
            }
            if !atStart && currentNumber == "0" { expression.removeLast() }
            expression.append(key)
        }
    }

    func press(_ key: String) {
        if replacesOnType {
            replacesOnType = false
            if key == "." || key.allSatisfy(\.isWholeNumber) { expression = "" }
        }
        Self.press(key, on: &expression)
    }

    func set(amount: Decimal?) {
        expression = amount.map { NSDecimalNumber(decimal: $0.rounded(2)).stringValue } ?? ""
    }
}

struct EntryStats {
    var categories: [TransactionKind: [String]] = [:]
    var subcategories: [TransactionKind: [String: [String]]] = [:]
    var lastAccount: [TransactionKind: UUID] = [:]
    var lastTransferTarget: UUID?

    @MainActor static var latest: EntryStats?

    static func refresh(_ container: ModelContainer) async -> EntryStats {
        let stats = await Task.detached(priority: .userInitiated) { load(ModelContext(container)) }.value
        await MainActor.run { latest = stats }
        return stats
    }

    nonisolated static func load(_ context: ModelContext) -> EntryStats {
        var descriptor = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 3000
        descriptor.propertiesToFetch = [\.kindRaw, \.category, \.subcategory, \.date]
        let records = (try? context.fetch(descriptor)) ?? []
        var top: [TransactionKind: [String: Int]] = [:]
        var second: [TransactionKind: [String: [String: Int]]] = [:]
        var stats = EntryStats()
        for record in records {
            let kind = record.kind
            guard kind == .expense || kind == .income || kind == .transfer else { continue }
            if kind != .transfer && !record.category.isEmpty {
                top[kind, default: [:]][record.category, default: 0] += 1
                if !record.subcategory.isEmpty {
                    second[kind, default: [:]][record.category, default: [:]][record.subcategory, default: 0] += 1
                }
            }
            if stats.lastAccount[kind] == nil, let account = record.account, !account.isArchived {
                stats.lastAccount[kind] = account.id
                if kind == .transfer, let target = record.transferAccount, !target.isArchived, target.id != account.id {
                    stats.lastTransferTarget = target.id
                }
            }
        }
        func ranked(_ counts: [String: Int]) -> [String] {
            counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
        }
        for (kind, counts) in top { stats.categories[kind] = ranked(counts) }
        for (kind, parents) in second { stats.subcategories[kind] = parents.mapValues(ranked) }
        for entry in CategoryStyles.stored().custom {
            guard let kind = TransactionKind(rawValue: entry.kind) else { continue }
            if entry.parent.isEmpty {
                if !(stats.categories[kind] ?? []).contains(entry.name) { stats.categories[kind, default: []].append(entry.name) }
            } else {
                var subs = stats.subcategories[kind]?[entry.parent] ?? []
                if !subs.contains(entry.name) { subs.append(entry.name) }
                stats.subcategories[kind, default: [:]][entry.parent] = subs
                if !(stats.categories[kind] ?? []).contains(entry.parent) { stats.categories[kind, default: []].append(entry.parent) }
            }
        }
        return stats
    }
}

struct QuickEntryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.createdAt) private var allAccounts: [Account]
    @Query(sort: \RecordPreset.createdAt) private var allPresets: [RecordPreset]

    private static let kinds: [TransactionKind] = [.expense, .income, .transfer]

    @State private var input = EntryInput()
    @State private var stats = EntryStats()
    @State private var kind: TransactionKind = .expense
    @State private var category = ""
    @State private var subcategory = ""
    @State private var date: Date
    @State private var accountID: UUID?
    @State private var transferAccountID: UUID?
    @State private var arrivedAmount: Decimal? = nil
    @State private var editingArrived = false
    @State private var showsDate = false
    @State private var claim = false
    @State private var excluded = false
    @State private var savedCount = 0
    @State private var picking: AccountSlot?
    @State private var editingCategory: CategoryEditTarget?
    @State private var hasLoaded = false
    @State private var validationMessage: String?
    @State private var validationTask: Task<Void, Never>?
    @State private var shakeTrigger: CGFloat = 0
    @State private var swapRotation: Double = 0
    @State private var templateKindChange = false
    @FocusState private var noteFocused: Bool

    private enum AccountSlot: String, Identifiable {
        case account, to
        var id: String { rawValue }
    }

    init(defaultDate: Date? = nil) {
        var start = Date()
        if let defaultDate, !Calendar.current.isDateInToday(defaultDate) {
            let time = Calendar.current.dateComponents([.hour, .minute], from: Date())
            start = Calendar.current.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0,
                                          second: 0, of: defaultDate) ?? defaultDate
        }
        _date = State(initialValue: start)
    }

    private var accounts: [Account] { allAccounts.filter { $0.isLedgerAccount && !$0.isArchived } }
    private var account: Account? { accounts.first { $0.id == accountID } }
    private var transferAccount: Account? { accounts.first { $0.id == transferAccountID } }
    private var templates: [RecordPreset] { allPresets.filter { $0.schedule == nil } }
    private var names: [String] { stats.categories[kind] ?? [] }
    private func subs(_ parent: String) -> [String] { stats.subcategories[kind]?[parent] ?? [] }

    private static let margin: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if kind == .transfer {
                ScrollView {
                    transferPickers
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            } else {
                categoryGrid
            }
            VStack(spacing: 10) {
                if kind != .transfer { chips }
                EntryPad(input: input, kind: kind, currency: account?.currencyCode ?? "CNY",
                         date: date, savedCount: savedCount, hint: validationMessage,
                         shakeTrigger: shakeTrigger, noteFocus: $noteFocused,
                         onTapDate: {
                             noteFocused = false
                             showsDate = true
                         }, onSave: save)
                    .padding(.horizontal, Self.margin)
            }
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .background(DS.page.ignoresSafeArea())
        #if os(macOS)
        .frame(width: 460, height: 780)
        #endif
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: CategoryStyles.didChange)) { _ in reloadStats() }
        .onChange(of: kind) { _, _ in
            noteFocused = false
            if templateKindChange {
                templateKindChange = false
                if kind == .transfer { ensureTransferTarget() }
                return
            }
            category = ""
            subcategory = ""
            arrivedAmount = nil
            accountID = DefaultAccounts.pick(for: kind, among: accounts, lastUsed: stats.lastAccount[kind])
            if kind == .transfer { ensureTransferTarget() }
        }
        .sheet(isPresented: $showsDate) {
            DateQuickSheet(date: $date)
                #if os(iOS)
                .presentationDetents([.height(540), .large])
                .presentationDragIndicator(.visible)
                #endif
        }
        .sheet(isPresented: $editingArrived) {
            AmountPadSheet(
                title: tr("Arrived"),
                subtitle: transferAccount?.name,
                currency: transferAccount?.currencyCode ?? "CNY",
                initial: arrivedAmount,
                allowsZero: false,
                allowsEmpty: true
            ) { arrivedAmount = $0 }
            #if os(iOS)
            .presentationDetents([.height(440)])
            .presentationDragIndicator(.visible)
            #endif
        }
        .sheet(item: $picking) { slot in
            AccountPickerSheet(title: slot == .to ? tr("To") : (kind == .transfer ? tr("From") : tr("Account")),
                               selected: slot == .to ? transferAccountID : accountID) { chosen in
                if slot == .to {
                    if chosen.id == accountID { accountID = transferAccountID }
                    transferAccountID = chosen.id
                } else {
                    if kind == .transfer && chosen.id == transferAccountID { transferAccountID = accountID }
                    accountID = chosen.id
                }
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #endif
        }
        .sheet(item: $editingCategory) { target in
            CategoryEditor(target: target, parents: names, onSave: { savedParent, savedName in
                if target.isNew {
                    if savedParent.isEmpty {
                        category = savedName
                        subcategory = ""
                    } else {
                        category = savedParent
                        subcategory = savedName
                    }
                } else if target.parent.isEmpty {
                    if category == target.name { category = savedName }
                } else if category == target.parent && subcategory == target.name {
                    subcategory = savedName
                }
                reloadStats()
            }, onDelete: {
                if target.parent.isEmpty {
                    if category == target.name { category = ""; subcategory = "" }
                } else if category == target.parent && subcategory == target.name {
                    subcategory = ""
                }
                reloadStats()
            })
            #if os(iOS)
            .presentationDragIndicator(.visible)
            #endif
        }
        #if DEBUG && os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.entryKey)) { note in
            guard let key = note.object as? String, key != "noop" else { return }
            if key.hasPrefix("cat:"), let i = Int(key.dropFirst(4)), i < names.count { pick(names[i]) }
            else if key == "sub:0", let first = subs(category).first { subcategory = first }
            else if key == "save" || key == "done" { input.note = "perf-probe"; save(closing: key == "done") }
            else { input.press(key) }
        }
        #endif
    }

    private func load() {
        #if os(iOS)
        keyTapFeedback.prepare()
        savedFeedback.prepare()
        #endif
        if let latest = EntryStats.latest { use(latest) }
        let container = context.container
        Task { @MainActor in
            let fresh = await EntryStats.refresh(container)
            withAnimation(.easeOut(duration: 0.18)) { use(fresh) }
        }
    }

    private func use(_ fresh: EntryStats) {
        stats = fresh
        hasLoaded = true
        if accountID == nil { accountID = DefaultAccounts.pick(for: kind, among: accounts, lastUsed: fresh.lastAccount[kind]) }
        if kind == .transfer { ensureTransferTarget() }
    }

    private func ensureTransferTarget() {
        let activeIDs = Set(accounts.map(\.id))
        if let current = transferAccountID, activeIDs.contains(current), current != accountID { return }
        if let last = stats.lastTransferTarget, activeIDs.contains(last), last != accountID {
            transferAccountID = last
        } else {
            transferAccountID = accounts.first { $0.id != accountID }?.id
        }
    }

    private func reloadStats() {
        let fresh = EntryStats.load(context)
        EntryStats.latest = fresh
        stats = fresh
    }

    private func showHint(_ message: String) {
        Haptics.warning()
        validationTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            validationMessage = message
            shakeTrigger += 1
        }
        validationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1700))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { validationMessage = nil }
        }
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(DS.tile))
                    .contentShape(Circle())
            }
            .buttonStyle(PressOpacityButtonStyle())
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(tr("Close"))
            .frame(maxWidth: .infinity, alignment: .leading)
            kindSwitch
            Button {
                noteFocused = false
                Haptics.light()
                showsDate = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "calendar")
                        .font(.system(size: 12.5, weight: .medium))
                    Text(Fmt.compactDate(date))
                        .font(.system(size: 14.5, weight: .medium).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(DS.accentText)
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(Capsule().fill(Calendar.current.isDateInToday(date) ? Color.clear : DS.accentDark))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressOpacityButtonStyle())
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var kindSwitch: some View {
        HStack(spacing: 2) {
            ForEach(Self.kinds, id: \.self) { option in
                let selected = option == kind
                Button {
                    if kind != option {
                        Haptics.selection()
                        withAnimation(.snappy(duration: 0.2)) { kind = option }
                    }
                } label: {
                    Text(option.displayName)
                        .font(.system(size: 14, weight: selected ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(selected ? DS.textPrimary : DS.textSecondary)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(selected ? DS.selection : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(DS.tile))
        .fixedSize()
    }

    private func pick(_ name: String) {
        noteFocused = false
        Haptics.selection()
        if category == name { category = ""; subcategory = "" }
        else { category = name; subcategory = "" }
    }

    @ViewBuilder
    private func categoryCell(name: String, parent: String, selected: Bool, size: CGFloat, hasChildren: Bool,
                              action: @escaping () -> Void) -> some View {
        let cell = EntryCategoryCell(name: name, kind: kind, selected: selected, size: size,
                                     hasChildren: hasChildren, action: action)
        #if os(iOS)
        cell
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contextMenu { modifyMenu(name: name, parent: parent) }
        #else
        cell
            .contextMenu { modifyMenu(name: name, parent: parent) }
        #endif
    }

    private func presentCategoryEditor(_ target: CategoryEditTarget) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            editingCategory = target
        }
    }

    @ViewBuilder
    private func modifyMenu(name: String, parent: String) -> some View {
        Button {
            noteFocused = false
            presentCategoryEditor(CategoryEditTarget(kind: kind, name: name, parent: parent, isNew: false))
        } label: {
            Label(tr("Modify"), systemImage: "pencil")
        }
        if parent.isEmpty {
            Button {
                noteFocused = false
                presentCategoryEditor(CategoryEditTarget(kind: kind, name: "", parent: name, isNew: true))
            } label: {
                Label(tr("Add subcategory"), systemImage: "plus.circle")
            }
        }
    }

    private var categoryGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 5)
        let items: [String?] = names.map { Optional($0) } + [nil]
        let rows = stride(from: 0, to: items.count, by: 5).map { Array(items[$0..<Swift.min($0 + 5, items.count)]) }
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, item in
                                if let name = item {
                                    categoryCell(name: name, parent: "", selected: category == name, size: 42,
                                                 hasChildren: !subs(name).isEmpty) { pick(name) }
                                } else if hasLoaded {
                                    addCategoryCell
                                }
                            }
                        }
                        if !category.isEmpty, row.contains(where: { $0 == category }), !subs(category).isEmpty {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(subs(category), id: \.self) { name in
                                    categoryCell(name: name, parent: category, selected: subcategory == name, size: 38,
                                                 hasChildren: false) {
                                        noteFocused = false
                                        Haptics.selection()
                                        subcategory = subcategory == name ? "" : name
                                    }
                                }
                            }
                            .padding(.vertical, 14)
                            .padding(.horizontal, 4)
                            .surfaceCard(radius: DS.radiusCard)
                            .padding(.horizontal, 4)
                            .id("sub-\(category)")
                            .transition(.opacity)
                        }
                    }
                    if hasLoaded && names.isEmpty {
                        Text(tr("Categories you use appear here. Add one in Settings › Categories."))
                            .font(DS.caption)
                            .foregroundStyle(DS.textTertiary)
                            .frame(maxWidth: .infinity, minHeight: 80)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 16)
                .animation(.easeOut(duration: 0.16), value: category)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: category) { _, selected in
                guard !selected.isEmpty, !subs(selected).isEmpty else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(.easeOut(duration: 0.22)) {
                        proxy.scrollTo("sub-\(selected)", anchor: .bottom)
                    }
                }
            }
        }
    }

    private var addCategoryCell: some View {
        Button {
            noteFocused = false
            Haptics.light()
            editingCategory = CategoryEditTarget(kind: kind, name: "", parent: "", isNew: true)
        } label: {
            VStack(spacing: 7) {
                Circle()
                    .strokeBorder(DS.border, style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))
                    .frame(width: 42, height: 42)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(DS.textSecondary)
                    }
                Text(tr("New"))
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle())
    }

    private var transferPickers: some View {
        VStack(spacing: 10) {
            accountMenu(title: tr("From"), slot: .account, selection: accountID)
            Button {
                noteFocused = false
                Haptics.light()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    swapRotation += 180
                    let previousFrom = accountID
                    accountID = transferAccountID
                    transferAccountID = previousFrom
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(DS.accentText)
                    .rotationEffect(.degrees(swapRotation))
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(DS.accentDark))
                    .contentShape(Circle())
            }
            .buttonStyle(PressOpacityButtonStyle())
            .accessibilityLabel(tr("Swap accounts"))
            accountMenu(title: tr("To"), slot: .to, selection: transferAccountID)
            if let from = account, let to = transferAccount, from.currencyCode != to.currencyCode {
                Button {
                    noteFocused = false
                    Haptics.light()
                    editingArrived = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.left.arrow.right.circle")
                            .font(.system(size: 14))
                            .foregroundStyle(DS.accentText)
                        Text("\(tr("Arrived")) (\(to.currencyCode))")
                            .font(.system(size: 14.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(DS.textSecondary)
                        Spacer()
                        Text(arrivedAmount.map { Fmt.money($0, to.currencyCode, maskable: false) } ?? tr("Optional"))
                            .font(.system(size: 15, weight: arrivedAmount == nil ? .regular : .semibold).monospacedDigit())
                            .foregroundStyle(arrivedAmount == nil ? DS.textTertiary : DS.textPrimary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DS.textTertiary)
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 48)
                    .surfaceCard(radius: DS.radiusInner)
                }
                .buttonStyle(PressOpacityButtonStyle(scale: 0.98))
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.vertical, 16)
    }

    private func accountMenu(title: String, slot: AccountSlot, selection: UUID?) -> some View {
        let chosen = accounts.first { $0.id == selection }
        return Button {
            noteFocused = false
            Haptics.light()
            picking = slot
        } label: {
            HStack(spacing: 10) {
                Text(title).foregroundStyle(DS.textTertiary)
                Spacer()
                if let chosen {
                    AccountIcon(account: chosen, size: 28)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(chosen.name)
                            .foregroundStyle(DS.textPrimary)
                        Text(chosen.currencyCode)
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                    }
                } else {
                    Text("—").foregroundStyle(DS.textTertiary)
                }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11).monospacedDigit()).foregroundStyle(DS.textTertiary)
            }
            .font(.system(size: 15.5, weight: .medium).monospacedDigit())
            .padding(.horizontal, 16)
            .frame(height: 54)
            .surfaceCard(radius: DS.radiusInner)
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.98))
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    noteFocused = false
                    Haptics.light()
                    picking = .account
                } label: {
                    EntryChip(text: account?.name ?? tr("Account")) {
                        if let account {
                            AccountIcon(account: account, size: 24)
                        } else {
                            Image(systemName: "creditcard.fill")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DS.ink)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(DS.accent))
                        }
                    }
                }
                .buttonStyle(PressOpacityButtonStyle())
                if kind == .expense {
                    Button {
                        noteFocused = false
                        Haptics.selection()
                        claim.toggle()
                    } label: {
                        EntryChip(text: tr("Reimburse"), active: claim) {
                            Image(systemName: claim ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 17).monospacedDigit())
                                .foregroundStyle(claim ? DS.accentText : DS.textSecondary)
                        }
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                }
                Button {
                    noteFocused = false
                    Haptics.selection()
                    excluded.toggle()
                } label: {
                    EntryChip(text: tr("Not counted"), active: excluded) {
                        Image(systemName: excluded ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 17).monospacedDigit())
                            .foregroundStyle(excluded ? DS.accentText : DS.textSecondary)
                    }
                }
                .buttonStyle(PressOpacityButtonStyle())

                if !templates.isEmpty {
                    Menu {
                        ForEach(templates) { tpl in
                            Button {
                                applyTemplate(tpl)
                            } label: {
                                Text("\(tpl.name) · \(Fmt.money(tpl.amount, tpl.currencyCode))")
                            }
                        }
                    } label: {
                        EntryChip(text: tr("Template")) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(DS.textSecondary)
                        }
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                }
            }
            .padding(.horizontal, Self.margin)
        }
    }

    private func applyTemplate(_ tpl: RecordPreset) {
        noteFocused = false
        Haptics.selection()
        let nextKind: TransactionKind = (tpl.kind == .transfer || tpl.kind == .liabilityPayment) ? .transfer : tpl.kind
        if nextKind != kind {
            templateKindChange = true
            arrivedAmount = nil
            kind = nextKind
        }
        category = tpl.category
        subcategory = tpl.subcategory
        if let aid = tpl.accountID, accounts.contains(where: { $0.id == aid }) {
            accountID = aid
        }
        if let tid = tpl.transferAccountID, accounts.contains(where: { $0.id == tid }) {
            transferAccountID = tid
        }
        if tpl.amount > 0 {
            input.set(amount: tpl.amount)
            input.replacesOnType = true
        }
        if !tpl.note.isEmpty {
            input.note = tpl.note
        }
    }

    private func save(closing: Bool) {
        noteFocused = false
        if input.hasOperator {
            guard let evaluated = input.amount else {
                showHint(tr("Enter a positive amount"))
                return
            }
            input.set(amount: evaluated)
            return
        }
        guard let amount = input.amount else {
            showHint(tr("Enter an amount"))
            return
        }
        if kind == .transfer {
            guard accountID != nil, transferAccountID != nil else {
                showHint(tr("Select accounts"))
                return
            }
            guard accountID != transferAccountID else {
                showHint(tr("Choose two different accounts"))
                return
            }
        } else if category.isEmpty {
            showHint(tr("Select a category"))
            return
        }
        let targetAccount = accounts.first { $0.id == transferAccountID }
        let crossCurrencyArrived: Decimal? = {
            guard kind == .transfer, let from = account, let to = targetAccount,
                  from.currencyCode != to.currencyCode else { return nil }
            return arrivedAmount
        }()
        let values = (date: date, kind: kind, account: account, category: category, subcategory: subcategory,
                      note: input.note.trimmingCharacters(in: .whitespaces), claim: claim, excluded: excluded,
                      target: targetAccount, arrived: crossCurrencyArrived)
        let context = context
        let container = context.container
        let commit = {
            let record = Transaction(date: values.date, kind: values.kind, amount: amount,
                                     currencyCode: values.account?.currencyCode ?? "CNY",
                                     category: values.kind == .transfer ? "Transfer" : values.category,
                                     subcategory: values.kind == .transfer ? "" : values.subcategory,
                                     note: values.note)
            if values.kind == .expense && values.claim { record.claimStatus = .pending }
            if values.kind != .transfer && values.excluded { record.excludeFromStats = true }
            record.transferAmount = values.arrived
            context.insert(record)
            record.account = values.account
            record.transferAccount = values.kind == .transfer ? values.target : nil
            PerfLog.time("entry.save") { try? context.save() }
            Task { _ = await EntryStats.refresh(container) }
        }
        if closing {
            #if os(iOS)
            savedFeedback.notificationOccurred(.success)
            #endif
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: commit)
        } else {
            #if os(iOS)
            savedFeedback.notificationOccurred(.success)
            #endif
            savedCount += 1
            withAnimation(.snappy(duration: 0.22)) { input.expression = "" }
            input.note = ""
            arrivedAmount = nil
            claim = false
            excluded = false
            commit()
        }
    }
}

enum EntryGlyph {
    private static let table: [(words: [String], symbol: String)] = [
        (["cigar", "smok", "香烟", "抽烟"], "smoke"),
        (["juice", "果汁"], "takeoutbag.and.cup.and.straw"),
        (["milk", "牛奶"], "mug"),
        (["bottled water", "drinking water", "mineral water", "矿泉水", "饮用水"], "waterbottle"),
        (["cocktail", "wine", "beer", "鸡尾酒", "啤酒", "红酒"], "wineglass"),
        (["necess", "日用品"], "cart"),
        (["lover", "love", "恋人", "约会"], "heart"),
        (["massage", "按摩"], "figure.mind.and.body"),
        (["ticket", "门票"], "ticket"),
        (["edu", "tuition", "教育", "学费"], "graduationcap"),
        (["family", "家人", "家庭"], "figure.2.and.child.holdinghands"),
        (["haircut", "barber", "理发"], "scissors"),
        (["openai", "chatgpt", "claude", "gpt"], "brain"),
        (["express", "delivery", "courier", "快递"], "shippingbox"),
        (["badminton", "羽毛球"], "figure.badminton"),
        (["visa", "passport", "签证"], "person.text.rectangle"),
        (["vpn", "梯子"], "network"),
        (["google one", "icloud", "cloud", "云盘"], "cloud"),
        (["ipad", "tablet", "平板"], "ipad"),
        (["laundry", "洗衣"], "washer"),
        (["laptop", "macbook", "电脑"], "laptopcomputer"),
        (["drift", "漂移", "卡丁"], "steeringwheel"),
        (["usdt", "usdc", "crypto"], "dollarsign"),
        (["diving", "潜水"], "figure.open.water.swim"),
        (["squash", "壁球"], "figure.squash"),
        (["climb", "攀岩"], "figure.climbing"),
        (["roller", "amusement", "游乐"], "party.popper"),
        (["volley", "排球"], "volleyball"),
        (["ktv", "karaoke", "唱歌"], "music.mic"),
        (["tennis", "网球"], "figure.tennis"),
        (["surf", "冲浪", "帆板"], "figure.surfing"),
        (["paddl", "kayak", "桨板"], "figure.sailing"),
        (["cycling", "骑行"], "figure.outdoor.cycle"),
        (["opera", "theater", "theatre", "戏剧", "歌剧", "话剧"], "theatermasks"),
        (["swim", "游泳"], "figure.pool.swim"),
        (["subway", "metro", "地铁"], "tram"),
        (["train", "火车", "高铁"], "train.side.front.car"),
        (["taxi", "打车", "出租"], "car"),
        (["bike", "bicycle", "单车", "自行车"], "bicycle"),
        (["aircraft", "plane", "flight", "飞机", "机票"], "airplane"),
        (["bus", "公交"], "bus"),
        (["car rent", "租车"], "car.side"),
        (["motor", "摩托", "电动车"], "scooter"),
        (["parking", "停车"], "parkingsign.circle"),
        (["relation", "social", "人情", "社交"], "person.2"),
        (["ferry", "轮渡", "船"], "ferry"),
        (["transp", "交通"], "tram"),
        (["meal", "正餐", "饭"], "fork.knife"),
        (["fruit", "水果"], "carrot"),
        (["bread", "面包"], "takeoutbag.and.cup.and.straw"),
        (["cook", "做饭", "买菜"], "frying.pan"),
        (["protein", "肉", "蛋"], "fish"),
        (["sweet", "dessert", "甜"], "birthday.cake"),
        (["vege", "蔬菜"], "leaf"),
        (["snack", "零食"], "popcorn"),
        (["food", "餐", "吃"], "fork.knife"),
        (["drink", "coffee", "tea", "饮", "咖啡", "奶茶"], "cup.and.saucer"),
        (["accom", "rent", "hotel", "住", "房", "酒店"], "building.2"),
        (["daily", "日用"], "basket"),
        (["digital", "数码", "phone", "手机"], "iphone"),
        (["sport", "gym", "fitness", "运动", "健身"], "figure.run"),
        (["travel", "旅"], "globe.asia.australia"),
        (["entertain", "game", "娱乐", "游戏"], "gamecontroller"),
        (["movie", "电影"], "film"),
        (["study", "learn", "course", "学", "书"], "book"),
        (["work", "office", "工作", "办公"], "briefcase"),
        (["outfit", "cloth", "衣", "服"], "tshirt"),
        (["pet", "cat", "dog", "宠"], "pawprint"),
        (["health", "medic", "hospital", "医", "药"], "waveform.path.ecg"),
        (["beauty", "美"], "sparkles"),
        (["invest", "投资"], "chart.line.uptrend.xyaxis"),
        (["insur", "保险"], "shield"),
        (["utilit", "electric", "水电"], "bolt"),
        (["subscri", "订阅", "会员"], "repeat"),
        (["salary", "工资", "薪"], "banknote"),
        (["part time", "兼职", "freelance"], "clock"),
        (["bonus", "奖金"], "star"),
        (["interest", "利息", "dividend", "分红"], "percent"),
        (["refund", "退款"], "arrow.uturn.backward"),
        (["resale", "二手"], "arrow.triangle.2.circlepath"),
        (["gift", "favor", "红包", "礼"], "gift"),
    ]

    static func symbol(for name: String) -> String? {
        let label = CategoryName.label(name).lowercased()
        return table.first { $0.words.contains(where: label.contains) }?.symbol
    }
}

private struct EntryCategoryCell: View {
    let name: String
    let kind: TransactionKind
    let selected: Bool
    let size: CGFloat
    let hasChildren: Bool
    let action: () -> Void

    var body: some View {
        let parts = CategoryName.split(name)
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle().fill(selected ? DS.accent : DS.tile)
                    if let symbol = CategoryName.displaySymbol(for: name) {
                        Image(systemName: symbol)
                            .font(.system(size: size * 0.43, weight: .medium).monospacedDigit())
                            .foregroundStyle(selected ? DS.ink : DS.textPrimary)
                    } else {
                        Text(String(parts.label.prefix(1)).uppercased())
                            .font(.system(size: size * 0.42, weight: .semibold).monospacedDigit())
                            .foregroundStyle(selected ? DS.ink : DS.textPrimary)
                    }
                }
                .frame(width: size, height: size)
                .overlay(alignment: .bottomTrailing) {
                    if hasChildren {
                        Circle()
                            .fill(selected ? DS.accentText : DS.textSecondary)
                            .frame(width: 6, height: 6)
                            .padding(2)
                            .background(Circle().fill(DS.page))
                            .offset(x: 1, y: 1)
                    }
                }
                Text(parts.label)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(selected ? DS.accentText : DS.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .truncationMode(.tail)
                    .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.94))
    }
}

private struct EntryDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var date: Date

    private func setDayOffset(_ days: Int) {
        Haptics.selection()
        let cal = Calendar.current
        guard let targetDay = cal.date(byAdding: .day, value: days, to: Date()) else { return }
        let hm = cal.dateComponents([.hour, .minute], from: date)
        date = cal.date(bySettingHour: hm.hour ?? 12, minute: hm.minute ?? 0, second: 0, of: targetDay) ?? targetDay
    }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Text(tr("Date"))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(DS.textPrimary)
                HStack {
                    Spacer()
                    Button(tr("Done")) { dismiss() }
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(DS.accentText)
                        .buttonStyle(PressOpacityButtonStyle())
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)

            HStack(spacing: 8) {
                quickDay(tr("Today"), offset: 0)
                quickDay(tr("Yesterday"), offset: -1)
                quickDay(tr("2 days ago"), offset: -2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)

            DatePicker("", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(DS.accentText)
                .padding(.horizontal, 16)

            DatePicker(tr("Time"), selection: $date, displayedComponents: .hourAndMinute)
                .foregroundStyle(DS.textPrimary)
                .tint(DS.accentText)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 380, height: 480)
        #endif
    }

    private func quickDay(_ title: String, offset: Int) -> some View {
        let target = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        let active = Calendar.current.isDate(date, inSameDayAs: target)
        return Button { setDayOffset(offset) } label: {
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(active ? DS.accentText : DS.textSecondary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(active ? DS.accentDark : DS.bgElevated))
        }
        .buttonStyle(PressOpacityButtonStyle())
    }
}

private struct EntryChip<Icon: View>: View {
    let text: String
    var active = false
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: 6) {
            icon()
            Text(text).font(.system(size: 14, weight: .medium).monospacedDigit()).lineLimit(1)
        }
        .foregroundStyle(active ? DS.accentText : DS.textPrimary)
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .frame(height: 34)
        .background(Capsule().fill(active ? DS.accentDark : DS.panel))
        .overlay(Capsule().strokeBorder(active ? DS.accent.opacity(0.35) : DS.border.opacity(0.6), lineWidth: 0.5))
    }
}

struct EntryPad: View {
    @Bindable var input: EntryInput
    let kind: TransactionKind
    let currency: String
    let date: Date
    let savedCount: Int
    var editing = false
    var hint: String? = nil
    var shakeTrigger: CGFloat = 0
    var externalNoteFocus: FocusState<Bool>.Binding? = nil
    var onTapDate: (() -> Void)? = nil
    let onSave: (_ closing: Bool) -> Void
    @FocusState private var padFocused: Bool
    @FocusState private var localNoteFocused: Bool
    @State private var toast = false
    @State private var toastTask: Task<Void, Never>?
    @State private var bump = false

    init(input: EntryInput, kind: TransactionKind, currency: String, date: Date, savedCount: Int,
         editing: Bool = false, hint: String? = nil, shakeTrigger: CGFloat = 0,
         noteFocus: FocusState<Bool>.Binding? = nil, onTapDate: (() -> Void)? = nil,
         onSave: @escaping (_ closing: Bool) -> Void) {
        self.input = input
        self.kind = kind
        self.currency = currency
        self.date = date
        self.savedCount = savedCount
        self.editing = editing
        self.hint = hint
        self.shakeTrigger = shakeTrigger
        self.externalNoteFocus = noteFocus
        self.onTapDate = onTapDate
        self.onSave = onSave
    }

    private var noteFocusBinding: FocusState<Bool>.Binding { externalNoteFocus ?? $localNoteFocused }
    private var isNoteFocused: Bool { noteFocusBinding.wrappedValue }

    private var rows: [[String]] {
        [["1", "2", "3", "+×"], ["4", "5", "6", "−÷"],
         ["7", "8", "9", editing ? "clear" : "again"], [".", "0", "⌫", "done"]]
    }

    var body: some View {
        VStack(spacing: 8) {
            card
                .modifier(ShakeEffect(animatableData: shakeTrigger))
                .scaleEffect(bump ? 0.97 : 1)
                .overlay(alignment: .top) {
                    if let hint {
                        Label(hint, systemImage: "exclamationmark.circle.fill")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(DS.textPrimary)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(Capsule().fill(DS.bgPrimary))
                            .overlay(Capsule().strokeBorder(DS.warning.opacity(0.7), lineWidth: 1))
                            .offset(y: -14)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if toast {
                        Label(trf("%d recorded", savedCount), systemImage: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(DS.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(Capsule().fill(DS.accent))
                            .offset(y: -14)
                            .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.8)))
                    }
                }
                .padding(.bottom, 4)
                .onChange(of: savedCount) { _, _ in
                    toastTask?.cancel()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.55)) { bump = true; toast = true }
                    toastTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(140))
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { bump = false }
                        try? await Task.sleep(for: .milliseconds(1000))
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeOut(duration: 0.25)) { toast = false }
                    }
                }
            #if os(iOS)
            if !isNoteFocused {
                keypadGrid
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            #else
            keypadGrid
            #endif
        }
        .animation(.snappy(duration: 0.22), value: isNoteFocused)
        #if os(macOS)
        .focusable()
        .focusEffectDisabled()
        .focused($padFocused)
        .onAppear { padFocused = true }
        .onKeyPress(phases: .down) { press in
            guard !isNoteFocused else { return .ignored }
            if press.key == .return { onSave(true); return .handled }
            if press.key == .delete || press.key == .deleteForward { input.press("⌫"); return .handled }
            let map: [String: String] = ["+": "+", "-": "−", "*": "×", "x": "×", "/": "÷", ",": "."]
            let typed = press.characters
            if typed == "=" {
                if input.hasOperator, let value = input.amount { input.set(amount: value) }
                return .handled
            }
            if editing && (typed == "c" || typed == "C") {
                input.replacesOnType = false
                input.expression = ""
                return .handled
            }
            if let symbol = map[typed] { input.press(symbol); return .handled }
            if typed.count == 1, typed == "." || typed.first!.isWholeNumber { input.press(typed); return .handled }
            return .ignored
        }
        #endif
    }

    private var keypadGrid: some View {
        VStack(spacing: 6) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { key($0) }
                }
            }
        }
    }

    private var amountColor: Color {
        kind == .income ? FlowPalette.income : kind == .expense ? FlowPalette.expense : DS.textPrimary
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(input.formattedDisplay(currency: currency))
                    .font(DS.money(34, weight: .semibold))
                    .tracking(-0.6)
                    .foregroundStyle(amountColor)
                    .padding(.horizontal, input.replacesOnType ? 8 : 0)
                    .padding(.vertical, input.replacesOnType ? 2 : 0)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(input.replacesOnType ? DS.accentDark.opacity(0.6) : .clear)
                    )
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: input.expression)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                if input.hasOperator {
                    Text(input.expression)
                        .font(.system(size: 14).monospacedDigit())
                        .foregroundStyle(DS.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            .frame(height: 58)
            .contentShape(Rectangle())
            .onTapGesture {
                noteFocusBinding.wrappedValue = false
                #if os(macOS)
                padFocused = true
                #endif
            }
            Hairline()
            HStack(spacing: 10) {
                if let onTapDate {
                    Button(action: onTapDate) {
                        HStack(spacing: 5) {
                            Image(systemName: "clock").font(.system(size: 12.5, weight: .medium).monospacedDigit())
                            Text(date.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 14, weight: .medium).monospacedDigit())
                        }
                        .foregroundStyle(DS.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Capsule().fill(DS.tile))
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                }
                TextField(tr("Add a note"), text: $input.note)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15.5).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                    .focused(noteFocusBinding)
                    .submitLabel(.done)
                    .onSubmit {
                        noteFocusBinding.wrappedValue = false
                        #if os(macOS)
                        padFocused = true
                        #endif
                    }
                #if os(iOS)
                if isNoteFocused {
                    Button {
                        Haptics.light()
                        noteFocusBinding.wrappedValue = false
                    } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(DS.accentText)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(DS.tile))
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                    .accessibilityLabel(tr("Hide keyboard"))
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
                #endif
            }
            .frame(height: 46)
        }
        .padding(.horizontal, 16)
        .surfaceCard(radius: 18)
    }

    private func key(_ key: String) -> some View {
        let isDone = key == "done"
        let isAgain = key == "again"
        let isOperator = ["+×", "−÷", "again", "clear", "⌫"].contains(key)
        let opActive = (key == "+×" && (input.activeTrailingOperator == "+" || input.activeTrailingOperator == "×"))
            || (key == "−÷" && (input.activeTrailingOperator == "−" || input.activeTrailingOperator == "÷"))
        let fill: Color = isDone ? DS.accent : (opActive ? DS.accentDark : (isOperator ? DS.tile : DS.panel))
        let labelColor: Color = isDone ? DS.ink : (opActive ? DS.accentText : (isOperator ? DS.textSecondary : DS.textPrimary))
        return PadKey(fill: fill, bordered: !isDone && !isOperator, height: keyHeight, firesOnTouchDown: !isDone && !isAgain,
                      accessibilityLabel: accessibilityLabel(for: key),
                      onLongPress: key == "⌫" ? {
                          Haptics.medium()
                          input.replacesOnType = false
                          input.expression = ""
                      } : nil) {
            noteFocusBinding.wrappedValue = false
            #if os(macOS)
            padFocused = true
            #endif
            if isDone { onSave(true) }
            else if isAgain { onSave(false) }
            else if key == "clear" { input.replacesOnType = false; input.expression = "" }
            else { input.press(key) }
        } label: {
            Group {
                switch key {
                case "⌫": Image(systemName: "delete.left").font(.system(size: 20, weight: .medium))
                case "+×": Text("+ ×")
                case "−÷": Text("− ÷")
                case "again": Text(tr("Again"))
                case "clear": Text("C")
                case "done": Text(input.hasOperator ? "=" : tr("Done"))
                default: Text(key)
                }
            }
            .font(.system(size: isDone || isAgain ? 16.5 : (isOperator ? 20 : 23),
                          weight: isDone ? .semibold : .medium).monospacedDigit())
            .foregroundStyle(labelColor)
        }
    }

    private func accessibilityLabel(for key: String) -> String {
        switch key {
        case "⌫": return tr("Delete")
        case "+×": return "+ ×"
        case "−÷": return "− ÷"
        case "again": return tr("Again")
        case "clear": return tr("Clear")
        case "done": return input.hasOperator ? "=" : tr("Done")
        default: return key
        }
    }

    private var keyHeight: CGFloat {
        #if os(iOS)
        49
        #else
        44
        #endif
    }
}

private struct PadKey<Label: View>: View {
    let fill: Color
    var bordered = false
    let height: CGFloat
    let firesOnTouchDown: Bool
    let accessibilityLabel: String
    var onLongPress: (() -> Void)? = nil
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var pressed = false
    @State private var cancelled = false
    @State private var holdTask: Task<Void, Never>?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        label()
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(fill.opacity(pressed ? 0.7 : 1))
            .clipShape(shape)
            .overlay(shape.strokeBorder(bordered ? DS.border.opacity(0.55) : .clear, lineWidth: 0.5))
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.7), value: pressed)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { fire() }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !pressed && !cancelled {
                            pressed = true
                            if firesOnTouchDown { fire() }
                            if let onLongPress {
                                holdTask?.cancel()
                                holdTask = Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(450))
                                    guard !Task.isCancelled else { return }
                                    onLongPress()
                                }
                            }
                        }
                        let inside = abs(value.translation.width) < 40 && abs(value.translation.height) < 40
                        if !inside && pressed {
                            holdTask?.cancel()
                            if !firesOnTouchDown { pressed = false; cancelled = true }
                        }
                    }
                    .onEnded { _ in
                        holdTask?.cancel()
                        if pressed && !firesOnTouchDown { fire() }
                        pressed = false
                        cancelled = false
                    }
            )
    }

    private func fire() {
        #if os(iOS)
        keyTapFeedback.impactOccurred(intensity: 0.6)
        #endif
        action()
    }
}

#if os(iOS)
@MainActor private let keyTapFeedback = UIImpactFeedbackGenerator(style: .soft)
@MainActor private let savedFeedback = UINotificationFeedbackGenerator()
#endif
