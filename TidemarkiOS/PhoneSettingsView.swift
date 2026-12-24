import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct PhoneSettingsView: View {
    @Environment(AppState.self) private var app
    let storageError: String?

    var body: some View {
        NavigationStack {
            SetupPage(title: tr("Settings"), showsBack: false) {
                SetupCard {
                    SetupLink(icon: "repeat", title: tr("Periodic Records")) {
                        PresetsView(showsDone: false)
                            .padding(.horizontal, DS.phoneMargin)
                            .padding(.vertical, 16)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .background(DS.page)
                            .phoneHeader {
                                PhoneHeader(title: tr("Periodic Records")) { PhoneBackButton() } trailing: { EmptyView() }
                            }
                    }
                    SetupDivider()
                    SetupLink(icon: "square.grid.2x2", title: tr("Categories")) {
                        CategoryManagerView(showsDone: false)
                            .padding(.horizontal, DS.phoneMargin)
                            .padding(.vertical, 16)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .background(DS.page)
                            .phoneHeader {
                                PhoneHeader(title: tr("Categories")) { PhoneBackButton() } trailing: { EmptyView() }
                            }
                    }
                    SetupDivider()
                    SetupLink(icon: "arrow.up.right", tint: FlowPalette.expense, title: tr("Default expense account")) {
                        DefaultAccountView(kind: .expense)
                    }
                    SetupDivider()
                    SetupLink(icon: "arrow.down.left", tint: FlowPalette.income, title: tr("Default income account")) {
                        DefaultAccountView(kind: .income)
                    }
                }
                SetupCard {
                    SetupLink(icon: "icloud", title: tr("iCloud Sync")) {
                        CloudSyncSettingsView(storageError: storageError)
                    }
                    SetupDivider()
                    SetupLink(icon: "arrow.clockwise.icloud", title: tr("Data Backup")) {
                        BackupSettingsView()
                    }
                    SetupDivider()
                    SetupLink(icon: "square.and.arrow.down", title: tr("Import Data")) {
                        ImportDataView()
                    }
                    SetupDivider()
                    SetupLink(icon: "square.and.arrow.up", title: tr("Export Data")) {
                        ExportDataView()
                    }
                }
                SetupCard {
                    SetupLink(icon: "circle.lefthalf.filled", title: tr("Appearance"),
                              value: app.appearance.title) { AppearanceSettingsView() }
                    SetupDivider()
                    SetupLink(icon: "banknote", title: tr("Currency"),
                              value: app.baseCurrency) { CurrencySettingsView() }
                    SetupDivider()
                    SetupLink(icon: "globe", title: tr("Language"),
                              value: app.language.displayName) { LanguageSettingsView() }
                }
                SetupCard {
                    SetupLink(icon: "lock", title: tr("Protection")) { ProtectionView() }
                }
            }
        }
    }
}

struct SetupPage<Content: View>: View {
    let title: String
    var showsBack = true
    @ViewBuilder let content: Content

    var body: some View {
        if showsBack {
            scroll
                .phoneHeader {
                    PhoneHeader(title: title) { PhoneBackButton() } trailing: { EmptyView() }
                }
        } else {
            scroll
                .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var scroll: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !showsBack { PageTitle(title: title) }
                content
            }
            .padding(.horizontal, DS.phoneMargin)
            .padding(.top, showsBack ? 6 : PageTitle<EmptyView>.pageTop)
            .padding(.bottom, 28)
        }
        .background(DS.page)
    }
}

struct SetupCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .surfaceCard(radius: DS.radiusCard)
    }
}

struct SetupIcon: View {
    let icon: String
    var tint: Color = DS.textPrimary

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 14, weight: .medium).monospacedDigit())
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)
            .background(DS.tile)
            .clipShape(Circle())
    }
}

struct SetupRowLabel<Trailing: View>: View {
    var icon: String?
    var tint: Color = DS.textPrimary
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let icon { SetupIcon(icon: icon, tint: tint) }
            Text(title)
                .font(.system(size: 15.5, weight: .regular).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
            Spacer(minLength: 8)
            trailing
        }
        .frame(minHeight: 52)
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
    }
}

struct SetupLink<Destination: View>: View {
    let icon: String
    var tint: Color = DS.textPrimary
    let title: String
    var value: String?
    @ViewBuilder let destination: Destination

