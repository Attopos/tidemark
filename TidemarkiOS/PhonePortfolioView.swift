import SwiftUI
import SwiftData

struct PhonePortfolioView: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var allHoldings: [Holding]
    @Query private var rates: [CurrencyRate]

    private enum ConfirmAction: Identifiable {
        case close(Holding, String)
        case delete(Holding, String)

        var id: String {
            switch self {
            case .close(let h, _): return "close-\(h.id)"
            case .delete(let h, _): return "del-\(h.id)"
            }
        }

        var title: String {
            switch self {
            case .close(_, let name): return trf("Mark “%@” as sold?", name)
            case .delete(_, let name): return trf("Delete “%@”?", name)
            }
        }
    }

    @State private var selectedHolding: Holding?
    @State private var updatingHolding: Holding?
    @State private var editingHolding: Holding?
    @State private var creatingHolding = false
    @State private var confirmAction: ConfirmAction?
    @State private var restoring = false
    @State private var lockBanner: String?
    @State private var lockBannerTask: Task<Void, Never>?

    var body: some View {
        let _ = app.amountsHidden
        content
            .background(DS.page)
            .sheet(item: $selectedHolding) { holding in
                HoldingDetailSheet(holding: holding, onDeleted: { selectedHolding = nil })
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $updatingHolding) { holding in
                BalanceSheet(holding: holding)
                    .presentationDetents([.height(460)])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingHolding) { holding in
                HoldingEditorSheet(holding: holding)
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $creatingHolding) {
                HoldingEditorSheet(holding: nil)
                    .presentationDragIndicator(.visible)
            }
            .confirmationDialog(
                confirmAction?.title ?? "",
                isPresented: Binding(get: { confirmAction != nil }, set: { if !$0 { confirmAction = nil } }),
                titleVisibility: .visible
            ) {
                if let action = confirmAction {
                    switch action {
                    case .close(let holding, _):
                        Button(tr("Mark as sold"), role: .destructive) {
                            confirmAction = nil
                            guard !holding.isDeleted, holding.modelContext != nil else { return }
                            Haptics.medium()
                            holding.close(on: Date(), source: .manual, in: context)
                            try? context.save()
                        }
                    case .delete(let holding, _):
                        Button(tr("Delete"), role: .destructive) {
                            confirmAction = nil
                            guard !holding.isDeleted, holding.modelContext != nil else { return }
                            Haptics.medium()
                            context.delete(holding)
                            try? context.save()
                        }
                    }
                }
                Button(tr("Cancel"), role: .cancel) { confirmAction = nil }
            } message: {
                if case .delete = confirmAction {
                    Text(tr("Its valuation history is removed too. To keep the history, use Mark as sold."))
                }
            }
            .fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { app.restoreBackup(from: url, into: context) }
            }
    }

    private var title: some View {
        PageTitle(title: tr("Portfolio")) {
            HStack(spacing: 8) {
                RoundIconButton(
                    symbol: app.portfolioCreationLocked ? "lock.fill" : "lock.open",
                    active: app.portfolioCreationLocked
                ) {
                    app.portfolioCreationLocked.toggle()
                    showLockBanner(
                        app.portfolioCreationLocked
                            ? tr("Locked · Screenshots only update existing holdings")
                            : tr("Unlocked · Screenshots can add new holdings")
                    )
                }
                .accessibilityLabel(tr("Creation lock"))

                RoundIconButton(symbol: "text.viewfinder") {
                    app.ocrImportPresented = true
                }
                .accessibilityLabel(tr("Import screenshot"))

                RoundIconButton(symbol: "plus", active: true) {
                    creatingHolding = true
                }
                .accessibilityLabel(tr("Add holding"))
            }
        }
    }

    private func showLockBanner(_ text: String) {
        lockBannerTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) { lockBanner = text }
        lockBannerTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { lockBanner = nil }
        }
    }

    private var content: some View {
        let summary = PortfolioSummary(allHoldings: allHoldings, rates: rates, baseCurrency: app.baseCurrency)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: TS.cardSpacing) {
                    title
                    if let lockBanner {
                        HStack(spacing: 6) {
                            Image(systemName: app.portfolioCreationLocked ? "lock.fill" : "lock.open")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DS.accentText)
                            Text(lockBanner)
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.textPrimary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .surfaceCard(radius: 14)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if summary.rows.isEmpty {
                        empty
                    } else {
                        totalCard(summary)
                        exposureGrid(summary) { groupID in
                            Haptics.light()
                            withAnimation(.snappy(duration: 0.25)) {
                                proxy.scrollTo(groupID, anchor: .top)
                            }
                        }
                        if summary.history.count >= 2 {
                            PhoneCard(title: tr("History")) {
                                Text(trf("%d valuation days", summary.history.count))
                                    .font(TS.caption)
                                    .foregroundStyle(DS.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            } content: {
                                PortfolioHistoryChart(points: summary.history, currency: app.baseCurrency)
                            }
                        }
                        holdingsCard(summary)
                    }
                }
                .padding(.horizontal, DS.phoneMargin)
                .padding(.top, PageTitle<EmptyView>.pageTop)
                .padding(.bottom, 28)
            }
        }
    }

    private var empty: some View {
        EmptyStateView(
            icon: "chart.pie",
            title: tr("No holdings yet"),
            subtitle: tr("Add your holdings manually first, then update their latest prices anytime with a screenshot.")
        ) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button(tr("Add holding")) {
                        Haptics.light()
                        creatingHolding = true
                    }
                    .buttonStyle(AccentButtonStyle())

                    if !app.portfolioCreationLocked {
                        Button(tr("Import screenshot")) {
                            Haptics.light()
                            app.ocrImportPresented = true
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                }
                Button(tr("Restore from backup…")) {
                    Haptics.light()
                    restoring = true
                }
                .buttonStyle(GhostButtonStyle())

                if let message = app.backupMessage {
                    Text(message)
                        .font(DS.caption)
                        .foregroundStyle(app.backupFailed ? DS.warning : DS.textSecondary)
                }
            }
            .padding(.top, 4)
        }
        .surfaceCard(radius: DS.radiusCard)
    }

    private func totalCard(_ summary: PortfolioSummary) -> some View {
        let code = app.baseCurrency
        let segments = summary.groups.filter { $0.baseValue > 0 }
        return PhoneCard(title: tr("Total value")) {
            AmountsEye()
            Spacer()
            PhoneChip(text: "\(Fmt.symbol(for: code)) \(code)") {
                let all = AppState.baseCurrencies
                app.baseCurrency = all[((all.firstIndex(of: code) ?? 0) + 1) % all.count]
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Fmt.money(summary.total, code))
                        .font(TS.hero)
                        .tracking(-0.6)
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    HStack(spacing: 6) {
                        Text(trf("%d assets", summary.valuedRows.count))
                        if let asOf = summary.asOf {
                            Text("· \(tr("As of")) \(Fmt.dateMedium.string(from: asOf))")
                        }
                    }
                    .font(TS.caption)
                    .foregroundStyle(DS.textSecondary)
                    if let stale = summary.staleNote {
                        Text(stale).font(TS.caption).foregroundStyle(DS.warning)
                    }
                }
                SegmentBar(segments: segments.map {
                    .init(id: $0.id, fraction: summary.share($0.baseValue), color: $0.exposure.markColor)
                })
                LazyVGrid(columns: PhoneCard<EmptyView, EmptyView>.twoColumns, alignment: .leading, spacing: 8) {
                    ForEach(summary.familyShares, id: \.family) { item in
                        HStack(spacing: 6) {
                            Circle().fill(item.family.color).frame(width: 8, height: 8)
                            Text(item.family.displayName).foregroundStyle(DS.textSecondary)
                            Text(Fmt.percent(item.share, showSign: false)).foregroundStyle(DS.textPrimary)
                        }
                        .font(TS.label)
                    }
                }
                if let profit = summary.valuation.profit {
                    let color = profit.profit >= 0 ? DS.positive : DS.negative
                    HStack(spacing: 5) {
                        Text(tr("Unrealized P/L")).foregroundStyle(DS.textSecondary)
                        Text(Fmt.money(profit.profit, code, showSign: true)).foregroundStyle(color)
                        if let rate = profit.rate {
                            Text("(\(Fmt.percent(rate)))").foregroundStyle(color)
                        }
                    }
                    .font(TS.label)
                    if profit.coverage < 0.995 {
                        Text(trf("covers %@ of value", Fmt.percent(profit.coverage, decimals: 0, showSign: false)))
                            .font(TS.caption)
                            .foregroundStyle(DS.textTertiary)
                    }
                }
                if let rate = summary.rateCaption {
                    Text(rate).font(TS.caption).foregroundStyle(DS.textTertiary)
                }
            }
        }
    }

    private func exposureGrid(_ summary: PortfolioSummary, onSelect: @escaping (String) -> Void) -> some View {
        LazyVGrid(columns: PhoneCard<EmptyView, EmptyView>.twoColumns, spacing: TS.gridGap) {
            ForEach(summary.groups.filter { $0.baseValue > 0 }) { group in
                Button { onSelect(group.id) } label: {
                    PortfolioView.ExposureCard(group: group, share: summary.share(group.baseValue),
                                               baseCurrency: app.baseCurrency)
                }
                .buttonStyle(PressOpacityButtonStyle(scale: 0.97))
            }
        }
    }

    private func deferModal(_ work: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            work()
        }
    }

    private func holdingsCard(_ summary: PortfolioSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(summary.groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(group.exposure.markColor)
                            .frame(width: 8, height: 8)
                        Text(group.exposure.displayName)
                            .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DS.textPrimary)
                        Spacer()
                        Text(Fmt.percent(summary.share(group.baseValue), showSign: false))
                            .font(TS.label)
                            .foregroundStyle(DS.textSecondary)
                    }
                    .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        ForEach(Array(group.rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 { Hairline(inset: 58) }
                            Button {
                                Haptics.light()
                                selectedHolding = row.holding
                            } label: {
                                holdingRow(row, color: group.exposure.markColor, summary: summary)
                            }
                            .buttonStyle(RowPressButtonStyle())
                            .contextMenu {
                                rowMenu(row)
                            }
                        }
                    }
                    .surfaceCard(radius: DS.radiusCard)
                }
                .padding(.top, 4)
                .id(group.id)
            }
        }
    }

    private func holdingRow(_ row: PortfolioRow, color: Color, summary: PortfolioSummary) -> some View {
        HStack(spacing: 12) {
            AssetIcon(name: row.holding.asset?.name ?? row.name, symbol: row.holding.asset?.symbol ?? "",
                      color: color)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.name)
                    .font(TS.title)
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if !row.meta.isEmpty { Text(row.meta).lineLimit(1) }
                    if let updated = row.updated {
                        if !row.meta.isEmpty { Text("·") }
                        Text(Fmt.relative(updated)).foregroundStyle(row.isStale ? DS.warning : DS.textTertiary)
                    }
                }
                .font(TS.caption)
                .foregroundStyle(DS.textTertiary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if let native = row.nativeValue {
                    MoneyText(row.baseValue, app.baseCurrency, font: DS.moneyTable)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if row.currency.uppercased() != app.baseCurrency.uppercased() {
                        Text(Fmt.money(native, row.currency) + " " + row.currency.uppercased())
                            .font(TS.caption)
                            .foregroundStyle(DS.textTertiary)
                    } else {
                        Text(Fmt.percent(summary.share(row.baseValue), showSign: false))
                            .font(TS.caption)
                            .foregroundStyle(DS.textTertiary)
                    }
                } else {
                    Text(tr("no valuation")).font(TS.caption).foregroundStyle(DS.warning)
                }
            }
        }
        .padding(.horizontal, TS.rowInsetH)
        .padding(.vertical, TS.rowInsetV)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func rowMenu(_ row: PortfolioRow) -> some View {
        Button(tr("Details…")) {
            deferModal { selectedHolding = row.holding }
        }
        Button(tr("Update balance…")) {
            deferModal { updatingHolding = row.holding }
        }
        Button(tr("Edit…")) {
            deferModal { editingHolding = row.holding }
        }
        Button(tr("Mark as sold")) {
            let name = row.holding.asset?.displayName ?? row.name
            deferModal { confirmAction = .close(row.holding, name) }
        }
        Divider()
        Button(tr("Delete holding"), role: .destructive) {
            let name = row.holding.asset?.displayName ?? row.name
            deferModal { confirmAction = .delete(row.holding, name) }
        }
    }
}
