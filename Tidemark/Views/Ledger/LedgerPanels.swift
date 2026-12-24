import SwiftUI
import SwiftData
import Charts

struct LedgerSnapshot {
    let code: String
    let converter: CurrencyConverter
    let transactions: [Transaction]
    let entries: [CashEntry]
    let accounts: [Account]
    let ledgerAccounts: [LedgerAccount]
    let movements: [AccountMovement]
    let balances: [UUID: Decimal]

    init(transactions: [Transaction], accounts: [Account], rates: [CurrencyRate], code: String) {
        let converter = CurrencyConverter(rates: rates, base: code)
        let ledger = accounts.filter(\.isLedgerAccount)
        let ledgerIDs = Set(ledger.map(\.id))
        let ledgerAccounts = ledger.map(\.ledgerAccount)
        let movements = transactions.flatMap { $0.movements(using: converter) }
            .filter { ledgerIDs.contains($0.account) }
        self.code = code
        self.converter = converter
        self.transactions = transactions
        self.entries = transactions.map { $0.cashEntry(using: converter) }
        self.accounts = ledger
        self.ledgerAccounts = ledgerAccounts
        self.movements = movements
        self.balances = AccountLedger.balances(accounts: ledgerAccounts, movements: movements)
    }

    var netAssets: (assets: Decimal, debts: Decimal) {
        AccountLedger.netAssets(accounts: ledgerAccounts, balances: balances, converter: converter)
    }
}

enum FlowPalette {
    static let expense = Color(hex: 0xD93B86)
    static let income = Color(light: 0x0A875C, dark: 0x3DD9A0)
    private static let expenseRamp = [expense, Color(light: 0xEE8AB2, dark: 0xF08DB5), Color(light: 0xA81F5A, dark: 0xC4276A), Color(light: 0x6A1E45, dark: 0x7A2350)]
    private static let incomeRamp = [income, Color(light: 0x6FCFA8, dark: 0x9BEBC9), Color(light: 0x0B6E4D, dark: 0x1F8A63)]

    static func color(kind: TransactionKind, rank: Int) -> Color {
        let ramp = kind == .income ? incomeRamp : expenseRamp
        if rank < ramp.count { return ramp[rank] }
        return ramp[ramp.count - 1].opacity(max(0.25, 0.75 - Double(rank - ramp.count) * 0.12))
    }

    static func amountColor(_ kind: TransactionKind) -> Color {
        switch kind {
        case .income: return income
        case .expense: return DS.textPrimary
        default: return DS.textSecondary
        }
    }
}

enum FlowMode: String, CaseIterable {
    case expense, income, balance

    var label: String {
        switch self {
        case .expense: return tr("Expense")
        case .income: return tr("Income")
        case .balance: return tr("Balance")
        }
    }
}

struct PeriodBar: View {
    @Binding var period: CashPeriod