    var body: some View {
        NavigationLink {
            destination
        } label: {
            SetupRowLabel(icon: icon, tint: tint, title: title) {
                if let value {
                    Text(value).font(.system(size: 15).monospacedDigit()).foregroundStyle(DS.textSecondary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
            }
        }
        .buttonStyle(RowPressButtonStyle())
    }
}

struct SetupDivider: View {
    var inset: CGFloat = 58

    var body: some View {
        Hairline(inset: inset)
    }
}

struct SetupChoice: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            SetupRowLabel(title: title) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DS.accentText)
                }
            }
        }
        .buttonStyle(RowPressButtonStyle())
    }
}

struct SetupNote: View {
    let text: String
    var color: Color = DS.textSecondary

    var body: some View {
        Text(text)
            .font(DS.caption)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
    }
}

struct SetupChoices<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let title: (Option) -> String
    let select: (Option) -> Void

    var body: some View {
        SetupCard {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                if index > 0 { SetupDivider(inset: 16) }
                SetupChoice(title: title(option), selected: option == selection) { select(option) }
            }
        }
    }
}

struct ProtectionView: View {
    @Environment(AppLock.self) private var lock

    var body: some View {
        SetupPage(title: tr("Protection")) {
            SetupCard {
                SetupRowLabel(icon: lock.biometryIcon, title: tr("App lock")) {
                    Toggle("", isOn: Binding(get: { lock.enabled },
                                             set: { on in Task { await lock.setEnabled(on) } }))
                        .labelsHidden()
                        .tint(DS.accent)
                }
            }
            if let message = lock.message {
                SetupNote(text: message)
            }
            if lock.enabled {
                SetupChoices(options: AppLock.Delay.allCases, selection: lock.delay, title: \.title) { lock.delay = $0 }
            }
        }
    }
}

struct BackupSettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @State private var file: URL?
    @State private var restoring = false
    @State private var importError: String?

    var body: some View {
        SetupPage(title: tr("Data Backup")) {
            SetupCard {
                Button {
                    Haptics.light()
                    file = nil
                    app.backUp(context)
                } label: {
                    SetupRowLabel(icon: "arrow.clockwise", title: tr("Back up now")) { EmptyView() }
                }
                .buttonStyle(RowPressButtonStyle())
                SetupDivider()
                if let file {
                    ShareLink(item: file) {
                        SetupRowLabel(icon: "square.and.arrow.up", title: tr("Share backup file")) {
                            Text(file.lastPathComponent).font(DS.caption).foregroundStyle(DS.textTertiary).lineLimit(1)
                        }
                    }
                    .buttonStyle(RowPressButtonStyle())
                } else {
                    Button {
                        Haptics.light()
                        file = app.backupFile(context)
                    } label: {
                        SetupRowLabel(icon: "doc.badge.arrow.up", title: tr("Export backup")) { EmptyView() }
                    }
                    .buttonStyle(RowPressButtonStyle())
                }
                SetupDivider()
                Button {
                    Haptics.light()
                    restoring = true
                } label: {
                    SetupRowLabel(icon: "clock.arrow.circlepath", title: tr("Restore from backup…")) {
                        EmptyView()
                    }
                }
                .buttonStyle(RowPressButtonStyle())
            }
            if let importError {
                SetupNote(text: importError, color: DS.warning)
            } else if let message = app.backupMessage {
                SetupNote(text: message, color: app.backupFailed ? DS.warning : DS.textSecondary)
            } else if let last = app.lastBackup {
                SetupNote(text: "\(tr("Last backup")) \(Fmt.relative(last))")
            }
        }
        .fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                importError = nil
                file = nil
                app.restoreBackup(from: url, into: context)
            case .failure(let failure):
                importError = failure.localizedDescription
            }
        }
    }
}

struct CloudSyncSettingsView: View {
    @Environment(CloudSync.self) private var sync: CloudSync?
    let storageError: String?

    var body: some View {
        SetupPage(title: tr("iCloud Sync")) {
            SetupCard {
                SyncStatusView()
                    .padding(.horizontal, 18)
                    .frame(minHeight: 56)
                if let last = sync?.lastActivity {
                    SetupDivider(inset: 18)
                    SetupRowLabel(title: tr("Last synced")) {
                        Text(Fmt.localizedDateTime(last)).font(DS.caption).foregroundStyle(DS.textSecondary)
                    }
                }
                if let sync {
                    SetupDivider(inset: 18)
                    SetupRowLabel(title: tr("Sent / received")) {
                        Text("↑\(sync.sentCount) ↓\(sync.receivedCount)").font(DS.caption).foregroundStyle(DS.textSecondary)
                    }
                }
            }
            if let storageError {
                SetupNote(text: storageError, color: DS.warning)
            }
            if sync?.portfolioBlocked == true {
                SetupNote(text: tr("Portfolio sync is waiting for the iCloud schema."), color: DS.warning)
            }
        }
    }
}

