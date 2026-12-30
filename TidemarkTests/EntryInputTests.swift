import XCTest
@testable import Tidemark

final class EntryInputTests: XCTestCase {
    private func type(_ keys: [String]) -> String {
        var expression = ""
        for key in keys { EntryInput.press(key, on: &expression) }
        return expression
    }

    func testPrecedenceAndRounding() {
        XCTAssertEqual(EntryInput.evaluate("12+3×4"), 24)
        XCTAssertEqual(EntryInput.evaluate("10÷3"), Decimal(string: "3.33"))
        XCTAssertNil(EntryInput.evaluate("5−5"))
        XCTAssertNil(EntryInput.evaluate("5÷0"))
    }

    func testKeys() {
        XCTAssertEqual(type(["+×", "1", "2", ".", "3", "4", "5"]), "12.34")
        XCTAssertEqual(type(["5", "+×", "+×"]), "5×")
        XCTAssertEqual(type(["5", "+×", "−÷"]), "5−")
        XCTAssertEqual(type([".", "5"]), "0.5")
        XCTAssertEqual(type(["0", "7"]), "7")
        XCTAssertEqual(type(["8", "−", "⌫"]), "8")
        XCTAssertEqual(type(["8", "+", "×"]), "8×")
    }

    func testEditingReplacesOnFirstDigit() {
        let input = EntryInput()
        input.set(amount: 35.5)
        input.replacesOnType = true
        input.press("1")
        input.press("2")
        XCTAssertEqual(input.expression, "12")
        input.set(amount: 35.5)
        input.replacesOnType = true
        input.press("+")
        input.press("2")
        XCTAssertEqual(input.expression, "35.5+2")
        XCTAssertEqual(input.amount, Decimal(string: "37.5"))
    }

    func testLiveDisplayAndPrivacyBypass() {
        let savedHidden = Fmt.amountsHidden
        defer { Fmt.amountsHidden = savedHidden }
        Fmt.amountsHidden = true

        let input = EntryInput()
        XCTAssertEqual(input.formattedDisplay(currency: "CNY"), "¥0.00")
        input.press("1"); input.press("2")
        XCTAssertEqual(input.formattedDisplay(currency: "CNY"), "¥12")
        input.press(".")
        XCTAssertEqual(input.formattedDisplay(currency: "CNY"), "¥12.")
        input.press("0")
        XCTAssertEqual(input.formattedDisplay(currency: "CNY"), "¥12.0")
        input.press("5")
        XCTAssertEqual(input.formattedDisplay(currency: "CNY"), "¥12.05")

        input.expression = "10−20"
        XCTAssertEqual(input.signedAmount, -10)
        XCTAssertEqual(input.formattedDisplay(currency: "CNY"), "-¥10.00")
        input.expression = "5÷0"
        XCTAssertEqual(input.formattedDisplay(currency: "CNY"), "¥—")
    }

    func testIntegerDigitCap() {
        var expr = ""
        for _ in 0..<15 { EntryInput.press("9", on: &expr) }
        XCTAssertEqual(expr.count, 10)
    }

    func testZeroNegativeAndHighPrecisionQuantitySupport() {
        let input = EntryInput()
        input.pressKey("0", maxDecimals: 2, allowsNegative: false)
        XCTAssertNil(input.value(allowsZero: false))
        XCTAssertEqual(input.value(allowsZero: true), 0)

        input.set(amount: 120)
        input.pressKey("±", maxDecimals: 2, allowsNegative: true)
        XCTAssertFalse(input.hasPendingOperation)
        XCTAssertEqual(input.value(allowsZero: true, allowsNegative: true), -120)
        XCTAssertEqual(input.formattedValue(currency: "CNY"), "-¥120")

        let qty = EntryInput()
        for k in ["0", ".", "5", "2", "7", "8", "6", "5"] {
            qty.pressKey(k, maxDecimals: 6, allowsNegative: false)
        }
        XCTAssertEqual(qty.value(allowsZero: false, maxDecimals: 6), Decimal(string: "0.527865"))

        XCTAssertGreaterThan(L10n.zh.count, 100)
        XCTAssertGreaterThan(L10n.es.count, 100)
    }
}
