import XCTest
import SwiftData
@testable import Tidemark

@MainActor
final class AlipayCommitTests: XCTestCase {
    private func makeContext() throws -> ModelContext {
        let container = try TidemarkSchema.makeContainer(inMemory: true)
        return ModelContext(container)
    }

    private func editable(name: String, code: String = "", value: String,
                          matched: Holding? = nil) -> ScreenshotImportSession.EditableHolding {
        ScreenshotImportSession.EditableHolding(
            name: name, code: code, marketValue: value, profit: "", returnRatePercent: "",
            quantity: "", unitNAV: "", costBasis: "", flaggedFields: [], sourceBox: .zero,
            matchedHoldingID: matched?.id, matchedLabel: matched.map { $0.asset?.name ?? "" })
    }

    func testCommitCreatesHoldingAndBalance() throws {
        let context = try makeContext()
        let session = ScreenshotImportSession(images: [])
        session.holdings = [editable(name: "易方达蓝筹精选混合", code: "005827", value: "12,345.67")]
        session.commit(into: context)

        let holdings = try context.fetch(FetchDescriptor<Holding>())
        XCTAssertEqual(holdings.count, 1)
        XCTAssertEqual(holdings.first?.asset?.name, "易方达蓝筹精选混合")
        XCTAssertEqual(holdings.first?.asset?.symbol, "005827")
        XCTAssertEqual(holdings.first?.account?.name, ScreenshotImportSession.defaultAccountName)
        let snapshots = try context.fetch(FetchDescriptor<HoldingSnapshot>())
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertEqual(snapshots.first?.marketValue, Decimal(string: "12345.67"))
    }

    func testCommitUpdatesMatchedHoldingInsteadOfDuplicating() throws {
        let context = try makeContext()

        let first = ScreenshotImportSession(images: [])
        first.valuationDate = Date(timeIntervalSinceNow: -3 * 86_400)
        first.holdings = [editable(name: "易方达蓝筹精选混合", code: "005827", value: "10000")]
        first.commit(into: context)

        let existing = try context.fetch(FetchDescriptor<Holding>())
        XCTAssertEqual(existing.count, 1)
        let draft = HoldingDraft(name: "易方达蓝筹精选混合", code: "005827", nameConfidence: 1,
                                 marketValue: OCRField(value: 11000, confidence: 1, needsReview: false, sourceText: ""),
                                 box: .zero)
        let match = ScreenshotImportSession.match(draft: draft, in: existing)
        XCTAssertNotNil(match, "re-scan of the same fund must match the existing holding")

        let second = ScreenshotImportSession(images: [])
        second.holdings = [editable(name: "易方达蓝筹精选混合", code: "005827", value: "11,000.00", matched: match)]
        second.commit(into: context)

        let holdings = try context.fetch(FetchDescriptor<Holding>())
        XCTAssertEqual(holdings.count, 1, "matched fund must update, not duplicate")
        let snapshots = try context.fetch(FetchDescriptor<HoldingSnapshot>())
        XCTAssertEqual(snapshots.count, 2, "each valuation day keeps its own snapshot")
        let latest = holdings.first?.snapshots.max(by: { $0.date < $1.date })
        XCTAssertEqual(latest?.marketValue, 11000)
    }

    func testSameDayRecommitUpdatesSnapshotInPlace() throws {
        let context = try makeContext()
        let day = Date()

        let first = ScreenshotImportSession(images: [])
        first.valuationDate = day
        first.holdings = [editable(name: "博时信用债纯债A", code: "050027", value: "5000")]
        first.commit(into: context)

        let existing = try context.fetch(FetchDescriptor<Holding>())
        let second = ScreenshotImportSession(images: [])
        second.valuationDate = day
        second.holdings = [editable(name: "博时信用债纯债A", code: "050027", value: "5200", matched: existing.first)]
        second.commit(into: context)

        let snapshots = try context.fetch(FetchDescriptor<HoldingSnapshot>())
        XCTAssertEqual(snapshots.count, 1, "same holding + same day → snapshot updated in place")
        XCTAssertEqual(snapshots.first?.marketValue, 5200)
    }

