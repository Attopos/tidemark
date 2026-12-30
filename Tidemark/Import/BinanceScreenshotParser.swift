import Foundation
import CoreGraphics

enum ScreenshotPlatform: String, CaseIterable {
    case alipay
    case binance

    var displayName: String {
        switch self {
        case .alipay: return tr("Alipay")
        case .binance: return "Binance"
        }
    }

    var accountName: String {
        switch self {
        case .alipay: return "Alipay Funds"
        case .binance: return "Binance"
        }
    }

    var accountKind: AccountKind {
        switch self {
        case .alipay: return .investment
        case .binance: return .crypto
        }
    }

    var currencyCode: String {
        switch self {
        case .alipay: return "CNY"
        case .binance: return "USD"
        }
    }

    var source: DataSource {
        switch self {
        case .alipay: return .alipayOCR
        case .binance: return .binance
        }
    }
}

struct KnownHoldingTarget: Sendable {
    let id: UUID
    let name: String
    let customName: String?
    let symbol: String
    let currencyCode: String
    let accountKind: AccountKind
    let isActive: Bool
    let quantity: Decimal?
    let lastMarketValue: Decimal?
    let lastUnitNAV: Decimal?
}

enum ScreenshotParser {
    static func parse(lines: [RecognizedLine], targets: [KnownHoldingTarget] = []) -> ScreenshotParseOutput {
        let binance = BinanceScreenshotParser.parse(lines: lines, targets: targets)
        let alipay = AlipayScreenshotParser.parse(lines: lines, targets: targets)
        var chosen: ScreenshotParseOutput
        if binance.drafts.count > alipay.drafts.count {
            chosen = binance
        } else if !binance.drafts.isEmpty, binance.drafts.count == alipay.drafts.count,
                  BinanceScreenshotParser.hasBinanceMarkers(lines) {
            chosen = binance
        } else {
            chosen = alipay
        }
        if !targets.isEmpty {
            let extra = TargetGuidedParser.extractMissingTargets(lines: lines, targets: targets, existingDrafts: chosen.drafts)
            if !extra.isEmpty {
                chosen.drafts.append(contentsOf: extra)
            }
        }
        return chosen
    }
}

