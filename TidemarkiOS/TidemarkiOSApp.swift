import SwiftUI
import SwiftData
import Combine

@main
struct TidemarkiOSApp: App {
    @State private var appState = AppState()
    @State private var appLock = AppLock()
    @UIApplicationDelegateAdaptor(SyncPushDelegate.self) private var pushDelegate
    private let container: ModelContainer
    private let storageError: String?
    private let sync: CloudSync?

    init() {
        do {
            container = try TidemarkSchema.makeContainer()
            storageError = nil
            sync = CloudSync(container: container)
        } catch {
            sync = nil
            container = (try? TidemarkSchema.makeContainer(inMemory: true))
                ?? { fatalError("SwiftData container could not be created: \(error)") }()
            storageError = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            PhoneRootView(storageError: storageError)
                .fontDesign(.rounded)
                .monospacedDigit()
                .environment(appState)
                .environment(appLock)
                .environment(sync)
                .task {
                    if sync != nil { CategorySymbolMigration.runIfNeeded(container.mainContext) }
                    sync?.start()
                }
        }
        .modelContainer(container)
    }
}

struct PhoneRootView: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    let storageError: String?
    @State private var sharedFile: ImportFile?

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.section) {
            StableTab { PhoneLedgerView() }.equatable()
                .tabItem { Label(tr("Ledger"), systemImage: AppSection.ledger.icon) }
                .tag(AppSection.ledger)
            StableTab { AccountsView() }.equatable()
                .tabItem { Label(tr("Assets"), systemImage: AppSection.accounts.icon) }
                .tag(AppSection.accounts)
            StableTab { PhonePortfolioView() }.equatable()
                .tabItem { Label(tr("Portfolio"), systemImage: AppSection.portfolio.icon) }
                .tag(AppSection.portfolio)
            StableTab { PhoneAnalysisView() }.equatable()
                .tabItem { Label(tr("Analysis"), systemImage: AppSection.analysis.icon) }
                .tag(AppSection.analysis)
            StableTab { PhoneSettingsView(storageError: storageError) }.equatable()
                .tabItem { Label(tr("Settings"), systemImage: AppSection.settings.icon) }
                .tag(AppSection.settings)
        }
        .preferredColorScheme(app.appearance.colorScheme)
        .tint(DS.accentText)
        .scrollIndicators(.hidden)
        .id(app.language.rawValue)
        .environment(\.locale, app.language.locale)
        .environment(\.amountsHidden, app.amountsHidden)
        .onChange(of: app.section) { _, _ in Haptics.selection() }
        .sheet(item: $sharedFile) { LedgerImportReview(url: $0.url) }
        .onOpenURL { url in
            if url.pathExtension.lowercased() == "xlsx" { sharedFile = ImportFile(url: url) }
        }
        .fullScreenCover(isPresented: $app.ocrImportPresented) {
            ScreenshotImportFlow()
                .tint(DS.accentText)
                .scrollIndicators(.hidden)
        }
        .task {
            CurrencyService.ensureSeeds(in: context)
            PresetScheduler.run(in: context)
            app.backUp(context)
            while !Task.isCancelled {
                await CurrencyService.refreshUSDIfStale(in: context)
                try? await Task.sleep(for: .seconds(3600))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)
            .debounce(for: .seconds(2), scheduler: RunLoop.main)) { _ in
            app.backUp(context)
        }
        .onChange(of: scenePhase) { _, phase in
            lock.sceneChanged(to: phase)
            if phase == .active { PresetScheduler.run(in: context) }
        }
        .overlay(alignment: .top) {
            if let storageError {
                IssueBanner(issue: DataQualityIssue(severity: .warning,
                                                    icon: "externaldrive.badge.exclamationmark",
                                                    message: storageError))
                    .padding(.horizontal, DS.phoneMargin)
                    .padding(.top, 8)
            }
        }
        .overlay {
            if lock.locked {
                LockScreenView()
                    .transition(.opacity)
            } else if lock.enabled && !lock.authenticating && scenePhase != .active {
                PrivacyCover()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: lock.locked)
        .animation(.easeInOut(duration: 0.15), value: scenePhase)
        .task { await lock.unlock() }
        .task { _ = await EntryStats.refresh(context.container) }
        #if DEBUG
        .task { if PerfProbe.isOn { await PerfProbe().run(app: app) } }
        .task { if PerfProbe.entryOn { await PerfProbe().runEntry(app: app, context: context) } }
        .task { if PerfProbe.shotsOn { await PerfProbe().shoot(app: app) } }
        .task { if PerfProbe.importTestOn { await PerfProbe().importTest(store: context) } }
        #endif
    }
}

struct StableTab<Content: View>: View, Equatable {
    @ViewBuilder let content: () -> Content

    static func == (lhs: StableTab, rhs: StableTab) -> Bool { true }

    var body: some View { content() }
}