struct ImportDataView: View {
    @State private var picking = false
    @State private var reviewing: ImportFile?
    @State private var error: String?

    static let xlsx = UTType("org.openxmlformats.spreadsheetml.sheet") ?? UTType(filenameExtension: "xlsx") ?? .data

    var body: some View {
        SetupPage(title: tr("Import Data")) {
            SetupCard {
                Button { picking = true } label: {
                    SetupRowLabel(icon: "doc.badge.plus", title: tr("Choose an iCost export (.xlsx)")) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                    }
                }
                .buttonStyle(RowPressButtonStyle())
            }
            if let error {
                SetupNote(text: error)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [Self.xlsx]) { result in
            switch result {
            case .success(let url): reviewing = ImportFile(url: url)
            case .failure(let failure): error = failure.localizedDescription
            }
        }
        .sheet(item: $reviewing) { LedgerImportReview(url: $0.url) }
    }
}

struct ImportFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct LedgerImportReview: View {
    let url: URL
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var parsed: LedgerExportImporter.Parsed?
    @State private var preview: LedgerExportImporter.Stats?
    @State private var result: LedgerExportImporter.Stats?
    @State private var error: String?

    nonisolated static func read(_ url: URL) throws -> LedgerExportImporter.Parsed {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordinated: Data?
        var failure: Error?
        var coordinatorError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { readable in
            do { coordinated = try Data(contentsOf: readable) } catch { failure = error }
        }
        if let failure { throw failure }
        if let coordinatorError { throw coordinatorError }
        return try LedgerExportImporter.parse(rows: try XLSXReader.firstSheetRows(of: coordinated ?? Data()))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    SetupCard {
                        SetupRowLabel(icon: "doc", title: url.lastPathComponent) { EmptyView() }
                    }
                    if let result {
                        SetupCard {
                            row(tr("Added"), result.inserted)
                            SetupDivider(inset: 18)
                            row(tr("Updated"), result.updated)
                            SetupDivider(inset: 18)
                            row(tr("Already there"), result.skipped)
                            SetupDivider(inset: 18)
                            row(tr("New accounts"), result.accountsCreated)
                        }
                        SetupNote(text: tr("Imported."))
                    } else if let preview {
                        SetupCard {
                            row(tr("To add"), preview.inserted)
                            SetupDivider(inset: 18)
                            row(tr("To update"), preview.updated)
                            SetupDivider(inset: 18)
                            row(tr("Already there"), preview.skipped)
                            SetupDivider(inset: 18)
                            row(tr("New accounts"), preview.accountsCreated)
                            if preview.rejected > 0 {
                                SetupDivider(inset: 18)
                                row(tr("Unreadable rows"), preview.rejected)
                            }
                            if preview.notInFile > 0 {
                                SetupDivider(inset: 18)
                                row(tr("Not in this file"), preview.notInFile)
                            }
                        }
                    } else if error == nil {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    }
                    if let error {
                        SetupNote(text: error, color: DS.warning)
                    }
                }
                .padding(.horizontal, DS.phoneMargin)
                .padding(.bottom, 28)
            }
            .background(DS.page)
            .phoneHeader {
                PhoneHeader(title: tr("Import Data")) {
                    if result == nil { Button(tr("Cancel")) { dismiss() } }
                } trailing: {
                    if result != nil {
                        Button(tr("Done")) { dismiss() }.fontWeight(.semibold)
                    } else {
                        Button(tr("Import")) { commit() }
                            .fontWeight(.semibold)
                            .disabled(preview == nil || (preview?.inserted ?? 0) + (preview?.updated ?? 0) == 0)
                    }
                }
            }
        }
        .task { await load() }
    }

    private func row(_ title: String, _ count: Int) -> some View {
        SetupRowLabel(title: title) {
            Text("\(count)").font(.system(size: 17).monospacedDigit()).foregroundStyle(DS.textSecondary)
        }
    }

    private func load() async {
        let targetURL = url
        do {
            let parsed = try await Task.detached(priority: .userInitiated) { try Self.read(targetURL) }.value
            self.parsed = parsed
            preview = try LedgerExportImporter.preview(parsed, in: context)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func commit() {
        guard let parsed else { return }
        do {
            result = try LedgerExportImporter.commit(parsed, fileName: url.lastPathComponent, into: context)
            Haptics.success()
            let container = context.container
            Task { _ = await EntryStats.refresh(container) }
        } catch {
            context.rollback()
            self.error = error.localizedDescription
        }
    }
}

struct ExportDataView: View {
    @Environment(AppState.self) private var app
    @Query private var transactions: [Transaction]
    @State private var onlyPeriod = false
    @State private var file: URL?
    @State private var error: String?

    private var selected: [Transaction] {
        let period = app.cashPeriod
        return transactions.filter { LedgerExportWriter.isExportable($0) && (!onlyPeriod || period.contains($0.date)) }
    }

    var body: some View {
        let count = selected.count
        SetupPage(title: tr("Export Data")) {
            SetupCard {
                SetupChoice(title: tr("All records"), selected: !onlyPeriod) { choose(false) }
                SetupDivider(inset: 18)
                SetupChoice(title: app.cashPeriod.title, selected: onlyPeriod) { choose(true) }
            }
            SetupNote(text: trf("%d records", count))
            SetupCard {
                if let file {
                    ShareLink(item: file) {
                        SetupRowLabel(icon: "square.and.arrow.up", title: tr("Share file")) {
                            Text(file.lastPathComponent).font(DS.caption).foregroundStyle(DS.textTertiary).lineLimit(1)
                        }
                    }
                    .buttonStyle(RowPressButtonStyle())
                } else {
                    Button {
                        Haptics.light()
                        export()
                    } label: {
                        SetupRowLabel(icon: "doc.badge.arrow.up", title: tr("Create export file")) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(DS.textTertiary)
                        }
                    }
                    .buttonStyle(RowPressButtonStyle())
                    .disabled(count == 0)
                    .opacity(count == 0 ? 0.45 : 1)
                }
            }
            if let error {
                SetupNote(text: error, color: DS.warning)
            }
        }
    }

    private func choose(_ period: Bool) {
        onlyPeriod = period
        file = nil
    }

    private func export() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(LedgerExportWriter.fileName())
        do {
            try LedgerExportWriter.workbook(for: selected).write(to: url, options: .atomic)
            file = url
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AppearanceSettingsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        SetupPage(title: tr("Appearance")) {
            SetupChoices(options: AppAppearance.allCases, selection: app.appearance, title: \.title) { app.appearance = $0 }
        }
    }
}