enum TargetGuidedParser {
    static func extractMissingTargets(lines: [RecognizedLine], targets: [KnownHoldingTarget],
                                      existingDrafts: [HoldingDraft]) -> [HoldingDraft] {
        let activeTargets = targets.filter(\.isActive)
        guard !activeTargets.isEmpty else { return [] }
        let rows = AlipayScreenshotParser.groupRows(lines)
        guard !rows.isEmpty else { return [] }

        let alreadyMatched: Set<UUID> = Set(activeTargets.compactMap { target in
            let hit = existingDrafts.contains { draft in
                if !target.symbol.isEmpty, let c = draft.code, !c.isEmpty,
                   c.caseInsensitiveCompare(target.symbol) == .orderedSame {
                    return true
                }
                let dn = ScreenshotImportSession.normalizeName(draft.name)
                guard !dn.isEmpty else { return false }
                let n1 = ScreenshotImportSession.normalizeName(target.name)
                let n2 = target.customName.map(ScreenshotImportSession.normalizeName) ?? ""
                return dn == n1 || (!n2.isEmpty && dn == n2)
            }
            return hit ? target.id : nil
        })

        let remaining = activeTargets.filter { !alreadyMatched.contains($0.id) }
        guard !remaining.isEmpty else { return [] }

        var anchorHits: [(rowIndex: Int, line: RecognizedLine, target: KnownHoldingTarget)] = []
        var claimedTargets = Set<UUID>()
        for (rowIndex, row) in rows.enumerated() {
            for line in row where line.box.minX < 0.55 {
                let candidateTexts = [line.text] + line.alternatives
                for target in remaining where !claimedTargets.contains(target.id) {
                    if candidateTexts.contains(where: { matchesTarget(text: $0, target: target) }) {
                        anchorHits.append((rowIndex, line, target))
                        claimedTargets.insert(target.id)
                        break
                    }
                }
            }
        }

        guard !anchorHits.isEmpty else { return [] }
        let hasPriceHeader = lines.contains {
            let t = $0.text.lowercased()
            return t.contains("最新价") || t.contains("现价") || t.contains("last price") || t.contains("unit nav")
        }

        var results: [HoldingDraft] = []
        for (idx, hit) in anchorHits.enumerated() {
            let nextRowIndex = idx + 1 < anchorHits.count ? anchorHits[idx + 1].rowIndex : min(rows.count, hit.rowIndex + 3)
            let bandRows = rows[hit.rowIndex..<max(hit.rowIndex + 1, min(rows.count, min(nextRowIndex, hit.rowIndex + 3)))]
            let bandLines = bandRows.flatMap { $0 }.filter { $0.id != hit.line.id }

            var unsignedNums: [(Decimal, RecognizedLine)] = []
            var signedNums: [(Decimal, RecognizedLine)] = []
            var percents: [(Decimal, RecognizedLine)] = []

            for line in bandLines where line.box.maxX > hit.line.box.minX + 0.05 {
                let norm = AlipayScreenshotParser.normalize(line.text)
                if let code = AlipayScreenshotParser.extractFundCode(norm),
                   norm.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression) == code {
                    continue
                }
                let cleaned = norm
                    .replacingOccurrences(of: "USDT", with: "", options: .caseInsensitive)
                    .replacingOccurrences(of: "USD", with: "", options: .caseInsensitive)
                    .replacingOccurrences(of: "≈", with: "")
                    .replacingOccurrences(of: "~", with: "")
                guard let parsed = AlipayScreenshotParser.extractNumber(BinanceScreenshotParser.digitsRepaired(cleaned)) else {
                    continue
                }
                if parsed.isPercent {
                    percents.append((parsed.value, line))
                } else if cleaned.contains("+") || cleaned.contains("-") || cleaned.contains("−") {
                    signedNums.append((parsed.value, line))
                } else if parsed.value > 0 {
                    unsignedNums.append((parsed.value, line))
                }
            }

            guard !unsignedNums.isEmpty else { continue }
            let platform: ScreenshotPlatform = hit.target.currencyCode.uppercased() == "USD" || hit.target.accountKind == .crypto ? .binance : .alipay

            var marketValueField: OCRField?
            var navField: OCRField?
            var qtyField: OCRField?

            if let knownQty = hit.target.quantity, knownQty > 0, unsignedNums.count >= 2 {
                outer: for i in 0..<unsignedNums.count {
                    for j in 0..<unsignedNums.count where i != j {
                        let p = unsignedNums[i].0
                        let v = unsignedNums[j].0
                        if BinanceScreenshotParser.agrees(knownQty * p, v) {
                            navField = OCRField(value: p, confidence: 1, needsReview: false, sourceText: unsignedNums[i].1.text)
                            marketValueField = OCRField(value: v, confidence: 1, needsReview: false, sourceText: unsignedNums[j].1.text)
                            break outer
                        }
                    }
                }
            }

            if marketValueField == nil && unsignedNums.count >= 3 {
                outer: for i in 0..<unsignedNums.count {
                    for j in 0..<unsignedNums.count where j != i {
                        for k in 0..<unsignedNums.count where k != i && k != j {
                            let q = unsignedNums[i].0, p = unsignedNums[j].0, v = unsignedNums[k].0
                            if BinanceScreenshotParser.agrees(q * p, v) {
                                qtyField = OCRField(value: q, confidence: 1, needsReview: false, sourceText: unsignedNums[i].1.text)
                                navField = OCRField(value: p, confidence: 1, needsReview: false, sourceText: unsignedNums[j].1.text)
                                marketValueField = OCRField(value: v, confidence: 1, needsReview: false, sourceText: unsignedNums[k].1.text)
                                break outer
                            }
                        }
                    }
                }
            }

            if marketValueField == nil && navField == nil {
                let primary = unsignedNums.max { $0.1.box.maxX < $1.1.box.maxX } ?? unsignedNums[0]
                if let knownQty = hit.target.quantity, knownQty > 0,
                   hasPriceHeader || looksLikeUnitPrice(primary.0, quantity: knownQty, target: hit.target) {
                    navField = OCRField(value: primary.0, confidence: primary.1.confidence,
                                        needsReview: primary.1.confidence < 0.6, sourceText: primary.1.text)
                    marketValueField = OCRField(value: (knownQty * primary.0).rounded(2),
                                                confidence: primary.1.confidence,
                                                needsReview: primary.1.confidence < 0.6, sourceText: primary.1.text)
                } else {
                    marketValueField = OCRField(value: primary.0, confidence: primary.1.confidence,
                                                needsReview: primary.1.confidence < 0.6, sourceText: primary.1.text)
                }
            }

            var box = hit.line.box
            for item in unsignedNums { box = box.union(item.1.box) }
            let profitPair = signedNums.last
            let ratePair = percents.last

            var draft = HoldingDraft(
                name: hit.target.customName ?? hit.target.name,
                code: hit.target.symbol.isEmpty ? nil : hit.target.symbol,
                nameConfidence: hit.line.confidence,
                marketValue: marketValueField,
                profit: profitPair.map { OCRField(value: $0.0, confidence: $0.1.confidence, needsReview: $0.1.confidence < 0.6, sourceText: $0.1.text) },
                returnRatePercent: ratePair.map { OCRField(value: $0.0, confidence: $0.1.confidence, needsReview: $0.1.confidence < 0.6, sourceText: $0.1.text) },
                dayProfit: nil,
                quantity: qtyField,
                unitNAV: navField,
                costBasis: nil,
                box: box,
                platform: platform,
                matchedTargetID: hit.target.id
            )
            draft.excludedAsCash = BinanceScreenshotParser.cashTickers.contains(hit.target.symbol.uppercased())
            if draft.hasAnyValue { results.append(draft) }
        }
        return results
    }

    private static func matchesTarget(text: String, target: KnownHoldingTarget) -> Bool {
        let normText = AlipayScreenshotParser.normalize(text)
        if !target.symbol.isEmpty && target.symbol.count >= 2 {
            let sym = NSRegularExpression.escapedPattern(for: target.symbol)
            let pattern = target.symbol.allSatisfy(\.isASCII) ? "(?<![A-Za-z0-9])\(sym)(?![A-Za-z0-9])" : sym
            if normText.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return true
            }
        }
        let cleanedLine = ScreenshotImportSession.normalizeName(AlipayScreenshotParser.stripBadgeSuffixes(normText))
        guard cleanedLine.count >= 2 else { return false }
        for rawName in [target.name, target.customName].compactMap({ $0 }) {
            let targetNorm = ScreenshotImportSession.normalizeName(rawName)
            guard !targetNorm.isEmpty else { continue }
            if cleanedLine == targetNorm { return true }
            if (normText.contains("...") || normText.contains("…")),
               cleanedLine.count >= 5, targetNorm.hasPrefix(cleanedLine),
               ScreenshotImportSession.shareClassesCompatible(cleanedLine, targetNorm, truncated: true) {
                return true
            }
        }
        return false
    }

    private static func looksLikeUnitPrice(_ candidate: Decimal, quantity: Decimal, target: KnownHoldingTarget) -> Bool {
        guard quantity != 1 else { return false }
        if let lastNAV = target.lastUnitNAV, lastNAV > 0 {
            let ratio = (candidate / lastNAV).doubleValue
            if ratio > 0.4 && ratio < 2.5 {
                if let lastMV = target.lastMarketValue, lastMV > 0 {
                    let mvRatio = (candidate / lastMV).doubleValue
                    if mvRatio > 0.65 && mvRatio < 1.5 { return false }
                }
                return true
            }
        }
        return false
    }
}