    func testNameMatchWithoutCodeStillUpdates() throws {
        let context = try makeContext()

        let first = ScreenshotImportSession(images: [])
        first.valuationDate = Date(timeIntervalSinceNow: -86_400)
        first.holdings = [editable(name: "天弘余额宝货币", value: "888.88")]
        first.commit(into: context)

        let existing = try context.fetch(FetchDescriptor<Holding>())
        let draft = HoldingDraft(name: "天弘余额宝货币", code: nil, nameConfidence: 1,
                                 marketValue: OCRField(value: 900, confidence: 1, needsReview: false, sourceText: ""),
                                 box: .zero)
        let match = ScreenshotImportSession.match(draft: draft, in: existing)
        XCTAssertNotNil(match)

        let second = ScreenshotImportSession(images: [])
        second.holdings = [editable(name: "天弘余额宝货币", value: "900", matched: match)]
        second.commit(into: context)

        XCTAssertEqual(try context.fetch(FetchDescriptor<Holding>()).count, 1)
    }
}

@MainActor
final class RenameTests: XCTestCase {
    func testCustomNameDoesNotBreakImportMatching() throws {
        let container = try TidemarkSchema.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let asset = Asset(name: "某某标普500指数(QDII)A", symbol: "", assetClass: .equity)
        context.insert(asset)
        let holding = Holding(asset: asset, account: nil, source: .manual)
        context.insert(holding)
        asset.customName = "标普 500"
        try context.save()

        XCTAssertEqual(asset.displayName, "标普 500")
        let draft = HoldingDraft(name: "某某标普500指数(QDII)A", code: nil, nameConfidence: 1, box: .zero)
        XCTAssertEqual(ScreenshotImportSession.match(draft: draft, in: [holding])?.id, holding.id,
                       "re-import matches on the recognized name, not the custom one")
        asset.customName = "  "
        XCTAssertEqual(asset.displayName, "某某标普500指数(QDII)A")
    }

    func testCreationLockBlocksNewHoldingsAndUpdatesMatchedOnly() throws {
        let container = try TidemarkSchema.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let asset = Asset(name: "富国上海金ETF联接C", symbol: "009505", assetClass: .equity, currencyCode: "CNY")
        context.insert(asset)
        let holding = Holding(asset: nil, account: nil, quantity: Decimal(string: "1000"), source: .manual)
        context.insert(holding)
        holding.asset = asset
        try context.save()

        let session = ScreenshotImportSession(images: [], creationLocked: true)
        session.holdings = [
            ScreenshotImportSession.EditableHolding(
                include: true, name: "富国上海金ETF联接C", code: "009505",
                marketValue: "", profit: "", returnRatePercent: "",
                quantity: "", unitNAV: "5.25", costBasis: "",
                flaggedFields: [], sourceBox: .zero,
                matchedHoldingID: holding.id, matchedLabel: "富国上海金ETF联接C"
            ),
            ScreenshotImportSession.EditableHolding(
                include: true, name: "陌生未添加基金A", code: "999999",
                marketValue: "8888", profit: "", returnRatePercent: "",
                quantity: "", unitNAV: "", costBasis: "",
                flaggedFields: [], sourceBox: .zero,
                matchedHoldingID: nil, matchedLabel: nil
            )
        ]
        session.commit(into: context)

        let allHoldings = try context.fetch(FetchDescriptor<Holding>())
        XCTAssertEqual(allHoldings.count, 1, "creationLocked must never create new holdings from screenshots")
        let snapshots = try context.fetch(FetchDescriptor<HoldingSnapshot>())
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertEqual(snapshots.first?.marketValue, 5250, "unitNAV * existing quantity computes updated marketValue")
        XCTAssertEqual(snapshots.first?.unitNAV, Decimal(string: "5.25"))
    }

