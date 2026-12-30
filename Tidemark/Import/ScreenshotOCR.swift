import Foundation
@preconcurrency import Vision
import SwiftData
import Observation

struct RecognizedLine: Identifiable {
    let id = UUID()
    let text: String
    let box: CGRect
    let confidence: Double
    var alternatives: [String] = []
}

enum OCRError: LocalizedError {
    case notAnImage
    case recognitionFailed(String)
    case noText

    var errorDescription: String? {
        switch self {
        case .notAnImage: return "The file is not a readable image."
        case .recognitionFailed(let why): return "Text recognition failed: \(why)"
        case .noText: return "No text was recognized in this image."
        }
    }
}

enum ScreenshotOCRService {
    private static let defaultCustomWords: [String] = [
        "持有金额", "持有收益", "持有收益率", "昨日收益", "总资产", "总金额", "持有份额", "单位净值", "持仓成本",
        "QDII", "ETF", "LOF", "FOF", "USDT", "USDC", "BTC", "ETH", "BNB", "SOL", "QQQ", "SPY", "VOO"
    ]

    static func recognize(image: PlatformImage, customWords: [String] = []) async throws -> [RecognizedLine] {
        guard let cgImage = image.cgImageValue else {
            throw OCRError.notAnImage
        }
        let words = Array(Set(defaultCustomWords + customWords.filter { $0.count >= 2 }))
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let lines = try performRecognition(on: cgImage, customWords: words)
                    if lines.isEmpty {
                        continuation.resume(throwing: OCRError.noText)
                    } else {
                        continuation.resume(returning: lines)
                    }
                } catch let ocrError as OCRError {
                    continuation.resume(throwing: ocrError)
                } catch {
                    continuation.resume(throwing: OCRError.recognitionFailed(error.localizedDescription))
                }
            }
        }
    }

    private static func performRecognition(on cgImage: CGImage, customWords: [String]) throws -> [RecognizedLine] {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return [] }

        let aspect = Double(height) / Double(width)
        if aspect <= 3.2 {
            return try recognizeSlice(cgImage, customWords: customWords).map { reread($0, in: cgImage) }
        }

        let slicePixelHeight = Int(Double(width) * 2.2)
        let stepPixel = Int(Double(slicePixelHeight) * 0.90)
        var allLines: [RecognizedLine] = []
        var topPixel = 0

        while topPixel < height {
            let h = min(slicePixelHeight, height - topPixel)
            let rect = CGRect(x: 0, y: topPixel, width: width, height: h)
            if let cropped = cgImage.cropping(to: rect) {
                let sliceLines = try recognizeSlice(cropped, customWords: customWords).map { reread($0, in: cropped) }
                let normBottom = 1.0 - CGFloat(topPixel + h) / CGFloat(height)
                let normScale = CGFloat(h) / CGFloat(height)
                for item in sliceLines {
                    let mappedBox = CGRect(
                        x: item.box.minX,
                        y: normBottom + item.box.minY * normScale,
                        width: item.box.width,
                        height: item.box.height * normScale
                    )
                    let mapped = RecognizedLine(text: item.text, box: mappedBox,
                                                confidence: item.confidence, alternatives: item.alternatives)
                    if !allLines.contains(where: { isDuplicateSeamLine($0, mapped) }) {
                        allLines.append(mapped)
                    }
                }
            }
            if topPixel + h >= height { break }
            topPixel += max(1, stepPixel)
        }
        return allLines
    }

    private static func recognizeSlice(_ cgImage: CGImage, customWords: [String]) throws -> [RecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        request.usesLanguageCorrection = true
        if !customWords.isEmpty {
            request.customWords = customWords
        }
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])
        let observations = request.results ?? []
        return observations.compactMap { obs in
            let top = obs.topCandidates(3)
            guard let primary = top.first else { return nil }
            let alts = top.dropFirst().map(\.string)
            return RecognizedLine(text: primary.string,
                                  box: obs.boundingBox,
                                  confidence: Double(primary.confidence),
                                  alternatives: alts)
        }
    }

    private static func isDuplicateSeamLine(_ a: RecognizedLine, _ b: RecognizedLine) -> Bool {
        let dy = Swift.abs(a.box.midY - b.box.midY)
        let dx = Swift.abs(a.box.minX - b.box.minX)
        let maxH = max(a.box.height, b.box.height)
        guard dy < maxH * 0.65 && dx < 0.04 else { return false }
        return AlipayScreenshotParser.normalize(a.text) == AlipayScreenshotParser.normalize(b.text)
    }
}

extension ScreenshotOCRService {
    static func looksFlipped(_ text: String) -> Bool {
        if text.contains("$") {
            return text.range(of: #"\$\s*-?\s*$"#, options: .regularExpression) != nil || text.contains("^")
        }
        if text.contains("¥") || text.contains("￥") {
            return text.range(of: #"[¥￥]\s*-?\s*$"#, options: .regularExpression) != nil
        }
        return false
    }

    static func reread(_ line: RecognizedLine, in image: CGImage) -> RecognizedLine {
        guard looksFlipped(line.text) else { return line }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let pad = line.box.height * height * 0.6
        let rect = CGRect(x: line.box.minX * width - pad, y: (1 - line.box.maxY) * height - pad,
                          width: line.box.width * width + pad * 2, height: line.box.height * height + pad * 2)
            .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !rect.isEmpty, let crop = image.cropping(to: rect) else { return line }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: crop, options: [:]).perform([request])) != nil else { return line }
        let candidates = (request.results ?? []).compactMap { $0.topCandidates(1).first }
        guard let best = candidates.first(where: { candidate in
            let t = candidate.string.trimmingCharacters(in: .whitespaces)
            return t.range(of: #"^[-+]?\s*[\$¥￥]\s*\d"#, options: .regularExpression) != nil
        }) else { return line }
        return RecognizedLine(text: best.string, box: line.box,
                              confidence: Double(best.confidence), alternatives: line.alternatives)
    }
}

struct OCRField {
    var value: Decimal
    var confidence: Double
    var needsReview: Bool
    var sourceText: String
}

struct HoldingDraft: Identifiable {
    let id = UUID()
    var name: String
    var code: String?
    var nameConfidence: Double
    var marketValue: OCRField?
    var profit: OCRField?
    var returnRatePercent: OCRField?
    var dayProfit: OCRField?
    var quantity: OCRField?
    var unitNAV: OCRField?
    var costBasis: OCRField?
    var box: CGRect
    var platform: ScreenshotPlatform = .alipay
    var excludedAsCash = false
    var matchedTargetID: UUID? = nil