enum BinanceScreenshotParser {
    static let cashTickers: Set<String> = ["USDT", "USDC"]

    static let markers = ["est. total value", "my assets", "asset view", "account view",
                          "floating pnl", "small amount exchange", "binance", "币安", "资产总估值"]

    static func hasBinanceMarkers(_ lines: [RecognizedLine]) -> Bool {
        lines.contains { line in
            let t = line.text.lowercased()
            return markers.contains { t.contains($0) }
        }
    }

    private static func normalized(_ text: String) -> String {
        AlipayScreenshotParser.normalize(text)
    }

    static func isDollar(_ text: String) -> Bool {
        let t = normalized(text)
        if t.contains("$") { return true }
        return t.range(of: #"^[-+]?\s*[S]\d[\d,]*\.\d{2}$"#, options: .regularExpression) != nil
    }

    static func isSignedDollar(_ text: String) -> Bool {
        let t = normalized(text).replacingOccurrences(of: "−", with: "-")
        guard isDollar(t) else { return false }
        return t.range(of: #"^[-+]\s*[\$S]"#, options: .regularExpression) != nil
    }

    static func digitsRepaired(_ text: String) -> String {
        let t = normalized(text).replacingOccurrences(of: " ", with: "")
        let mapped = String(t.map { "Oo".contains($0) ? "0" : "lI".contains($0) ? "1" : $0 })
        return t.filter(\.isNumber).count >= max(3, t.count - 2) ? mapped : t
    }

    static func isBareQuantity(_ text: String) -> Bool {
        digitsRepaired(text).range(of: #"^\d[\d,]*(\.\d+)?$"#, options: .regularExpression) != nil
    }

    static func cleanLabel(_ text: String) -> String {
        let kept = normalized(text).unicodeScalars.filter { scalar in
            (scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || " &.-,'".unicodeScalars.contains(scalar)))
                || (0x4E00...0x9FFF).contains(scalar.value)
        }
        return String(String.UnicodeScalarView(kept))
            .trimmingCharacters(in: CharacterSet(charactersIn: " .-,'&"))
    }

    private static func isLabel(_ text: String) -> Bool {
        let clean = cleanLabel(text)
        let meaningful = clean.unicodeScalars.filter {
            ($0.isASCII && CharacterSet.letters.contains($0)) || (0x4E00...0x9FFF).contains($0.value)
        }
        return meaningful.count >= 2 && !isDollar(text) && !isBareQuantity(text)
    }

    private static func ticker(from text: String) -> String {
        let clean = cleanLabel(text)
        let first = clean.split(separator: " ").first.map(String.init) ?? clean
        return first.allSatisfy(\.isASCII) ? first.uppercased() : first
    }

    private static func dollarValue(_ line: RecognizedLine) -> Decimal? {
        var t = normalized(line.text).replacingOccurrences(of: "≈", with: "").replacingOccurrences(of: "~", with: "")
        if !t.contains("$"), let sRange = t.range(of: #"^([-+]?\s*)S(?=\d)"#, options: .regularExpression) {
            t.replaceSubrange(sRange, with: t[sRange].replacingOccurrences(of: "S", with: "$"))
        }
        return AlipayScreenshotParser.extractNumber(t)?.value
    }

    struct Anchor {
        let rowIndex: Int
        let tickerLine: RecognizedLine
        let quantityLine: RecognizedLine
    }

    static func anchors(in rows: [[RecognizedLine]]) -> [Anchor] {
        rows.enumerated().compactMap { index, row in
            guard let quantity = row.first(where: { isBareQuantity($0.text) && $0.box.minX > 0.25 }) else { return nil }
            let left = row.filter { $0.box.maxX < quantity.box.minX && $0.box.minX < 0.35 && isLabel($0.text) }
            guard let tickerLine = left.min(by: { $0.box.minX < $1.box.minX }),
                  !ticker(from: tickerLine.text).isEmpty else { return nil }
            return Anchor(rowIndex: index, tickerLine: tickerLine, quantityLine: quantity)
        }
    }

    static func parse(lines: [RecognizedLine], targets: [KnownHoldingTarget] = []) -> ScreenshotParseOutput {
        let rows = AlipayScreenshotParser.groupRows(lines)
        let found = anchors(in: rows)
        var drafts: [HoldingDraft] = []

        var accountTotal: OCRField?
        if let totalHeaderIdx = rows.firstIndex(where: { row in
            row.contains {
                let t = $0.text.lowercased()
                return t.contains("est. total value") || t.contains("资产总估值")
            }
        }) {
            let searchEnd = min(rows.count, totalHeaderIdx + 4)
            let headerBlock = rows[totalHeaderIdx..<searchEnd].flatMap { $0 }
            if let approxDollar = headerBlock.first(where: { isDollar($0.text) && !isSignedDollar($0.text) }),
               let val = dollarValue(approxDollar), val > 0 {
                accountTotal = OCRField(value: val, confidence: approxDollar.confidence,
                                        needsReview: approxDollar.confidence < 0.6, sourceText: approxDollar.text)
            }
        }

        for (n, anchor) in found.enumerated() {
            let end = n + 1 < found.count ? found[n + 1].rowIndex : min(rows.count, anchor.rowIndex + 4)
            let anchorRow = rows[anchor.rowIndex]
            let below = rows[(anchor.rowIndex + 1)..<max(anchor.rowIndex + 1, end)].flatMap { $0 }
            let block = anchorRow + below
            let qtyLine = anchor.quantityLine

            guard block.contains(where: { isDollar($0.text) }) else { continue }

            let price = anchorRow
                .filter { isDollar($0.text) && !isSignedDollar($0.text) && $0.box.minX > qtyLine.box.maxX - 0.01 }
                .min { $0.box.minX < $1.box.minX }
            let pnl = block
                .filter { isSignedDollar($0.text) && $0.box.minX > qtyLine.box.maxX }
                .max { $0.box.maxX < $1.box.maxX }
            let value = below
                .filter { isDollar($0.text) && !isSignedDollar($0.text)
                          && Swift.abs($0.box.maxX - qtyLine.box.maxX) < 0.06 }
                .max { $0.box.midY < $1.box.midY }
                ?? (price == nil ? anchorRow
                    .filter { isDollar($0.text) && !isSignedDollar($0.text) && $0.box.minX > qtyLine.box.maxX - 0.01 }
                    .max { $0.box.maxX < $1.box.maxX } : nil)
            let cost = below
                .filter { line in
                    isDollar(line.text) && !isSignedDollar(line.text) && line.id != value?.id
                        && line.box.minX > (value?.box.maxX ?? qtyLine.box.maxX)
                }
                .min { $0.box.minX < $1.box.minX }
            let nameLine = below
                .filter { $0.box.minX >= anchor.tickerLine.box.minX - 0.012
                          && $0.box.maxX < qtyLine.box.minX && isLabel($0.text) }
                .max { $0.box.midY < $1.box.midY }

            let code = ticker(from: anchor.tickerLine.text)
            let fullName = nameLine.map { cleanLabel($0.text) } ?? ""
            let priceValue = price.flatMap(dollarValue)
            let marketValue = value.flatMap(dollarValue)

            let isClippedBottom = n == found.count - 1 && marketValue == nil && anchor.tickerLine.box.minY < 0.04
            if isClippedBottom { continue }

            var quantity = AlipayScreenshotParser.extractNumber(digitsRepaired(qtyLine.text))?.value
            var consistent = false
            var repaired = false
            if let q = quantity, let p = priceValue, let v = marketValue {
                if agrees(q * p, v) {
                    consistent = true
                } else if let fixed = repairDecimal(qtyLine.text, price: p, value: v) {
                    quantity = fixed
                    repaired = true
                }
            }
            let crossChecked = consistent
            func field(_ v: Decimal?, _ line: RecognizedLine?, review: Bool) -> OCRField? {
                guard let v, let line else { return nil }
                return OCRField(value: v, confidence: crossChecked ? 1 : line.confidence,
                                needsReview: review, sourceText: line.text)
            }

            var costTotal: OCRField?
            if let cost, let costPrice = dollarValue(cost), let q = quantity {
                costTotal = OCRField(value: (q * costPrice).rounded(2), confidence: cost.confidence,
                                     needsReview: !crossChecked, sourceText: cost.text)
            }

            var box = anchor.tickerLine.box.union(qtyLine.box)
            for line in [price, pnl, value, cost, nameLine].compactMap({ $0 }) { box = box.union(line.box) }

            var draft = HoldingDraft(
                name: fullName.isEmpty ? code : fullName,
                code: code,
                nameConfidence: crossChecked ? 1 : anchor.tickerLine.confidence,
                marketValue: field(marketValue, value, review: !crossChecked),
                profit: field(pnl.flatMap(dollarValue), pnl, review: !crossChecked),
                returnRatePercent: nil,
                dayProfit: nil,
                quantity: field(quantity, qtyLine, review: !crossChecked || repaired),
                unitNAV: field(priceValue, price, review: !crossChecked && !repaired),
                costBasis: costTotal,
                box: box)
            draft.platform = .binance
            draft.excludedAsCash = cashTickers.contains(code)
            if draft.hasAnyValue { drafts.append(draft) }
        }
        return ScreenshotParseOutput(drafts: drafts, accountTotal: accountTotal, lines: lines, platform: .binance)
    }

    static func agrees(_ computed: Decimal, _ shown: Decimal) -> Bool {
        let diff = Swift.abs(NSDecimalNumber(decimal: computed - shown).doubleValue)
        let tolerance = max(0.011, Swift.abs(NSDecimalNumber(decimal: shown).doubleValue) * 0.01)
        return diff <= tolerance
    }

    static func repairDecimal(_ text: String, price: Decimal, value: Decimal) -> Decimal? {
        let digits = digitsRepaired(text).filter(\.isNumber)
        guard digits.count >= 2, price > 0 else { return nil }
        var fits: [Decimal] = []
        for split in 1..<digits.count {
            let candidate = String(digits.prefix(split)) + "." + String(digits.dropFirst(split))
            if let q = Decimal(string: candidate, locale: Locale(identifier: "en_US_POSIX")), agrees(q * price, value) {
                fits.append(q)
            }
        }
        return fits.count == 1 ? fits[0] : nil
    }

    static func assetClass(name: String, code: String) -> AssetClass {
        if cashTickers.contains(code.uppercased()) { return .cash }
        let n = name.lowercased()
        let equityHints = ["etf", "trust", "fund", "index", "s&p", "spdr", "invesco", "ishares",
                           "vanguard", " inc", "corp", "holdings", "class a", "class b", "nasdaq"]
        return equityHints.contains(where: n.contains) ? .equity : .crypto
    }
}
