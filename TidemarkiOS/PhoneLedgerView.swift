import SwiftUI
import SwiftData

struct PhoneLedgerView: View {
    @Environment(AppState.self) private var app

    var body: some View { PhoneLedgerPage(period: app.ledgerPeriod) }
}

private struct PhoneLedgerPage: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var transactions: [Transaction]
    @Query private var rates: [CurrencyRate]

    init(period: CashPeriod) {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -7, to: period.start) ?? period.start
        let limit = cal.date(byAdding: .day, value: 7, to: period.limit) ?? period.limit
        _transactions = Query(filter: #Predicate<Transaction> { $0.date >= start && $0.date < limit },
                              sort: \.date, order: .reverse, animation: .snappy)
    }

    @State private var showsCalendar = false
    @State private var selectedDay: Date?
    @State private var editing: Transaction?
    @State private var deleting: Transaction?

    private struct DayGroup: Identifiable {
        let day: Date
        let records: [Transaction]
        let expense: Decimal
        let income: Decimal
        var id: Date { day }
    }

    private var isCurrentMonth: Bool {
        app.ledgerPeriod.contains(Date())
    }

    var body: some View {
        let _ = app.amountsHidden
        let code = app.baseCurrency
        let converter = CurrencyConverter(rates: rates, base: code)
        let period = app.ledgerPeriod
        let allEntries = transactions.map { $0.cashEntry(using: converter) }
        let inPeriod = transactions.filter { period.contains($0.date) }
        let entries = inPeriod.map { $0.cashEntry(using: converter) }
        let baseByID = Dictionary(zip(inPeriod.map(\.id), entries.map(\.base)), uniquingKeysWith: { a, _ in a })
        let summary = CashflowAnalytics.summary(entries, in: period)
        let calendar = Calendar.current

        let shown: [Transaction] = {
            if showsCalendar, let day = selectedDay {
                return transactions.filter { calendar.isDate($0.date, inSameDayAs: day) }
            }
            return inPeriod
        }()
        let groups: [DayGroup] = Dictionary(grouping: shown) { calendar.startOfDay(for: $0.date) }
            .map { day, records in
                var expense: Decimal = 0
                var income: Decimal = 0
                for record in records where !record.excludeFromStats {
                    let base = baseByID[record.id] ?? record.cashEntry(using: converter).base
                    if record.kind == .expense { expense += base }
                    if record.kind == .income { income += base }
                }
                return DayGroup(day: day, records: records, expense: expense, income: income)
            }
            .sorted { $0.day > $1.day }

        @Bindable var app = app
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TS.cardSpacing + 2) {
                    header
                    summaryCard(summary, code: code)
                    if showsCalendar {
                        Panel {
                            MonthCalendar(period: $app.ledgerPeriod, entries: allEntries,
                                          code: code, selectedDay: $selectedDay)
                        }
                    }
                    if showsCalendar, let day = selectedDay {
                        HStack(spacing: 8) {
                            Text(Fmt.compactDate(day))
                                .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.accentText)
                            Spacer()
                            Button {
                                Haptics.light()
                                withAnimation(.snappy(duration: 0.2)) { selectedDay = nil }
                            } label: {
                                Label(tr("Show all"), systemImage: "xmark.circle.fill")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(DS.textSecondary)
                            }
                            .buttonStyle(PressOpacityButtonStyle())
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(DS.accentDark.opacity(0.75))
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(DS.accentText.opacity(0.25), lineWidth: 0.5))
                    }
                    if groups.isEmpty {
                        emptyState
                    }
                    ForEach(groups) { group in
                        dayBlock(group, code: code)
                    }
                }
                .padding(.horizontal, DS.phoneMargin)
                .padding(.top, PageTitle<EmptyView>.pageTop)
                .padding(.bottom, 110)
            }
            AddRecordButton(defaultDate: showsCalendar ? selectedDay : nil)
        }
        .background(DS.page)
        .sheet(item: $editing) { RecordDetailView(transaction: $0) }
        .confirmationDialog(deleting.map { trf("Delete %@?", Fmt.money($0.amount, $0.currencyCode)) } ?? tr("Delete this record?"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) {
                if let record = deleting { delete(record) }
                deleting = nil
            }
            Button(tr("Cancel"), role: .cancel) { deleting = nil }
        }
        .onChange(of: app.ledgerPeriod) { _, next in
            if let day = selectedDay, !next.contains(day) { selectedDay = nil }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.openDetail)) { _ in
            editing = transactions.first { !$0.address.isEmpty } ?? transactions.first
        }
        #endif
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(DS.textTertiary)
            Text(selectedDay != nil && showsCalendar ? tr("No records on this day") : tr("No records"))
                .font(DS.body)
                .foregroundStyle(DS.textSecondary)
            if showsCalendar && selectedDay != nil {
                Button(tr("Show all")) {
                    Haptics.light()
                    withAnimation(.snappy(duration: 0.2)) { selectedDay = nil }
                }
                .buttonStyle(GhostButtonStyle())
            } else if !isCurrentMonth {
                Button(tr("This month")) {
                    Haptics.light()
                    app.ledgerPeriod = CashPeriod(unit: .month, containing: Date())
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    private var header: some View {
        PageTitle(title: tr("Ledger")) {
            HStack(spacing: 4) {
                RoundIconButton(symbol: "chevron.left", size: 32) {
                    app.ledgerPeriod = app.ledgerPeriod.shifted(by: -1)
                }
                Button {
                    guard !isCurrentMonth else { return }
                    Haptics.selection()
                    app.ledgerPeriod = CashPeriod(unit: .month, containing: Date())
                } label: {
                    Text(app.ledgerPeriod.title)
                        .font(.system(size: 15.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isCurrentMonth ? DS.textPrimary : DS.accentText)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 4)
                        .frame(minHeight: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressOpacityButtonStyle())
                RoundIconButton(symbol: "chevron.right", size: 32) {
                    app.ledgerPeriod = app.ledgerPeriod.shifted(by: 1)
                }
                RoundIconButton(symbol: "calendar", size: 32, active: showsCalendar) {
                    withAnimation(.snappy(duration: 0.22)) { showsCalendar.toggle() }
                }
            }
        }
    }

    private func summaryCard(_ summary: CashSummary, code: String) -> some View {
        HeroCard(label: tr("Expense"), labelColor: FlowPalette.expense, value: Fmt.money(summary.expense, code)) {
            InlineFigure(label: tr("Income"), value: Fmt.money(summary.income, code), valueColor: FlowPalette.income)
            InlineFigure(label: tr("Balance"), value: Fmt.money(summary.balance, code, showSign: true),
                         valueColor: summary.balance >= 0 ? FlowPalette.income : FlowPalette.expense)
            if summary.claimPending > 0 {
                InlineFigure(label: tr("Pending"), value: Fmt.money(summary.claimPending, code), valueColor: DS.accentText)
            }
        }
    }

    private func dayHeaderTitle(_ day: Date) -> String {
        let cal = Calendar.current
        let locale = L10n.current.locale
        let sameYear = cal.component(.year, from: day) == cal.component(.year, from: Date())
        let formatted = sameYear
            ? day.formatted(.dateTime.month(.twoDigits).day(.twoDigits).weekday(.abbreviated).locale(locale))
            : day.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).weekday(.abbreviated).locale(locale))
        if cal.isDateInToday(day) { return "\(tr("Today")) · \(formatted)" }
        if cal.isDateInYesterday(day) { return "\(tr("Yesterday")) · \(formatted)" }
        return formatted
    }

    private func dayBlock(_ group: DayGroup, code: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(dayHeaderTitle(group.day))
                    .foregroundStyle(DS.textSecondary)
                Spacer()
                if group.expense > 0 { Text("\(tr("Exp")) \(Fmt.money(group.expense, code))") }
                if group.income > 0 {
                    Text("\(tr("Inc")) \(Fmt.money(group.income, code))").foregroundStyle(FlowPalette.income)
                }
            }
            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
            .foregroundStyle(DS.textTertiary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(group.records.enumerated()), id: \.element.id) { index, record in
                    Button {
                        Haptics.light()
                        editing = record
                    } label: {
                        RecordRow(transaction: record)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(RowPressButtonStyle())
                    .contextMenu {
                        Button(tr("Details…")) { editing = record }
                        if record.claimStatus == .pending {
                            Button(tr("Mark as claimed")) {
                                Haptics.success()
                                record.claimAmount = record.amount - record.refundAmount
                                record.claimStatus = .claimed
                                record.updatedAt = Date()
                                try? context.save()
                            }
                        } else if record.kind == .expense && record.claimStatus == .none {
                            Button(tr("Mark as reimbursable")) {
                                Haptics.selection()
                                record.claimStatus = .pending
                                record.updatedAt = Date()
                                try? context.save()
                            }
                        }
                        if record.canBeExcluded {
                            Button(record.excludeActionTitle) {
                                Haptics.selection()
                                record.toggleExcluded(in: context)
                            }
                        }
                        Button(tr("Delete"), role: .destructive) { deleting = record }
                    }
                    if index < group.records.count - 1 {
                        Hairline(inset: 64)
                    }
                }
            }
            .padding(.vertical, 4)
            .surfaceCard(radius: DS.radiusCard)
        }
    }

    private func delete(_ record: Transaction) {
        Haptics.medium()
        context.delete(record)
        try? context.save()
    }
}

private struct AddRecordButton: View {
    var defaultDate: Date? = nil
    @State private var creating = false

    var body: some View {
        Button {
            Haptics.light()
            creating = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.heroInk)
                .frame(width: 56, height: 56)
                .background(DS.accent)
                .clipShape(Circle())
                .shadow(color: DS.accent.opacity(0.35), radius: 14, y: 6)
                .contentShape(Circle())
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.92))
        .padding(.trailing, DS.phoneMargin)
        .padding(.bottom, 18)
        .accessibilityLabel(tr("Add record"))
        .sheet(isPresented: $creating) {
            QuickEntryView(defaultDate: defaultDate)
                .presentationDetents([.large])
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.openEntry)) { _ in creating = true }
        #endif
    }
}