struct CurrencySettingsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        SetupPage(title: tr("Currency")) {
            SetupChoices(options: AppState.baseCurrencies, selection: app.baseCurrency,
                         title: { "\(Fmt.symbol(for: $0)) \($0)" }) { app.baseCurrency = $0 }
        }
    }
}

struct LanguageSettingsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        SetupPage(title: tr("Language")) {
            SetupChoices(options: AppLanguage.allCases, selection: app.language, title: \.displayName) { app.language = $0 }
        }
    }
}

struct DefaultAccountView: View {
    @Environment(AppState.self) private var app
    @Query(sort: \Account.createdAt) private var allAccounts: [Account]
    let kind: TransactionKind

    private var accounts: [Account] {
        allAccounts.filter { $0.isLedgerAccount && !$0.isArchived }
    }

    private var selection: UUID? {
        kind == .income ? app.defaultIncomeAccountID : app.defaultExpenseAccountID
    }

    var body: some View {
        SetupPage(title: kind == .income ? tr("Default income account") : tr("Default expense account")) {
            SetupCard {
                SetupChoice(title: tr("Last used"), selected: selection == nil) {
                    if kind == .income { app.defaultIncomeAccountID = nil } else { app.defaultExpenseAccountID = nil }
                }
                ForEach(accounts) { account in
                    SetupDivider(inset: 56)
                    Button {
                        Haptics.selection()
                        if kind == .income { app.defaultIncomeAccountID = account.id }
                        else { app.defaultExpenseAccountID = account.id }
                    } label: {
                        HStack(spacing: 12) {
                            AccountIcon(account: account, size: 28)
                            Text(account.name)
                                .font(.system(size: 15.5).monospacedDigit())
                                .foregroundStyle(DS.textPrimary)
                            Spacer(minLength: 8)
                            if selection == account.id {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(DS.accentText)
                            }
                        }
                        .frame(minHeight: 52)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPressButtonStyle())
                }
            }
        }
    }
}