    func testEllipsisAndCustomNameMatchExistingHolding() throws {
        let container = try TidemarkSchema.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let asset = Asset(name: "华安三菱日联日经225ETF联接(QDII)A", symbol: "", assetClass: .equity)
        asset.customName = "日经225基金"
        context.insert(asset)
        let holding = Holding(asset: nil, account: nil, source: .manual)
        context.insert(holding)
        holding.asset = asset
        try context.save()

        let truncated = HoldingDraft(name: "华安三菱日联日经225ETF联...", code: nil, nameConfidence: 1, box: .zero)
        XCTAssertEqual(ScreenshotImportSession.match(draft: truncated, in: [holding])?.id, holding.id)

        let byCustom = HoldingDraft(name: "日经225基金", code: nil, nameConfidence: 1, box: .zero)
        XCTAssertEqual(ScreenshotImportSession.match(draft: byCustom, in: [holding])?.id, holding.id)
    }

    func testFuzzyMatchNeverCrossesIndexNumberOrShareClass() throws {
        let container = try TidemarkSchema.makeContainer(inMemory: true)
        let context = ModelContext(container)
        func make(_ name: String) -> Holding {
            let asset = Asset(name: name, symbol: "", assetClass: .equity)
            context.insert(asset)
            let holding = Holding(asset: nil, account: nil, source: .manual)
            context.insert(holding)
            holding.asset = asset
            return holding
        }
        let hs300 = make("天弘沪深300ETF联接A")
        let qdiiC = make("博时标普500ETF联接(QDII)C")
        try context.save()

        let hs500 = HoldingDraft(name: "天弘沪深500ETF联接A", code: nil, nameConfidence: 1, box: .zero)
        XCTAssertNil(ScreenshotImportSession.match(draft: hs500, in: [hs300, qdiiC]))

        let qdiiA = HoldingDraft(name: "博时标普500ETF联接(QDII)A", code: nil, nameConfidence: 1, box: .zero)
        XCTAssertNil(ScreenshotImportSession.match(draft: qdiiA, in: [hs300, qdiiC]))

        let typo = HoldingDraft(name: "天弘沪探300ETF联接A", code: nil, nameConfidence: 1, box: .zero)
        XCTAssertEqual(ScreenshotImportSession.match(draft: typo, in: [hs300, qdiiC])?.id, hs300.id)
    }

    func testLinkingTakesHoldingFromOtherRow() throws {
        let container = try TidemarkSchema.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let asset = Asset(name: "富国上海金ETF联接C", symbol: "009505", assetClass: .equity)
        context.insert(asset)
        let holding = Holding(asset: nil, account: nil, source: .manual)
        context.insert(holding)
        holding.asset = asset
        try context.save()

        let session = ScreenshotImportSession(images: [], creationLocked: true)
        func row(_ name: String, matched: UUID?) -> ScreenshotImportSession.EditableHolding {
            ScreenshotImportSession.EditableHolding(
                include: matched != nil, name: name, code: "",
                marketValue: "100", profit: "", returnRatePercent: "",
                quantity: "", unitNAV: "", costBasis: "",
                flaggedFields: [], sourceBox: .zero,
                matchedHoldingID: matched, matchedLabel: matched == nil ? nil : name
            )
        }
        session.holdings = [row("富国上海金ETF联接C", matched: holding.id), row("别的行", matched: nil)]
        session.linkHolding(session.holdings[1].id, to: holding)
        XCTAssertNil(session.holdings[0].matchedHoldingID)
        XCTAssertFalse(session.holdings[0].include)
        XCTAssertEqual(session.holdings[1].matchedHoldingID, holding.id)
        XCTAssertEqual(session.matchedHoldingIDs, [holding.id])
    }
}