    private var title: String { period.title }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(withToday: true)
            bar(withToday: false)
        }
    }

    private func bar(withToday: Bool) -> some View {
        HStack(spacing: 10) {
            CapsuleSwitch(options: [CashPeriod.Unit.month, .year], selection: Binding(
                get: { period.unit },
                set: { period = CashPeriod(unit: $0, containing: period.start) })) {
                $0.title
            }
            arrow("chevron.left") { period = period.shifted(by: -1) }
            Text(title)
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 88)
            arrow("chevron.right") { period = period.shifted(by: 1) }
            if withToday {
                Button(tr("Today")) { period = CashPeriod(unit: period.unit, containing: Date()) }
                    .buttonStyle(GhostButtonStyle())
            }
        }
    }

    private func arrow(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .frame(width: 32, height: 32)
                .background(DS.tile)
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

extension CashPeriod.Unit {
    var title: String {
        switch self {
        case .week: return tr("Week")
        case .month: return tr("Month")
        case .year: return tr("Year")
        case .all: return tr("All")
        case .range: return tr("Range")
        }
    }
}

extension CashPeriod {
    var title: String {
        let calendar = Calendar.current
        func format(_ date: Date, _ template: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = L10n.current.locale
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        let last = calendar.date(byAdding: .second, value: -1, to: end()) ?? start
        let sameYear = calendar.isDate(start, equalTo: last, toGranularity: .year)
        switch unit {
        case .month: return format(start, "yMMM")
        case .year: return format(start, "y")
        case .all: return "\(format(start, "yMMM")) – \(format(last, "yMMM"))"
        case .week, .range:
            let template = sameYear && calendar.isDate(start, equalTo: Date(), toGranularity: .year) ? "MMMd" : "yMMMd"
            if calendar.isDate(start, inSameDayAs: last) { return format(start, template) }
            return "\(format(start, template)) – \(format(last, template))"
        }
    }

    var historyStep: CashPeriod {
        switch unit {
        case .week, .month, .year: return self
        case .all, .range:
            let last = Calendar.current.date(byAdding: .second, value: -1, to: end()) ?? start
            return CashPeriod(unit: .month, containing: min(last, Date()))
        }
    }
}

struct StatTile: View {
    @Environment(\.amountsHidden) private var amountsHidden
    let title: String
    let value: Decimal
    let code: String
    var color: Color = DS.textPrimary
    var signed = false
    var isCount = false

    var body: some View {
        let _ = amountsHidden
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .regular).monospacedDigit())
                .foregroundStyle(DS.textSecondary)
                .lineLimit(1)
            Text(isCount ? "\(NSDecimalNumber(decimal: value).intValue)" : Fmt.money(value, code, showSign: signed))
                .font(DS.money(17.5, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.tile)
        .clipShape(RoundedRectangle(cornerRadius: DS.radiusInner, style: .continuous))
    }
}

struct HeroFigure: View {
    @Environment(\.amountsHidden) private var amountsHidden
    let title: String
    let value: Decimal?
    let code: String
    let details: [(String, String)]

    var body: some View {
        let _ = amountsHidden
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(DS.textSecondary)
                    Text(value.map { Fmt.money($0, code) } ?? Fmt.privacyMask)
                        .font(DS.money(32, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                Hairline()
                HStack(spacing: 16) {
                    ForEach(details, id: \.0) { label, figure in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(label)
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(DS.textTertiary)
                            Text(figure)
                                .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.textPrimary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }
                }
            }
        }
    }
}

struct FlowBarsPanel: View {
    @Environment(\.amountsHidden) private var amountsHidden
    let buckets: [CashBucket]
    let summary: CashSummary
    let period: CashPeriod
    let code: String
    var selectedDay: Date?

    @State private var mode: FlowMode = .expense
    @State private var hovered: Date?
    @AppStorage("statisticsAsLine") private var asLine = false

    private func value(_ bucket: CashBucket) -> Decimal {
        switch mode {
        case .expense: return bucket.expense
        case .income: return bucket.income
        case .balance: return bucket.balance
        }
    }

    private var average: Decimal {
        switch mode {
        case .expense: return summary.averageExpense
        case .income: return summary.averageIncome
        case .balance: return summary.averageBalance
        }
    }

    private func color(_ amount: Decimal) -> Color {
        switch mode {
        case .expense: return FlowPalette.expense
        case .income: return FlowPalette.income
        case .balance: return amount >= 0 ? FlowPalette.income : FlowPalette.expense
        }
    }

    private var unit: Calendar.Component { period.bucketComponent }

    private var focus: CashBucket? {
        let target = hovered ?? selectedDay
        return buckets.first { bucket in
            guard let target else { return false }
            return Calendar.current.isDate(bucket.start, equalTo: target, toGranularity: unit)
        }
    }

    private var focusLabel: String {
        guard let focus else {
            return "\(tr("Average")) \(Fmt.money(average, code))"
        }
        let formatter = DateFormatter()
        formatter.locale = L10n.current.locale
        formatter.setLocalizedDateFormatFromTemplate(period.bucketComponent == .day ? "MMMd" : "yMMM")
        return "\(formatter.string(from: focus.start))  \(Fmt.money(value(focus), code))"
    }

    var body: some View {
        let _ = amountsHidden
        Panel(title: tr("Statistics"), accessory: {
                Button { asLine.toggle() } label: {
                Image(systemName: asLine ? "chart.bar" : "chart.xyaxis.line")
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(DS.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(DS.tile)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(PressOpacityButtonStyle())
            .help(asLine ? tr("Show as bars") : tr("Show as a line"))
        }) {
            let lineColor = color(mode == .balance ? summary.balance : 1)
            VStack(spacing: 10) {
                Text(focusLabel)
                    .font(.system(size: 12.5, weight: .regular).monospacedDigit())
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(DS.tile)
                    .clipShape(Capsule())
                Chart {
                    ForEach(buckets) { bucket in
                        if asLine {
                            if bucket.start <= Date() {
                                AreaMark(x: .value("Date", bucket.start, unit: unit),
                                         y: .value("Amount", value(bucket).doubleValue))
                                    .foregroundStyle(lineColor.opacity(0.15))
                                    .interpolationMethod(.monotone)
                                LineMark(x: .value("Date", bucket.start, unit: unit),
                                         y: .value("Amount", value(bucket).doubleValue),
                                         series: .value("Part", "past"))
                                    .foregroundStyle(lineColor)
                                    .lineStyle(StrokeStyle(lineWidth: 2))
                                    .interpolationMethod(.monotone)
                            }
                            if focus?.start == bucket.start {
                                PointMark(x: .value("Date", bucket.start, unit: unit),
                                          y: .value("Amount", value(bucket).doubleValue))
                                    .foregroundStyle(lineColor)
                            }
                        } else {
                            BarMark(x: .value("Date", bucket.start, unit: unit),
                                    y: .value("Amount", value(bucket).doubleValue))
                                .foregroundStyle(color(value(bucket)))
                                .cornerRadius(3)
                                .opacity(focus == nil || focus?.start == bucket.start ? 1 : 0.55)
                        }
                    }
                    if let focus, hovered != nil {
                        RuleMark(x: .value("Focus", focus.start, unit: unit))
                            .foregroundStyle(DS.border)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    if average != 0 {
                        RuleMark(y: .value("Average", average.doubleValue))
                            .foregroundStyle(DS.textTertiary)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartXSelection(value: $hovered)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(DS.border.opacity(0.6))
                        AxisValueLabel {
                            if let amount = value.as(Double.self) {
                                Text(Fmt.moneyCompact(Decimal(amount), code))
                                    .font(.system(size: 10.5).monospacedDigit())
                                    .foregroundStyle(DS.textTertiary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                        AxisValueLabel(format: period.bucketComponent == .day
                                       ? .dateTime.day() : .dateTime.month(.abbreviated))
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                    }
                }
                .frame(height: 190)
                CapsuleSwitch(options: FlowMode.allCases, selection: $mode, compact: true) { $0.label }
            }
        }
    }
}

struct NetTrendPanel: View {
    enum Series: String, CaseIterable { case net, assets, debts }

    @Environment(\.amountsHidden) private var amountsHidden
    let points: [NetAssetPoint]
    let period: CashPeriod
    let code: String
    @State private var series: Series = .net
    @State private var hovered: Date?

    private func value(_ point: NetAssetPoint) -> Decimal {
        switch series {
        case .net: return point.net
        case .assets: return point.assets
        case .debts: return point.debts
        }
    }

    private var color: Color { series == .debts ? FlowPalette.expense : FlowPalette.income }

    private var focus: NetAssetPoint? {
        guard let hovered else { return points.last }
        return points.last { $0.date <= hovered } ?? points.first
    }

    var body: some View {
        let _ = amountsHidden
        let ahead: [(Date, Double)] = {
            guard let last = points.last else { return [] }
            return period.bucketStarts().filter { $0 >= last.date }.map { ($0, value(last).doubleValue) }
        }()
        Panel(title: tr("Cash net assets")) {
            if points.isEmpty {
                Text(tr("No records in this period"))
                    .font(DS.caption)
                    .foregroundStyle(DS.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                let delta: Decimal? = points.count >= 2 ? value(points.last!) - value(points.first!) : nil
                VStack(spacing: 10) {
                    if let focus {
                        HStack(spacing: 6) {
                            Text("\(Fmt.compactDate(focus.date))  \(Fmt.money(value(focus), code))")
                                .foregroundStyle(DS.textSecondary)
                            if hovered == nil, let delta, delta != 0 {
                                Text(Fmt.money(delta, code, showSign: true))
                                    .foregroundStyle((series == .debts ? delta <= 0 : delta >= 0)
                                                     ? FlowPalette.income : FlowPalette.expense)
                            }
                        }
                        .font(.system(size: 12.5, weight: .regular).monospacedDigit())
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(DS.tile)
                        .clipShape(Capsule())
                    }
                    Chart {
                        ForEach(points) { point in
                            AreaMark(x: .value("Date", point.date), y: .value("Value", value(point).doubleValue))
                                .foregroundStyle(color.opacity(0.18))
                                .interpolationMethod(.monotone)
                            LineMark(x: .value("Date", point.date), y: .value("Value", value(point).doubleValue))
                                .foregroundStyle(color)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                                .interpolationMethod(.monotone)
                        }
                        if let last = points.last, let end = ahead.last?.0, end > last.date {
                            RuleMark(xStart: .value("Date", last.date), xEnd: .value("Date", end),
                                     y: .value("Value", value(last).doubleValue))
                                .foregroundStyle(color.opacity(0.7))
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        }
                        if let focus {
                            PointMark(x: .value("Date", focus.date), y: .value("Value", value(focus).doubleValue))
                                .symbol(Circle().strokeBorder(lineWidth: 2))
                                .symbolSize(60)
                                .foregroundStyle(color)
                        }
                    }
                    .chartXSelection(value: $hovered)
                    .chartXScale(domain: period.start...period.end())
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                            AxisGridLine().foregroundStyle(DS.border.opacity(0.6))
                            AxisValueLabel {
                                if let amount = value.as(Double.self) {
                                    Text(Fmt.moneyCompact(Decimal(amount), code))
                                        .font(.system(size: 10.5).monospacedDigit())
                                        .foregroundStyle(DS.textTertiary)
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                            AxisValueLabel(format: period.bucketComponent == .day
                                           ? .dateTime.month(.defaultDigits).day() : .dateTime.month(.abbreviated))
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(DS.textTertiary)
                        }
                    }
                    .frame(height: 170)
                    CapsuleSwitch(options: Series.allCases, selection: $series, compact: true) {
                        switch $0 {
                        case .net: return tr("Net")
                        case .assets: return tr("Assets")
                        case .debts: return tr("Debts")
                        }
                    }
                }
            }
        }
    }
}

struct CategoryPanel: View {
    @Environment(\.amountsHidden) private var amountsHidden
    let entries: [CashEntry]
    let period: CashPeriod
    let code: String

    @State private var selection: CategorySelection?
    @State private var kind: TransactionKind = .expense
    @State private var level: CategoryLevel = .first
    @State private var expanded = false
    @State private var hovered: String?
    @State private var selectedAngle: Double?

    private static let collapsedCount = 10

    private var stats: [CategoryStat] {
        CashflowAnalytics.categories(entries, kind: kind, level: level, in: period)
    }

    private func statAt(angle: Double?, in stats: [CategoryStat]) -> CategoryStat? {
        guard let angle else { return nil }
        var sum = 0.0
        for stat in stats {
            sum += stat.amount.doubleValue
            if angle <= sum { return stat }
        }
        return stats.last
    }

    var body: some View {
        let _ = amountsHidden
        let stats = self.stats
        let total = stats.reduce(Decimal(0)) { $0 + $1.amount }
        Panel(title: tr("Categories")) {
            HStack(spacing: 8) {
                CapsuleSwitch(options: [TransactionKind.expense, .income], selection: $kind) { $0.displayName }
                Spacer(minLength: 4)
                CapsuleSwitch(options: CategoryLevel.allCases, selection: $level) {
                    $0 == .first ? tr("Level 1") : tr("Level 2")
                }
            }
            if stats.isEmpty {
                Text(tr("No records in this period"))
                    .font(DS.caption)
                    .foregroundStyle(DS.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                VStack(spacing: 16) {
                    donut(stats, total: total)
                    VStack(spacing: 4) {
                        ForEach(Array(stats.enumerated()), id: \.element.id) { rank, stat in
                            if expanded || rank < Self.collapsedCount {
                                row(stat, rank: rank)
                            }
                        }
                    }
                    if stats.count > Self.collapsedCount {
                        Button(expanded ? tr("Show less") : trf("Show all %d", stats.count)) { expanded.toggle() }
                            .buttonStyle(GhostButtonStyle())
                    }
                }
            }
        }
        .sheet(item: $selection) { CategoryDetailSheet(selection: $0, period: period, code: code) }
    }

    private func donut(_ stats: [CategoryStat], total: Decimal) -> some View {
        let activeName = hovered ?? statAt(angle: selectedAngle, in: stats)?.name
        let activeStat = stats.first { $0.name == activeName }
        return ZStack {
            Chart(Array(stats.enumerated()), id: \.element.id) { rank, stat in
                SectorMark(angle: .value("Amount", stat.amount.doubleValue),
                           innerRadius: .ratio(0.68), angularInset: 1.2)
                    .foregroundStyle(FlowPalette.color(kind: kind, rank: rank))
                    .cornerRadius(3)
                    .opacity(activeName == nil || activeName == stat.name ? 1 : 0.35)
            }
            .chartAngleSelection(value: $selectedAngle)
            .chartLegend(.hidden)
            VStack(spacing: 3) {
                Text(activeName.map(CategoryName.label) ?? kind.displayName)
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(1)
                Text(Fmt.money(activeStat?.amount ?? total, code))
                    .font(DS.money(17))
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let activeStat {
                    Text(Fmt.percent(activeStat.share, decimals: 1, showSign: false))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DS.textTertiary)
                }
            }
            .frame(width: 118)
        }
        .frame(height: 190)
    }

    private func row(_ stat: CategoryStat, rank: Int) -> some View {
        let selected = hovered == stat.name
        let color = FlowPalette.color(kind: kind, rank: rank)
        return Button {
            selection = CategorySelection(name: stat.name, level: level, kind: kind)
        } label: {
            HStack(spacing: 10) {
            CategoryIcon(name: stat.name, kind: kind, size: 34)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(CategoryName.label(stat.name))
                        .font(.system(size: 14, weight: .medium).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                    Text(Fmt.percent(stat.share, decimals: 1, showSign: false))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(DS.textSecondary)
                    Spacer(minLength: 6)
                    Text(Fmt.money(stat.amount, code))
                        .font(DS.money(14.5))
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                        .fixedSize()
                }
                HStack(spacing: 8) {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DS.tile)
                            Capsule().fill(color)
                                .frame(width: max(2, geometry.size.width * stat.share))
                        }
                    }
                    .frame(height: 4)
                    Text((stat.change == 0 ? "" : "\(stat.change > 0 ? "▲" : "▼") \(Fmt.money(abs(stat.change), code)) · ")
                         + "\(stat.count)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(DS.textTertiary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(DS.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(selected ? DS.tile : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: DS.radiusInner, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in hovered = inside ? stat.name : (hovered == stat.name ? nil : hovered) }
    }
}

struct CategorySelection: Equatable, Identifiable {
    var id: String { "\(kind.rawValue)|\(level.rawValue)|\(name)" }
    let name: String
    let level: CategoryLevel
    let kind: TransactionKind

    func matches(_ transaction: Transaction) -> Bool {
        guard transaction.kind == kind else { return false }
        let first = transaction.category.isEmpty ? "—" : transaction.category
        switch level {
        case .first: return first == name
        case .second: return (transaction.subcategory.isEmpty ? first : transaction.subcategory) == name
        }
    }
}

struct RecordRow: View {
    @Environment(\.amountsHidden) private var amountsHidden
    let transaction: Transaction
    var showsDate = false

    private var categoryName: String {
        if !transaction.subcategory.isEmpty { return transaction.subcategory }
        if !transaction.category.isEmpty { return transaction.category }
        return transaction.kind.displayName
    }

    private var title: String { CategoryName.label(categoryName) }

    private var subtitle: String {
        var parts: [String] = []
        if !transaction.subcategory.isEmpty && !transaction.category.isEmpty {
            let parent = CategoryName.label(transaction.category)
            if parent != title { parts.append(parent) }
        }
        let note = transaction.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { parts.append(note) }
        let cal = Calendar.current
        let hm = cal.dateComponents([.hour, .minute], from: transaction.date)
        let isMidnight = (hm.hour ?? 0) == 0 && (hm.minute ?? 0) == 0
        if showsDate {
            parts.append(isMidnight ? Fmt.compactDate(transaction.date) : Fmt.localizedDateTime(transaction.date))
        } else if !isMidnight || parts.isEmpty {
            parts.append(transaction.date.formatted(date: .omitted, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }

    private var accountText: String {
        let from = transaction.account?.name ?? ""
        guard let to = transaction.transferAccount?.name else { return from }
        return from.isEmpty ? "→ \(to)" : "\(from) → \(to)"
    }

    private var amountText: String {
        let net = transaction.netAmount
        switch transaction.kind {
        case .expense: return Fmt.money(-net, transaction.currencyCode)
        case .income: return Fmt.money(net, transaction.currencyCode, showSign: true)
        default:
            let base = Fmt.money(net, transaction.currencyCode)
            if let arrived = transaction.transferAmount, let target = transaction.transferAccount,
               target.currencyCode != transaction.currencyCode {
                return "\(base) → \(Fmt.money(arrived, target.currencyCode))"
            }
            return base
        }
    }

    var body: some View {
        let _ = amountsHidden
        HStack(spacing: 12) {
            CategoryIcon(name: categoryName, kind: transaction.kind, size: TS.rowIcon)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                    if transaction.claimStatus != .none {
                        TagChip(text: transaction.claimStatus.displayName,
                                color: transaction.claimStatus == .pending ? DS.accentText : DS.textSecondary)
                    }
                    if transaction.refundAmount > 0 {
                        TagChip(text: tr("Refund"), color: FlowPalette.income)
                    }
                    if transaction.excludeFromStats && transaction.canBeExcluded {
                        TagChip(text: tr("Not counted"), color: DS.textSecondary)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(amountText)
                    .font(DS.money(15, weight: .medium))
                    .foregroundStyle(FlowPalette.amountColor(transaction.kind))
                    .opacity(transaction.excludeFromStats && transaction.canBeExcluded ? 0.45 : 1)
                    .lineLimit(1)
                    .fixedSize()
                Text(accountText)
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

struct RecordList: View {
    @Environment(\.modelContext) private var context
    let transactions: [Transaction]
    var showsDate = false
    var limit = 200
    @Binding var editing: Transaction?
    @State private var deleting: Transaction?

    var body: some View {
        if transactions.isEmpty {
            Text(tr("No records"))
                .font(DS.caption)
                .foregroundStyle(DS.textTertiary)
                .frame(maxWidth: .infinity, minHeight: 70)
        } else {
            let shown = Array(transactions.prefix(limit))
            LazyVStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, transaction in
                    Button {
                        Haptics.light()
                        editing = transaction
                    } label: {
                        RecordRow(transaction: transaction, showsDate: showsDate)
                    }
                    .buttonStyle(RowPressButtonStyle())
                    .contextMenu {
                        Button(tr("Details…")) { editing = transaction }
                        if transaction.claimStatus == .pending {
                            Button(tr("Mark as claimed")) {
                                Haptics.success()
                                transaction.claimAmount = transaction.amount - transaction.refundAmount
                                transaction.claimStatus = .claimed
                                transaction.updatedAt = Date()
                                try? context.save()
                            }
                        } else if transaction.kind == .expense && transaction.claimStatus == .none {
                            Button(tr("Mark as reimbursable")) {
                                Haptics.selection()
                                transaction.claimStatus = .pending
                                transaction.updatedAt = Date()
                                try? context.save()
                            }
                        }
                        if transaction.canBeExcluded {
                            Button(transaction.excludeActionTitle) {
                                Haptics.selection()
                                transaction.toggleExcluded(in: context)
                            }
                        }
                        Button(tr("Delete"), role: .destructive) { deleting = transaction }
                    }
                    if index < shown.count - 1 {
                        Hairline(inset: 48)
                    }
                }
                if transactions.count > limit {
                    Text(trf("Showing the first %d of %d", limit, transactions.count))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(DS.textTertiary)
                        .padding(.top, 8)
                }
            }
            .confirmationDialog(deleting.map { trf("Delete %@?", Fmt.money($0.amount, $0.currencyCode)) } ?? tr("Delete this record?"),
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button(tr("Delete"), role: .destructive) {
                    if let record = deleting {
                        Haptics.medium()
                        context.delete(record)
                        try? context.save()
                    }
                    deleting = nil
                }
                Button(tr("Cancel"), role: .cancel) { deleting = nil }
            }
        }
    }
}

struct CategoryDetailSheet: View {
    enum SortMode: String, CaseIterable { case date, amount }

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @Query private var rates: [CurrencyRate]

    let selection: CategorySelection
    let period: CashPeriod
    let code: String

    @State private var editing: Transaction?
    @State private var selectedBar: Date?
    @State private var filterSub: String?
    @State private var sortMode: SortMode = .date

    var body: some View {
        let converter = CurrencyConverter(rates: rates, base: code)
        let matching = transactions.filter { selection.matches($0) && !$0.excludeFromStats }
        let inPeriodRaw = matching.filter { period.contains($0.date) }
        let filtered = filterSub.map { sub in
            inPeriodRaw.filter { ($0.subcategory.isEmpty ? $0.category : $0.subcategory) == sub }
        } ?? inPeriodRaw
        let inPeriod: [Transaction] = sortMode == .amount
            ? filtered.sorted {
                converter.toBase($0.netAmount, $0.currencyCode)
                    > converter.toBase($1.netAmount, $1.currencyCode)
            }
            : filtered
        let entries = matching.map { $0.cashEntry(using: converter) }
        let total = entries.filter { period.contains($0.date) }.reduce(Decimal(0)) { $0 + $1.base }
        let step = period.historyStep
        let history = (0..<12).reversed().map { offset -> (Date, Decimal) in
            let slice = step.shifted(by: -offset)
            return (slice.start, entries.filter { slice.contains($0.date) }.reduce(Decimal(0)) { $0 + $1.base })
        }
        let barUnit: Calendar.Component = step.unit == .week ? .weekOfYear : (step.unit == .month ? .month : .year)
        let focusedBar = selectedBar.flatMap { picked in
            history.first { Calendar.current.isDate($0.0, equalTo: picked, toGranularity: barUnit) }
        }
        let subcategories: [CategoryStat] = selection.level == .first
            ? CashflowAnalytics.categories(entries, kind: selection.kind, level: .second, in: period)
                .filter { $0.name != selection.name }
            : []

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CategoryIcon(name: selection.name, kind: selection.kind, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CategoryName.label(selection.name))
                        .font(.system(size: 18, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                    Text("\(Fmt.money(total, code)) · \(trf("%d records", inPeriodRaw.count))")
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(DS.textSecondary)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(DS.tile)
                        .clipShape(Circle())
                }
                .buttonStyle(PressOpacityButtonStyle())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(tr("Close"))
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let focusedBar {
                        let barLabel: String = {
                            let locale = L10n.current.locale
                            switch step.unit {
                            case .year: return focusedBar.0.formatted(.dateTime.year().locale(locale))
                            case .week: return focusedBar.0.formatted(.dateTime.month(.abbreviated).day().locale(locale))
                            default: return focusedBar.0.formatted(.dateTime.year().month(.abbreviated).locale(locale))
                            }
                        }()
                        HStack {
                            Spacer()
                            Text("\(barLabel)  \(Fmt.money(focusedBar.1, code))")
                                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(DS.tile)
                                .clipShape(Capsule())
                            Spacer()
                        }
                    }
                    Chart(history, id: \.0) { start, amount in
                        let isFocused = focusedBar?.0 == start || (focusedBar == nil && start == step.start)
                        BarMark(x: .value("Date", start, unit: barUnit),
                                y: .value("Amount", amount.doubleValue))
                            .foregroundStyle(selection.kind == .income ? FlowPalette.income : FlowPalette.expense)
                            .cornerRadius(3)
                            .opacity(isFocused ? 1 : 0.48)
                    }
                    .chartXSelection(value: $selectedBar)
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                            AxisGridLine().foregroundStyle(DS.border.opacity(0.6))
                            AxisValueLabel {
                                if let amount = value.as(Double.self) {
                                    Text(Fmt.moneyCompact(Decimal(amount), code)).font(.system(size: 10.5).monospacedDigit())
                                        .foregroundStyle(DS.textTertiary)
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                            AxisValueLabel(format: step.unit == .year ? .dateTime.year()
                                           : (step.unit == .week ? .dateTime.month(.defaultDigits).day()
                                              : .dateTime.month(.abbreviated)))
                                .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(DS.textTertiary)
                        }
                    }
                    .frame(height: 140)
                    .padding(14)
                    .surfaceCard(radius: DS.radiusCard)

                    if !subcategories.isEmpty {
                        VStack(spacing: 4) {
                            ForEach(subcategories) { stat in
                                let active = filterSub == stat.name
                                Button {
                                    Haptics.selection()
                                    withAnimation(.snappy(duration: 0.18)) {
                                        filterSub = active ? nil : stat.name
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        CategoryIcon(name: stat.name, kind: selection.kind, size: 26)
                                        Text(CategoryName.label(stat.name))
                                            .font(.system(size: 13.5, weight: active ? .semibold : .medium).monospacedDigit())
                                            .foregroundStyle(active ? DS.accentText : DS.textPrimary)
                                            .lineLimit(1)
                                        Text(Fmt.percent(stat.share, decimals: 1, showSign: false))
                                            .font(.system(size: 12).monospacedDigit())
                                            .foregroundStyle(DS.textSecondary)
                                        Spacer()
                                        Text(Fmt.money(stat.amount, code))
                                            .font(DS.money(13.5))
                                            .foregroundStyle(DS.textPrimary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(active ? DS.accentDark.opacity(0.6) : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: DS.radiusInner, style: .continuous))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PressOpacityButtonStyle(scale: 0.99))
                            }
                        }
                        .padding(10)
                        .surfaceCard(radius: DS.radiusCard)
                    }

                    HStack {
                        Text(filterSub.map { "\(CategoryName.label($0)) · \(inPeriod.count)" } ?? trf("%d records", inPeriod.count))
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(DS.textSecondary)
                        Spacer()
                        PhoneChip(text: sortMode == .date ? tr("By date") : tr("By amount"),
                                  symbol: "arrow.up.arrow.down", active: sortMode == .amount) {
                            withAnimation(.snappy(duration: 0.18)) {
                                sortMode = sortMode == .date ? .amount : .date
                            }
                        }
                    }

                    VStack(spacing: 0) {
                        RecordList(transactions: inPeriod, showsDate: true, editing: $editing)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .surfaceCard(radius: DS.radiusCard)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 560, height: 640)
        #endif
        .sheet(item: $editing) { RecordDetailView(transaction: $0) }
    }
}
