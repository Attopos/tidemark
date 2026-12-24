import SwiftUI
import SwiftData

@MainActor
@Observable
final class ModelFeed<Model: PersistentModel> {
    private var version = 0
    @ObservationIgnored private let sort: [SortDescriptor<Model>]
    @ObservationIgnored private var cache: [Model]?
    @ObservationIgnored private var stale = false
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored var isVisible: () -> Bool = { true }

    init(sort: [SortDescriptor<Model>] = []) { self.sort = sort }

    func rows(_ context: ModelContext) -> [Model] {
        _ = version
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil,
                                                              queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.changed() }
            }
        }
        if stale && isVisible() {
            stale = false
            cache = nil
        }
        if cache == nil { cache = (try? context.fetch(FetchDescriptor<Model>(sortBy: sort))) ?? [] }
        guard let cache else { return [] }
        return stale ? cache.filter { !$0.isDeleted && $0.modelContext != nil } : cache
    }

    var stamp: Int { version }
    var isStale: Bool { stale }

    func becameVisible() {
        if stale { refresh() }
    }

    private func changed() {
        if isVisible() { refresh() } else { stale = true }
    }

    private func refresh() {
        stale = false
        cache = nil
        version += 1
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}

@MainActor
final class LedgerFeeds {
    let records = ModelFeed<Transaction>(sort: [SortDescriptor(\.date, order: .reverse)])
    let accounts = ModelFeed<Account>(sort: [SortDescriptor(\.createdAt)])
    let rates = ModelFeed<CurrencyRate>()
    private weak var app: AppState?
    private var section: AppSection?
    private var memoKey: AnyHashable?
    private var memoValue: Any?

    func derived<Key: Hashable, Value>(_ key: Key, _ make: () -> Value) -> Value {
        if records.isStale || accounts.isStale || rates.isStale {
            memoKey = nil
            memoValue = nil
        }
        let full = AnyHashable([AnyHashable(records.stamp), AnyHashable(accounts.stamp), AnyHashable(rates.stamp),
                                AnyHashable(key)])
        if memoKey == full, let value = memoValue as? Value { return value }
        let value = make()
        memoKey = full
        memoValue = value
        return value
    }

    func bind(_ app: AppState, _ section: AppSection) {
        guard self.app == nil else { return }
        self.app = app
        self.section = section
        let visible: () -> Bool = { [weak self] in self?.app.map { $0.section == section } ?? true }
        records.isVisible = visible
        accounts.isVisible = visible
        rates.isVisible = visible
        track()
    }

    private func track() {
        withObservationTracking { _ = app?.section } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.app?.section == self.section {
                    self.records.becameVisible()
                    self.accounts.becameVisible()
                    self.rates.becameVisible()
                }
                self.track()
            }
        }
    }
}

extension View {
    func ledgerFeeds(_ feeds: LedgerFeeds, app: AppState, section: AppSection) -> some View {
        onAppear { feeds.bind(app, section) }
    }
}