    var hasAnyValue: Bool {
        marketValue != nil || quantity != nil || unitNAV != nil || profit != nil
    }
    var needsReview: Bool {
        nameConfidence < 0.6
            || [marketValue, profit, returnRatePercent, quantity, unitNAV, costBasis]
                .compactMap { $0 }.contains { $0.needsReview }
    }
}

struct ScreenshotParseOutput {
    var drafts: [HoldingDraft]
    var accountTotal: OCRField?
    var lines: [RecognizedLine]
    var platform: ScreenshotPlatform = .alipay
}

enum AlipayScreenshotParser {
    enum FieldKind {
        case marketValue, profit, returnRate, dayProfit, dayReturnRate, quantity, nav, cost, accountTotal
    }

    static let labelMap: [(keywords: [String], kind: FieldKind)] = [
        (["持有收益率", "收益率"], .returnRate),
        (["昨日收益率", "日涨幅"], .dayReturnRate),
        (["昨日收益", "昨天收益", "日收益"], .dayProfit),
        (["持有收益", "累计收益", "总收益", "收益"], .profit),
        (["持有金额", "持仓金额", "资产金额", "总金额", "金额"], .marketValue),
        (["总资产", "资产总额"], .accountTotal),
        (["持有份额", "持仓份额", "份额"], .quantity),
        (["单位净值", "最新净值", "净值"], .nav),
        (["持仓成本价", "持仓成本", "成本价", "成本"], .cost),
    ]

    static let fundTypeHints = ["混合", "债", "股票", "指数", "货币", "QDII", "ETF", "联接", "基金",
                                "精选", "成长", "价值", "优选", "回报", "先锋", "主题", "医疗", "消费",
                                "科技", "红利", "新能源", "沪深", "中证", "标普", "纳斯达克", "行业",
                                "灵活配置", "养老", "量化", "平衡", "LOF", "FOF", "黄金", "日经", "白银", "原油"]

    static let uiNoiseWords = ["持有", "收益", "金额", "净值", "份额", "成本", "昨日", "总资产", "隐藏", "排序",
                               "筛选", "搜索", "全部", "买入", "卖出", "定投", "明细", "交易", "组合", "自选",
                               "基金名称", "最近", "更多", "我的", "账户", "待确认", "资产分析", "安全保障",
                               "偏股基金", "偏债基金", "指数基金", "债券基金", "货币基金", "黄金基金", "海外基金"]

    static let nameBadgeSuffixes = ["定投", "基金", "黄金", "理财", "债券", "货币"]

    static func stripBadgeSuffixes(_ name: String) -> String {
        var result = name.trimmingCharacters(in: .whitespaces)
        var changed = true
        while changed {
            changed = false
            for badge in nameBadgeSuffixes where result.hasSuffix(badge) && result.count > badge.count {
                let stem = String(result.dropLast(badge.count))
                guard let prev = stem.last else { continue }
                let separated = prev.isWhitespace
                    || (prev.isASCII && (prev.isLetter || prev.isNumber))
                    || prev == ")" || prev == "）"
                if separated {
                    result = stem.trimmingCharacters(in: .whitespaces)
                    changed = true
                    break
                }
            }
        }
        return result
    }

    static func normalize(_ text: String) -> String {
        (text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text)
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "：", with: ":")
            .trimmingCharacters(in: .whitespaces)
    }

    static func cjkCount(_ text: String) -> Int {
        text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
    }

    static func extractNumber(_ text: String) -> (value: Decimal, isPercent: Bool)? {
        var normalized = normalize(text).replacingOccurrences(of: "−", with: "-")
        if let dotGroup = try? NSRegularExpression(pattern: #"(\d{1,3})\.(\d{3})(?=[.,]\d)"#) {
            var previous = ""
            while previous != normalized {
                previous = normalized
                let range = NSRange(normalized.startIndex..., in: normalized)
                normalized = dotGroup.stringByReplacingMatches(in: normalized, range: range, withTemplate: "$1,$2")
            }
        }
        guard let regex = try? NSRegularExpression(pattern: #"[-+]?\s?[¥￥$]?\s?\d{1,3}(?:,\d{3})+(?:\.\d+)?%?|[-+]?\s?[¥￥$]?\s?\d+(?:\.\d+)?%?"#) else { return nil }
        let range = NSRange(normalized.startIndex..., in: normalized)
        guard let match = regex.firstMatch(in: normalized, range: range),
              let swiftRange = Range(match.range, in: normalized) else { return nil }
        var token = String(normalized[swiftRange])
        let isPercent = token.hasSuffix("%")
        token = token.replacingOccurrences(of: "%", with: "")
        token = token.replacingOccurrences(of: "[¥￥$,\\s+]", with: "", options: .regularExpression)
        guard let value = Decimal(string: token, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return (value, isPercent)
    }

    static func matchLabel(_ text: String) -> FieldKind? {
        let t = normalize(text)
        for (keywords, kind) in labelMap {
            if keywords.contains(where: { t.contains($0) }) { return kind }
        }
        return nil
    }

    static func extractFundCode(_ text: String) -> String? {
        let normalized = normalize(text)
        guard let regex = try? NSRegularExpression(pattern: #"(?<!\d)\d{6}(?!\d)"#) else { return nil }
        let range = NSRange(normalized.startIndex..., in: normalized)
        guard let match = regex.firstMatch(in: normalized, range: range),
              let swiftRange = Range(match.range, in: normalized) else { return nil }
        return String(normalized[swiftRange])
    }

    static func looksLikeFundName(_ text: String) -> Bool {
        let t = normalize(text)
        guard cjkCount(t) >= 4 else { return false }
        let stripped = t.replacingOccurrences(of: "[0-9.,%+\\-¥￥\\s/]", with: "", options: .regularExpression)
        if uiNoiseWords.contains(stripped) { return false }
        if t.contains("金额/") || t.contains("收益/") || t.contains("持有收益/率") { return false }
        if matchLabel(t) != nil && !fundTypeHints.contains(where: { t.contains($0) }) { return false }
        return fundTypeHints.contains { t.contains($0) }
    }

    private static func isNameContinuation(_ text: String) -> Bool {
        let t = normalize(text)
        guard matchLabel(t) == nil else { return false }
        if extractNumber(t) != nil && cjkCount(t) == 0 && !t.uppercased().contains("ETF") && !t.uppercased().contains("QDII") && !t.uppercased().contains("LOF") {
            return false
        }
        let patterns = [
            #"^\(?QDII\)?"#,
            #"^ETF"#,
            #"^LOF"#,
            #"^FOF"#,
            #"^联接"#,
            #"^\d{2,4}\s*(ETF|指数|联接)"#,
            #"^(指数|混合|债券|股票|发起式).*([ACEIH])?$"#
        ]
        return patterns.contains { t.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    static func groupRows(_ lines: [RecognizedLine]) -> [[RecognizedLine]] {
        let sorted = lines.sorted { $0.box.midY > $1.box.midY }
        var rows: [[RecognizedLine]] = []
        for line in sorted {
            if var last = rows.last, let anchor = last.first {
                let tolerance = max(anchor.box.height, line.box.height) * 0.65
                if Swift.abs(anchor.box.midY - line.box.midY) < tolerance {
                    last.append(line)
                    rows[rows.count - 1] = last
                    continue
                }
            }
            rows.append([line])
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }

    private static func joinWrappedFundNames(_ rows: [[RecognizedLine]]) -> [[RecognizedLine]] {
        guard rows.count >= 2 else { return rows }
        var result = rows
        var idx = 0
        while idx + 1 < result.count {
            if let headIdx = result[idx].firstIndex(where: { $0.box.minX < 0.35 && cjkCount($0.text) >= 2 && matchLabel($0.text) == nil }),
               let contIdx = result[idx + 1].firstIndex(where: {
                   $0.box.minX < 0.35
                       && Swift.abs($0.box.minX - result[idx][headIdx].box.minX) < 0.05
                       && (result[idx][headIdx].box.minY - $0.box.maxY) < max($0.box.height, result[idx][headIdx].box.height) * 1.4
                       && isNameContinuation($0.text)
               }) {
                let head = result[idx][headIdx]
                let cont = result[idx + 1][contIdx]
                let joinedText = normalize(head.text) + normalize(cont.text)
                if looksLikeFundName(joinedText) {
                    result[idx][headIdx] = RecognizedLine(
                        text: joinedText,
                        box: head.box.union(cont.box),
                        confidence: min(head.confidence, cont.confidence),
                        alternatives: head.alternatives
                    )
                    result[idx + 1].remove(at: contIdx)
                    if result[idx + 1].isEmpty {
                        result.remove(at: idx + 1)
                        continue
                    }
                }
            }
            idx += 1
        }
        return result
    }

    static func parse(lines: [RecognizedLine], targets: [KnownHoldingTarget] = []) -> ScreenshotParseOutput {
        let rows = joinWrappedFundNames(groupRows(lines))
        var drafts: [HoldingDraft] = []
        var accountTotal: OCRField?
        var current: HoldingDraft?

        var valueColMidX: CGFloat?
        var profitColMidX: CGFloat?
        for row in rows {
            for line in row {
                let t = normalize(line.text)
                if t.contains("金额/昨日") || t.contains("金额 / 昨日") {
                    valueColMidX = line.box.midX
                } else if t.contains("持有收益/率") || t.contains("持有收益/") {
                    profitColMidX = line.box.midX
                }
            }
        }

        struct UnlabelledNum {
            let value: Decimal
            let isPercent: Bool
            let isSigned: Bool
            let line: RecognizedLine
        }
        var pendingNums: [UnlabelledNum] = []
        var orphanAboveNums: [UnlabelledNum] = []

        func field(from line: RecognizedLine, value: Decimal, extraUncertain: Bool = false) -> OCRField {
            OCRField(value: value,
                     confidence: line.confidence,
                     needsReview: line.confidence < 0.6 || extraUncertain,
                     sourceText: line.text)
        }

        func assign(_ kind: FieldKind, _ field: OCRField, to draft: inout HoldingDraft) {
            switch kind {
            case .marketValue: if draft.marketValue == nil { draft.marketValue = field }
            case .profit: if draft.profit == nil { draft.profit = field }
            case .returnRate: if draft.returnRatePercent == nil { draft.returnRatePercent = field }
            case .dayProfit: if draft.dayProfit == nil { draft.dayProfit = field }
            case .quantity: if draft.quantity == nil { draft.quantity = field }
            case .nav: if draft.unitNAV == nil { draft.unitNAV = field }
            case .cost: if draft.costBasis == nil { draft.costBasis = field }
            case .accountTotal, .dayReturnRate: break
            }
        }

        func resolvePending(into draft: inout HoldingDraft) {
            guard !pendingNums.isEmpty else { return }
            let unsigned = pendingNums.filter { !$0.isPercent && !$0.isSigned && $0.value >= 10 }
            let signed = pendingNums.filter { !$0.isPercent && $0.isSigned }
            let percents = pendingNums.filter { $0.isPercent }

            if draft.marketValue == nil, !unsigned.isEmpty {
                let best: UnlabelledNum
                if let colX = valueColMidX {
                    best = unsigned.min { Swift.abs($0.line.box.midX - colX) < Swift.abs($1.line.box.midX - colX) } ?? unsigned[0]
                } else {
                    best = unsigned[0]
                }
                draft.marketValue = field(from: best.line, value: best.value, extraUncertain: true)
            }

            if draft.returnRatePercent == nil, !percents.isEmpty {
                let best: UnlabelledNum
                if let colX = profitColMidX {
                    best = percents.min { Swift.abs($0.line.box.midX - colX) < Swift.abs($1.line.box.midX - colX) } ?? percents.last!
                } else {
                    best = percents.max { $0.line.box.maxX < $1.line.box.maxX } ?? percents[0]
                }
                draft.returnRatePercent = field(from: best.line, value: best.value, extraUncertain: true)
            }

            if draft.profit == nil, !signed.isEmpty {
                var chosenProfit: UnlabelledNum?
                var mathVerified = false

                if let mv = draft.marketValue?.value, let rate = draft.returnRatePercent?.value {
                    for candidate in signed {
                        let cost = mv - candidate.value
                        if cost > 0 {
                            let impliedPct = ((candidate.value / cost) * 100).doubleValue
                            if Swift.abs(impliedPct - rate.doubleValue) <= max(0.25, Swift.abs(rate.doubleValue) * 0.03) {
                                chosenProfit = candidate
                                mathVerified = true
                                break
                            }
                        }
                    }
                }

                if chosenProfit == nil {
                    if let colX = profitColMidX {
                        chosenProfit = signed.min { Swift.abs($0.line.box.midX - colX) < Swift.abs($1.line.box.midX - colX) }
                    } else if signed.count >= 2 {
                        chosenProfit = signed.max { $0.line.box.maxX < $1.line.box.maxX }
                    } else {
                        chosenProfit = signed.first
                    }
                }

                if let chosen = chosenProfit {
                    draft.profit = field(from: chosen.line, value: chosen.value, extraUncertain: !mathVerified)
                    if mathVerified {
                        if var mv = draft.marketValue, mv.confidence >= 0.6 {
                            mv.needsReview = false
                            draft.marketValue = mv
                        }
                        if var rt = draft.returnRatePercent, rt.confidence >= 0.6 {
                            rt.needsReview = false
                            draft.returnRatePercent = rt
                        }
                    }
                    if draft.dayProfit == nil, let other = signed.first(where: { $0.line.id != chosen.line.id }) {
                        draft.dayProfit = field(from: other.line, value: other.value, extraUncertain: false)
                    }
                }
            }
            pendingNums.removeAll()
        }

        func flush() {
            if var draft = current {
                resolvePending(into: &draft)
                if draft.hasAnyValue || draft.code != nil {
                    drafts.append(draft)
                }
            }
            current = nil
            pendingNums.removeAll()
        }

        for (rowIndex, row) in rows.enumerated() {
            if let nameLine = row.first(where: { looksLikeFundName($0.text) }) {
                if current != nil, !pendingNums.isEmpty {
                    let stolenFromNext = pendingNums.filter { num in
                        !num.isPercent && !num.isSigned && num.line.box.minX > 0.38
                            && Swift.abs(num.line.box.midY - nameLine.box.midY) < max(num.line.box.height, nameLine.box.height) * 1.15
                            && (current?.marketValue != nil)
                    }
                    if !stolenFromNext.isEmpty {
                        let stolenIDs = Set(stolenFromNext.map(\.line.id))
                        pendingNums.removeAll { stolenIDs.contains($0.line.id) }
                        flush()
                        orphanAboveNums.append(contentsOf: stolenFromNext)
                    } else {
                        flush()
                    }
                } else {
                    flush()
                }
                var cleanName = normalize(nameLine.text)
                let code = extractFundCode(cleanName)
                if let code {
                    cleanName = cleanName.replacingOccurrences(of: code, with: "")
                        .trimmingCharacters(in: CharacterSet(charactersIn: " ()（）-|"))
                }
                cleanName = stripBadgeSuffixes(cleanName)
                var newDraft = HoldingDraft(name: cleanName, code: code,
                                            nameConfidence: nameLine.confidence, box: nameLine.box)
                for orphan in orphanAboveNums where Swift.abs(orphan.line.box.midY - nameLine.box.midY) < max(orphan.line.box.height, nameLine.box.height) * 1.25 {
                    newDraft.box = newDraft.box.union(orphan.line.box)
                    pendingNums.append(orphan)
                }
                orphanAboveNums.removeAll()
                current = newDraft
            }

            for line in row {
                let text = normalize(line.text)
                if text.contains("金额/昨日") || text.contains("持有收益/率") || text.contains("基金名称") {
                    continue
                }
                var labelKind = matchLabel(text)
                if current == nil && (text == "总金额" || text.hasPrefix("总金额(") || text.hasPrefix("总金额（")) {
                    labelKind = .accountTotal
                }
                let number = extractNumber(text)

                if labelKind == .accountTotal {
                    if let number, !number.isPercent, number.value > 0 {
                        accountTotal = field(from: line, value: number.value)
                    } else if let valueLine = valueNear(line: line, inRow: row, nextRow: rowIndex + 1 < rows.count ? rows[rowIndex + 1] : []),
                              let v = extractNumber(valueLine.text), !v.isPercent {
                        accountTotal = field(from: valueLine, value: v.value)
                    }
                    continue
                }

                guard var draft = current else {
                    if let number, labelKind == nil, !looksLikeFundName(text), line.box.minX > 0.38, !number.isPercent {
                        let signed = text.contains("+") || text.contains("-") || text.contains("−")
                        if !signed {
                            orphanAboveNums.append(UnlabelledNum(value: number.value, isPercent: false, isSigned: false, line: line))
                        }
                    }
                    continue
                }
                defer { current = draft }
                if !looksLikeFundName(line.text) {
                    draft.box = draft.box.union(line.box)
                }
                if draft.code == nil, let code = extractFundCode(text), cjkCount(text) <= 2 {
                    draft.code = code
                }
                if let code = extractFundCode(text),
                   text.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression) == code {
                    continue
                }

                if let labelKind {
                    if let number {
                        assign(resolved(labelKind, isPercent: number.isPercent), field(from: line, value: number.value), to: &draft)
                    } else if let valueLine = valueNear(line: line, inRow: row,
                                                        nextRow: rowIndex + 1 < rows.count ? rows[rowIndex + 1] : []),
                              let v = extractNumber(valueLine.text) {
                        assign(resolved(labelKind, isPercent: v.isPercent), field(from: valueLine, value: v.value), to: &draft)
                        draft.box = draft.box.union(valueLine.box)
                    }
                } else if let number, matchLabel(text) == nil, !looksLikeFundName(text) {
                    let signed = text.contains("+") || text.contains("-") || text.contains("−")
                    pendingNums.append(UnlabelledNum(value: number.value, isPercent: number.isPercent,
                                                     isSigned: signed, line: line))
                }
            }
        }
        flush()
        return ScreenshotParseOutput(drafts: drafts, accountTotal: accountTotal, lines: lines)
    }

    private static func resolved(_ kind: FieldKind, isPercent: Bool) -> FieldKind {
        if kind == .profit && isPercent { return .returnRate }
        return kind
    }

    private static func valueNear(line: RecognizedLine, inRow row: [RecognizedLine],
                                  nextRow: [RecognizedLine]) -> RecognizedLine? {
        let rightward = row
            .filter {
                $0.id != line.id
                    && $0.box.minX >= line.box.minX - 0.02
                    && ($0.box.minX - line.box.maxX) < 0.28
                    && extractNumber($0.text) != nil
                    && matchLabel($0.text) == nil
            }
            .sorted { Swift.abs($0.box.minX - line.box.maxX) < Swift.abs($1.box.minX - line.box.maxX) }

        let below = nextRow
            .filter { extractNumber($0.text) != nil && matchLabel($0.text) == nil }
            .map { candidate -> (RecognizedLine, CGFloat) in
                let overlap = min(candidate.box.maxX, line.box.maxX + 0.06) - max(candidate.box.minX, line.box.minX - 0.06)
                return (candidate, overlap)
            }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }

        if let bestBelow = below.first, bestBelow.1 > line.box.width * 0.45 {
            if let bestRight = rightward.first, (bestRight.box.minX - line.box.maxX) < 0.08 {
                return bestRight
            }
            return bestBelow.0
        }
        return rightward.first ?? below.first?.0
    }
}

@MainActor
@Observable
final class ScreenshotImportSession {
    enum Phase: Equatable {
        case recognizing
        case review
        case saving
        case done
        case failed(String)
    }

    struct EditableHolding: Identifiable {
        let id = UUID()
        var include = true
        var name: String
        var code: String
        var marketValue: String
        var profit: String
        var returnRatePercent: String
        var quantity: String
        var unitNAV: String
        var costBasis: String
        var flaggedFields: Set<String>
        var sourceBox: CGRect
        var matchedHoldingID: UUID?
        var matchedLabel: String?
        var platform: ScreenshotPlatform = .alipay
        var excludedReason: String?
        var suggestedHoldingID: UUID?
        var suggestedLabel: String?
        var reopens = false
        var imageIndex: Int = 0
        var currencyOverride: String? = nil

        var effectiveCurrencyCode: String { currencyOverride ?? platform.currencyCode }
        var currencySymbol: String { Fmt.symbol(for: effectiveCurrencyCode) }
    }

    struct MissingHolding: Identifiable {
        let id: UUID
        let label: String
        let lastValue: String
        var close: Bool
    }

    struct Checksum {
        let rowsSum: Decimal
        let total: Decimal
        let matches: Bool
    }

    let images: [PlatformImage]
    var creationLocked: Bool
    var phase: Phase = .recognizing
    private(set) var lines: [RecognizedLine] = []
    var holdings: [EditableHolding] = []
    var accountTotalText: String = ""
    var accountTotalCurrency = "CNY"
    var accountTotal: Decimal?
    var accountTotalPlatform: ScreenshotPlatform?
    var missing: [MissingHolding] = []
    var valuationDate = Date()
    var savedSummary = ""
    var showBoxes = true
    var currentImageIndex = 0

    init(images: [PlatformImage], creationLocked: Bool = false) {
        self.images = images
        self.creationLocked = creationLocked
    }

    func setCreationLocked(_ locked: Bool) {
        creationLocked = locked
        for idx in holdings.indices {
            if locked && holdings[idx].matchedHoldingID == nil {
                holdings[idx].include = false
            } else if !locked && holdings[idx].matchedHoldingID == nil && holdings[idx].excludedReason == nil {
                holdings[idx].include = true
            }
        }
        if locked {
            for idx in missing.indices { missing[idx].close = false }
        }
    }

    func linkHolding(_ editableID: UUID, to target: Holding) {
        guard let idx = holdings.firstIndex(where: { $0.id == editableID }) else { return }
        for other in holdings.indices where other != idx && holdings[other].matchedHoldingID == target.id {
            holdings[other].matchedHoldingID = nil
            holdings[other].matchedLabel = nil
            holdings[other].reopens = false
            holdings[other].include = false
        }
        holdings[idx].matchedHoldingID = target.id
        holdings[idx].matchedLabel = Self.label(target)
        holdings[idx].suggestedHoldingID = nil
        holdings[idx].suggestedLabel = nil
        holdings[idx].reopens = !target.isActive
        holdings[idx].currencyOverride = target.asset?.currencyCode
        holdings[idx].include = true
    }

    var checksum: Checksum? {
        guard let total = accountTotal, let platform = accountTotalPlatform else { return nil }
        let sum = holdings
            .filter { $0.platform == platform }
            .compactMap { AlipayScreenshotParser.extractNumber($0.marketValue)?.value }
            .reduce(Decimal(0), +)
        return Checksum(rowsSum: sum, total: total, matches: Self.totalsAgree(sum, total))
    }

    static func totalsAgree(_ rows: Decimal, _ total: Decimal) -> Bool {
        let tolerance = max(Decimal(1), Swift.abs(total) / 1000)
        return Swift.abs(rows - total) <= tolerance
    }

    var matchedHoldingIDs: Set<UUID> {
        Set(holdings.filter(\.include).compactMap(\.matchedHoldingID))
    }

    static func missingHoldings(existing: [Holding], imported: [EditableHolding],
                                verifiedPlatform: ScreenshotPlatform?) -> [MissingHolding] {
        let platforms = Set(imported.map(\.platform))
        let matched = Set(imported.compactMap(\.matchedHoldingID))
        var result: [MissingHolding] = []
        for holding in existing where holding.isActive && !matched.contains(holding.id) {
            guard let account = holding.account,
                  let platform = platforms.first(where: {
                      $0.accountKind == account.kind
                          && normalizeAccountKey($0.accountName) == normalizeAccountKey(account.name)
                  }),
                  let latest = holding.snapshots.max(by: { $0.date < $1.date }),
                  latest.marketValue > 0 else { continue }
            result.append(MissingHolding(
                id: holding.id,
                label: holding.asset?.displayName ?? "—",
                lastValue: Fmt.money(latest.marketValue, holding.asset?.currencyCode ?? platform.currencyCode),
                close: platform == verifiedPlatform))
        }
        return result
    }

    static func label(_ holding: Holding) -> String {
        let name = holding.asset?.displayName ?? "holding"
        let acc = holding.account?.name ?? ""
        return acc.isEmpty ? name : "\(name) · \(acc)"
    }

    private static func buildTargets(from holdings: [Holding]) -> ([KnownHoldingTarget], [String]) {
        var targets: [KnownHoldingTarget] = []
        var words: [String] = []
        for h in holdings where !h.isDeleted && h.modelContext != nil {
            guard let asset = h.asset else { continue }
            let latest = h.snapshots.max(by: { $0.date < $1.date })
            targets.append(KnownHoldingTarget(
                id: h.id,
                name: asset.name,
                customName: asset.customName,
                symbol: asset.symbol,
                currencyCode: asset.currencyCode,
                accountKind: h.account?.kind ?? .investment,
                isActive: h.isActive,
                quantity: h.quantity ?? latest?.quantity,
                lastMarketValue: latest?.marketValue,
                lastUnitNAV: latest?.unitNAV
            ))
            if !asset.name.isEmpty { words.append(asset.name) }
            if let custom = asset.customName, !custom.isEmpty { words.append(custom) }
            if !asset.symbol.isEmpty { words.append(asset.symbol) }
        }
        return (targets, words)
    }

    func run(existingHoldings: [Holding]) async {
        phase = .recognizing
        let (targets, customWords) = Self.buildTargets(from: existingHoldings)
        var allDrafts: [(draft: HoldingDraft, imageIndex: Int)] = []
        var total: OCRField?
        var collectedLines: [RecognizedLine] = []

        for (imgIdx, image) in images.enumerated() {
            do {
                let recognized = try await ScreenshotOCRService.recognize(image: image, customWords: customWords)
                if collectedLines.isEmpty { collectedLines = recognized }
                let output = ScreenshotParser.parse(lines: recognized, targets: targets)
                for draft in output.drafts {
                    allDrafts.append((draft, imgIdx))
                }
                if total == nil, let found = output.accountTotal {
                    total = found
                    accountTotalCurrency = output.platform.currencyCode
                    accountTotal = found.value
                    accountTotalPlatform = output.platform
                }
            } catch {
                phase = .failed(error.localizedDescription)
                return
            }
        }
        self.lines = collectedLines

        let validHoldings = existingHoldings.filter { !$0.isDeleted && $0.modelContext != nil }

        var merged: [(draft: HoldingDraft, imageIndex: Int)] = []
        for item in allDrafts {
            let draft = item.draft
            if let index = merged.firstIndex(where: { existing in
                if let t1 = existing.draft.matchedTargetID, let t2 = draft.matchedTargetID { return t1 == t2 }
                guard existing.draft.platform == draft.platform else { return false }
                if let c1 = existing.draft.code, let c2 = draft.code, !c1.isEmpty, !c2.isEmpty { return c1 == c2 }
                return Self.normalizeName(existing.draft.name) == Self.normalizeName(draft.name)
            }) {
                var target = merged[index].draft
                target.marketValue = target.marketValue ?? draft.marketValue
                target.profit = target.profit ?? draft.profit
                target.returnRatePercent = target.returnRatePercent ?? draft.returnRatePercent
                target.quantity = target.quantity ?? draft.quantity
                target.unitNAV = target.unitNAV ?? draft.unitNAV
                target.costBasis = target.costBasis ?? draft.costBasis
                target.code = target.code ?? draft.code
                target.matchedTargetID = target.matchedTargetID ?? draft.matchedTargetID
                merged[index].draft = target
            } else {
                merged.append(item)
            }
        }

        let matchingPool = creationLocked ? validHoldings.filter(\.isActive) : validHoldings

        holdings = merged.map { item in
            let draft = item.draft
            var flagged = Set<String>()
            if draft.nameConfidence < 0.6 { flagged.insert("name") }
            func text(_ f: OCRField?, _ key: String, decimals: Int = 2) -> String {
                guard let f else { return "" }
                if f.needsReview { flagged.insert(key) }
                return NSDecimalNumber(decimal: f.value.rounded(decimals)).stringValue
            }
            let directMatch = draft.matchedTargetID.flatMap { id in matchingPool.first { $0.id == id } }
            let match = directMatch ?? Self.match(draft: draft, in: matchingPool)
            let suggestion = match == nil ? Self.suggest(draft: draft, in: matchingPool) : nil
            let fine = draft.platform == .binance ? 10 : 4
            let shouldInclude: Bool = {
                if draft.excludedAsCash { return false }
                if creationLocked && match == nil { return false }
                return true
            }()
            return EditableHolding(
                include: shouldInclude,
                name: draft.name,
                code: draft.code ?? "",
                marketValue: text(draft.marketValue, "marketValue"),
                profit: text(draft.profit, "profit"),
                returnRatePercent: text(draft.returnRatePercent, "returnRatePercent"),
                quantity: text(draft.quantity, "quantity", decimals: fine),
                unitNAV: text(draft.unitNAV, "unitNAV", decimals: fine),
                costBasis: text(draft.costBasis, "costBasis"),
                flaggedFields: flagged,
                sourceBox: draft.box,
                matchedHoldingID: match?.id,
                matchedLabel: match.map(Self.label),
                platform: draft.platform,
                excludedReason: draft.excludedAsCash ? tr("Cash (stablecoin) · excluded") : nil,
                suggestedHoldingID: suggestion?.id,
                suggestedLabel: suggestion.map(Self.label),
                reopens: match.map { !$0.isActive } ?? false,
                imageIndex: item.imageIndex,
                currencyOverride: match?.asset?.currencyCode
            )
        }
        resolveDuplicateMatches()
        let verified = (!creationLocked && (checksum?.matches ?? false)) ? accountTotalPlatform : nil
        missing = Self.missingHoldings(existing: validHoldings, imported: holdings, verifiedPlatform: verified)
        if creationLocked {
            for idx in missing.indices { missing[idx].close = false }
        }
        if let total {
            accountTotalText = NSDecimalNumber(decimal: total.value.rounded(2)).stringValue
        }
        phase = holdings.isEmpty && accountTotalText.isEmpty
            ? .failed(tr("No holdings were recognized. Try a clearer screenshot of the Alipay holdings list (持有页面) or the Binance asset list."))
            : .review
    }

    private func resolveDuplicateMatches() {
        var groups: [UUID: [Int]] = [:]
        for idx in holdings.indices {
            if let id = holdings[idx].matchedHoldingID { groups[id, default: []].append(idx) }
        }
        for (id, indices) in groups where indices.count > 1 {
            let keep = indices.first { holdings[$0].include && !holdings[$0].marketValue.isEmpty } ?? indices[0]
            for idx in indices where idx != keep {
                holdings[idx].suggestedHoldingID = id
                holdings[idx].suggestedLabel = holdings[idx].matchedLabel
                holdings[idx].matchedHoldingID = nil
                holdings[idx].matchedLabel = nil
                holdings[idx].reopens = false
                holdings[idx].currencyOverride = nil
                holdings[idx].include = false
            }
        }
    }

    nonisolated static func normalizeName(_ name: String) -> String {
        let stripped = AlipayScreenshotParser.stripBadgeSuffixes(
            name.replacingOccurrences(of: "…", with: "")
                .replacingOccurrences(of: "...", with: "")
        )
        return stripped
            .replacingOccurrences(of: "[\\s()（）\\-·.,，。/]", with: "", options: .regularExpression)
            .lowercased()
    }

    nonisolated private static func shareClassSuffix(_ normalized: String) -> Character? {
        guard let last = normalized.last, "aceih".contains(last) else { return nil }
        guard normalized.count >= 4 else { return nil }
        let stem = String(normalized.dropLast())
        guard let prev = stem.last else { return nil }
        if !prev.isASCII || !prev.isLetter { return last }
        if ["qdii", "lof", "fof", "etf"].contains(where: { stem.hasSuffix($0) }) { return last }
        return nil
    }

    nonisolated static func shareClassesCompatible(_ a: String, _ b: String, truncated: Bool = false) -> Bool {
        let sa = shareClassSuffix(a)
        let sb = shareClassSuffix(b)
        if truncated && sa == nil { return true }
        return sa == sb
    }

    private static func editDistance(_ a: String, _ b: String, limit: Int = 2) -> Int {
        let ca = Array(a), cb = Array(b)
        if Swift.abs(ca.count - cb.count) > limit { return limit + 1 }
        guard !ca.isEmpty, !cb.isEmpty else { return max(ca.count, cb.count) }
        var prev = Array(0...cb.count)
        for (i, charA) in ca.enumerated() {
            var curr = [i + 1] + Array(repeating: 0, count: cb.count)
            var rowMin = curr[0]
            for (j, charB) in cb.enumerated() {
                let cost = charA == charB ? 0 : 1
                curr[j + 1] = min(prev[j + 1] + 1, curr[j] + 1, prev[j] + cost)
                rowMin = min(rowMin, curr[j + 1])
            }
            if rowMin > limit { return limit + 1 }
            prev = curr
        }
        return prev[cb.count]
    }

    private static func candidates(for draft: HoldingDraft, in holdings: [Holding]) -> [Holding] {
        let sameCurrency = holdings
            .filter { ($0.asset?.currencyCode ?? "CNY").uppercased() == draft.platform.currencyCode }
            .sorted { $0.isActive && !$1.isActive }
        if !sameCurrency.isEmpty { return sameCurrency }
        return holdings.sorted { $0.isActive && !$1.isActive }
    }

    private static func normalizedAssetNames(_ holding: Holding) -> [String] {
        guard let asset = holding.asset else { return [] }
        var list = [normalizeName(asset.name)]
        if let custom = asset.customName, !custom.trimmingCharacters(in: .whitespaces).isEmpty {
            let normCustom = normalizeName(custom)
            if !normCustom.isEmpty && !list.contains(normCustom) { list.append(normCustom) }
        }
        return list.filter { !$0.isEmpty }
    }

    static func match(draft: HoldingDraft, in holdings: [Holding]) -> Holding? {
        let pool = candidates(for: draft, in: holdings)
        let allSorted = holdings.sorted { $0.isActive && !$1.isActive }

        if let code = draft.code?.trimmingCharacters(in: .whitespaces), !code.isEmpty {
            if let byCode = pool.first(where: { ($0.asset?.symbol ?? "").caseInsensitiveCompare(code) == .orderedSame }) {
                return byCode
            }
            let cross = allSorted.filter { ($0.asset?.symbol ?? "").caseInsensitiveCompare(code) == .orderedSame }
            if cross.count == 1 { return cross[0] }
        }

        let wasTruncated = draft.name.contains("...") || draft.name.contains("…")
        let target = normalizeName(draft.name)
        guard !target.isEmpty else { return nil }

        if let exact = pool.first(where: { normalizedAssetNames($0).contains(target) }) {
            return exact
        }
        let crossExact = allSorted.filter { normalizedAssetNames($0).contains(target) }
        if crossExact.count == 1 { return crossExact[0] }

        if wasTruncated, target.count >= 5 {
            let prefixMatches = pool.filter { h in
                h.isActive && normalizedAssetNames(h).contains {
                    $0.hasPrefix(target) && shareClassesCompatible(target, $0, truncated: true)
                }
            }
            if prefixMatches.count == 1 { return prefixMatches[0] }
        }

        if target.count >= 6 {
            let targetDigits = digits(target)
            let near = pool.filter { h in
                h.isActive && normalizedAssetNames(h).contains { cand in
                    cand.last == target.last
                        && digits(cand) == targetDigits
                        && shareClassesCompatible(target, cand)
                        && editDistance(target, cand, limit: 1) == 1
                }
            }
            if near.count == 1 { return near[0] }
        }

        return nil
    }

    nonisolated static func digits(_ text: String) -> String {
        text.filter(\.isASCII).filter(\.isNumber)
    }

    static func suggest(draft: HoldingDraft, in holdings: [Holding]) -> Holding? {
        if match(draft: draft, in: holdings) != nil { return nil }
        let target = normalizeName(draft.name)
        guard !target.isEmpty else { return nil }
        let pool = candidates(for: draft, in: holdings).filter(\.isActive)
        if let sub = pool.first(where: { holding in
            normalizedAssetNames(holding).contains { candidate in
                candidate.count >= 4 && candidate != target && (candidate.contains(target) || target.contains(candidate))
            }
        }) {
            return sub
        }
        if target.count >= 5 {
            return pool.first { holding in
                normalizedAssetNames(holding).contains { candidate in
                    candidate != target && editDistance(target, candidate, limit: 2) <= 2
                }
            }
        }
        return nil
    }

    struct CommitStats {
        var created = 0
        var updated = 0
        var snapshots = 0
        var snapshotUpdates = 0
        var closed = 0
    }

    func commit(into context: ModelContext) {
        phase = .saving
        do {
            let stats = try performCommit(into: context)
            savedSummary = "\(stats.created) new holding\(stats.created == 1 ? "" : "s"), \(stats.updated) updated · \(stats.snapshots) valuation\(stats.snapshots == 1 ? "" : "s") saved"
                + (stats.snapshotUpdates > 0 ? " (\(stats.snapshotUpdates) same-day updated in place)" : "")
                + (stats.closed > 0 ? " · \(stats.closed) marked as sold" : "")
            phase = .done
        } catch {
            context.rollback()
            phase = .failed("Nothing was saved. \(error.localizedDescription)")
        }
    }

    static let defaultAccountName = ScreenshotPlatform.alipay.accountName

    nonisolated static func normalizeAccountKey(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private func performCommit(into context: ModelContext) throws -> CommitStats {
        var stats = CommitStats()
        let calendar = Calendar.current

        let allAccounts = try context.fetch(FetchDescriptor<Account>())
        var accounts: [ScreenshotPlatform: Account] = [:]
        func destinationAccount(_ platform: ScreenshotPlatform) -> Account {
            if let cached = accounts[platform] { return cached }
            let key = Self.normalizeAccountKey(platform.accountName)
            let account = allAccounts.first(where: {
                $0.kind == platform.accountKind && Self.normalizeAccountKey($0.name) == key
            }) ?? {
                let created = Account(name: platform.accountName, kind: platform.accountKind,
                                      currencyCode: platform.currencyCode, source: platform.source)
                context.insert(created)
                return created
            }()
            accounts[platform] = account
            return account
        }

        var records: [ScreenshotPlatform: (record: ImportRecord, stats: CommitStats)] = [:]
        func record(_ platform: ScreenshotPlatform) -> ImportRecord {
            if let existing = records[platform] { return existing.record }
            let created = ImportRecord(source: platform.source,
                                       fileName: "\(platform.displayName) screenshot · \(Fmt.dateMedium.string(from: valuationDate))")
            context.insert(created)
            records[platform] = (created, CommitStats())
            return created
        }

        let allHoldings = try context.fetch(FetchDescriptor<Holding>())
        let allAssets = try context.fetch(FetchDescriptor<Asset>())

        func decimal(_ text: String) -> Decimal? {
            let t = text.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { return nil }
            return AlipayScreenshotParser.extractNumber(t)?.value
        }

        for edited in holdings where edited.include {
            let platform = edited.platform
            let currency = edited.effectiveCurrencyCode
            let name = edited.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            let code = edited.code.trimmingCharacters(in: .whitespaces)
            let marketValue = decimal(edited.marketValue)
            let quantity = decimal(edited.quantity)
            let nav = decimal(edited.unitNAV)
            let cost = decimal(edited.costBasis)
            let profit = decimal(edited.profit)
            let rate = decimal(edited.returnRatePercent)

            let matchedExisting = edited.matchedHoldingID.flatMap { id in allHoldings.first { $0.id == id } }
            if creationLocked && matchedExisting == nil {
                continue
            }

            let effectiveQuantity = quantity ?? matchedExisting?.quantity
            guard marketValue != nil || (effectiveQuantity != nil && nav != nil) else { continue }
            let effectiveValue = marketValue ?? ((effectiveQuantity ?? 0) * (nav ?? 0))
            guard effectiveValue >= 0 else { continue }

            let importRecord = record(platform)
            var local = records[platform]?.stats ?? CommitStats()

            let holding: Holding
            if let matched = matchedExisting {
                holding = matched
                matched.isActive = true
                if !code.isEmpty, let asset = matched.asset, asset.symbol.isEmpty {
                    asset.symbol = code
                }
                local.updated += 1
            } else {
                let sameCurrency = allAssets.filter { $0.currencyCode.uppercased() == currency }
                let asset: Asset
                if !code.isEmpty, let byCode = sameCurrency.first(where: { $0.symbol.caseInsensitiveCompare(code) == .orderedSame }) {
                    asset = byCode
                } else if let byName = sameCurrency.first(where: { Self.normalizeName($0.name) == Self.normalizeName(name) }) {
                    asset = byName
                } else {
                    let assetClass = platform == .binance
                        ? BinanceScreenshotParser.assetClass(name: name, code: code)
                        : AssetClass.guessFund(name: name)
                    asset = Asset(name: name, symbol: code, assetClass: assetClass, currencyCode: currency)
                    context.insert(asset)
                }
                let account = destinationAccount(platform)
                let inAccount = asset.holdings.filter { $0.account?.id == account.id }
                if let existing = inAccount.first(where: \.isActive) ?? inAccount.first {
                    holding = existing
                    existing.isActive = true
                    local.updated += 1
                } else {
                    let created = Holding(asset: nil, account: nil, source: platform.source)
                    context.insert(created)
                    created.asset = asset
                    created.account = account
                    holding = created
                    local.created += 1
                }
            }

            if let quantity { holding.quantity = quantity }
            if let cost { holding.costBasis = cost }
            holding.lastUpdated = Date()

            if let sameDay = holding.snapshots.first(where: { calendar.isDate($0.date, inSameDayAs: valuationDate) }) {
                sameDay.marketValue = effectiveValue
                if let effectiveQuantity { sameDay.quantity = effectiveQuantity }
                if let nav { sameDay.unitNAV = nav }
                if let cost { sameDay.costBasis = cost }
                if let profit { sameDay.unrealizedPL = profit }
                if let rate { sameDay.returnRate = rate / 100 }
                sameDay.sourceRaw = platform.source.rawValue
                local.snapshotUpdates += 1
            } else {
                let snap = HoldingSnapshot(holding: nil, date: valuationDate,
                                           marketValue: effectiveValue,
                                           quantity: effectiveQuantity, unitNAV: nav, costBasis: cost,
                                           unrealizedPL: profit,
                                           returnRate: rate.map { $0 / 100 },
                                           source: platform.source)
                context.insert(snap)
                snap.holding = holding
                snap.importRecord = importRecord
                local.snapshots += 1
            }

            if let nav, let asset = holding.asset {
                let hasSameDay = asset.prices.contains { calendar.isDate($0.date, inSameDayAs: valuationDate) }
                if !hasSameDay {
                    let pp = PricePoint(asset: nil, date: valuationDate, price: nav,
                                        currencyCode: asset.currencyCode, source: platform.source)
                    context.insert(pp)
                    pp.asset = asset
                }
            }
            records[platform] = (importRecord, local)
        }

        for (platform, entry) in records {
            let (importRecord, local) = entry
            stats.created += local.created
            stats.updated += local.updated
            stats.snapshots += local.snapshots
            stats.snapshotUpdates += local.snapshotUpdates

            importRecord.inserted = local.snapshots
            importRecord.skipped = local.snapshotUpdates
            importRecord.summary = "\(local.snapshots) valuations · \(local.created) new holdings · \(local.updated) updated"
            importRecord.status = .success

            let sourceRaw = platform.source.rawValue
            let stateFetch = FetchDescriptor<ImportSourceState>(predicate: #Predicate { $0.sourceRaw == sourceRaw })
            let state = (try? context.fetch(stateFetch))?.first ?? {
                let s = ImportSourceState(source: platform.source)
                context.insert(s)
                return s
            }()
            state.lastSuccessAt = Date()
            state.totalRecords += local.snapshots
            state.lastMessage = importRecord.summary
            state.isConnected = true
            state.updatedAt = Date()
        }

        let updatedIDs = matchedHoldingIDs
        for item in missing where item.close && !updatedIDs.contains(item.id) {
            guard let holding = allHoldings.first(where: { $0.id == item.id }) else { continue }
            holding.close(on: valuationDate, source: holding.source, in: context, calendar: calendar)
            stats.closed += 1
        }

        try context.save()
        return stats
    }
}
