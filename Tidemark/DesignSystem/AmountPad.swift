import SwiftUI

extension EntryInput {
    var hasPendingOperation: Bool {
        let body = expression.hasPrefix("−") ? expression.dropFirst() : Substring(expression)
        return body.contains { Self.operators.contains($0) }
    }

    func value(allowsZero: Bool = false, allowsNegative: Bool = false, maxDecimals: Int = 2) -> Decimal? {
        guard let raw = Self.evaluateSignedPrecision(expression, scale: maxDecimals) else { return nil }
        if !allowsNegative && raw < 0 { return nil }
        if !allowsZero && raw == 0 { return nil }
        return raw
    }

    static func evaluateSignedPrecision(_ expression: String, scale: Int = 2) -> Decimal? {
        guard !expression.isEmpty else { return nil }
        let posix = Locale(identifier: "en_US_POSIX")
        var terms: [Decimal] = []
        var term: Decimal?
        var pendingProduct: Character?
        var sign: Decimal = 1
        var number = ""
        var sawNumber = false
        func takeNumber() -> Bool {
            guard !number.isEmpty else { return true }
            guard let value = Decimal(string: number, locale: posix) else { return false }
            sawNumber = true
            number = ""
            switch pendingProduct {
            case "×": term = (term ?? 0) * value
            case "÷": guard value != 0 else { return false }; term = (term ?? 0) / value
            default: term = sign * value
            }
            pendingProduct = nil
            return true
        }
        for character in expression {
            switch character {
            case "+", "−":
                guard takeNumber() else { return nil }
                if let term { terms.append(term) }
                term = nil
                sign = character == "+" ? 1 : -1
            case "×", "÷":
                guard takeNumber() else { return nil }
                pendingProduct = character
            default:
                number.append(character)
            }
        }
        guard takeNumber(), sawNumber else { return nil }
        if let term { terms.append(term) }
        return terms.reduce(0, +).rounded(scale)
    }

    func pressKey(_ key: String, maxDecimals: Int = 2, allowsNegative: Bool = false) {
        if key == "±" {
            guard allowsNegative else { return }
            replacesOnType = false
            if expression.hasPrefix("−") {
                expression.removeFirst()
            } else if expression.isEmpty {
                expression = "−"
            } else {
                expression = "−" + expression
            }
            return
        }
        if replacesOnType {
            replacesOnType = false
            if key == "." || key.allSatisfy(\.isWholeNumber) { expression = "" }
        }
        if maxDecimals == 2 {
            Self.press(key, on: &expression)
            return
        }
        let currentNumber = expression.split(whereSeparator: { Self.operators.contains($0) }).last.map(String.init) ?? ""
        let atStart = expression.last.map { Self.operators.contains($0) } ?? true
        switch key {
        case "⌫":
            if !expression.isEmpty { expression.removeLast() }
        case "+×", "−÷", "+", "−", "×", "÷":
            Self.press(key, on: &expression)
        case ".":
            if atStart { expression += "0." }
            else if !currentNumber.contains(".") { expression.append(".") }
        default:
            if !atStart, let dot = currentNumber.firstIndex(of: ".") {
                if currentNumber.distance(from: dot, to: currentNumber.endIndex) > maxDecimals { return }
            } else if !atStart && currentNumber.count >= 10 {
                return
            }
            if !atStart && currentNumber == "0" { expression.removeLast() }
            expression.append(key)
        }
    }

    func set(amount: Decimal?, scale: Int = 2) {
        guard let amount else {
            expression = ""
            return
        }
        let rounded = amount.rounded(scale)
        let str = NSDecimalNumber(decimal: abs(rounded)).stringValue
        expression = rounded < 0 ? "−" + str : str
    }

    func formattedValue(currency: String, plainNumber: Bool = false, maxDecimals: Int = 2) -> String {
        if plainNumber || currency.isEmpty {
            if expression.isEmpty { return "0" }
            if expression == "−" { return "-0" }
            if hasPendingOperation {
                if let total = Self.evaluateSignedPrecision(expression, scale: maxDecimals) {
                    return Fmt.quantity(total)
                }
                return "—"
            }
            let negative = expression.hasPrefix("−")
            let body = negative ? String(expression.dropFirst()) : expression
            let parts = body.split(separator: ".", omittingEmptySubsequences: false)
            let whole = String(parts.first ?? "0")
            let grouped: String
            if let dec = Decimal(string: whole, locale: Locale(identifier: "en_US_POSIX")) {
                grouped = Fmt.quantity(dec)
            } else {
                grouped = whole.isEmpty ? "0" : whole
            }
            let prefix = negative ? "-" : ""
            if parts.count > 1 { return "\(prefix)\(grouped).\(parts[1])" }
            return "\(prefix)\(grouped)"
        }
        if expression == "−" { return "-\(Fmt.money(0, currency, maskable: false))" }
        if !hasPendingOperation && expression.hasPrefix("−") {
            let body = String(expression.dropFirst())
            let parts = body.split(separator: ".", omittingEmptySubsequences: false)
            let wholeDigits = String(parts.first ?? "")
            let groupedWhole: String
            if let decimal = Decimal(string: wholeDigits, locale: Locale(identifier: "en_US_POSIX")) {
                groupedWhole = Fmt.money(decimal, currency, wholeDigits: true, maskable: false)
            } else {
                groupedWhole = "\(Fmt.symbol(for: currency))\(wholeDigits)"
            }
            if parts.count > 1 { return "-\(groupedWhole).\(parts[1])" }
            return "-\(groupedWhole)"
        }
        return formattedDisplay(currency: currency)
    }
}

struct AmountPad<Accessory: View>: View {
    @Bindable var input: EntryInput
    var currency: String = "CNY"
    var plainNumber: Bool = false
    var maxDecimals: Int = 2
    var allowsZero: Bool = false
    var allowsNegative: Bool = false
    var allowsEmpty: Bool = false
    var amountColor: Color = DS.textPrimary
    var doneTitle: String = tr("Done")
    var hint: String? = nil
    var shakeTrigger: CGFloat = 0
    @ViewBuilder var accessory: Accessory
    let onCommit: (Decimal?) -> Void

    @FocusState private var padFocused: Bool

    private var thirdActionKey: String {
        allowsNegative ? "±" : "clear"
    }

    private var rows: [[String]] {
        [["1", "2", "3", "+×"],
         ["4", "5", "6", "−÷"],
         ["7", "8", "9", thirdActionKey],
         [".", "0", "⌫", "done"]]
    }

    private var keyHeight: CGFloat {
        #if os(iOS)
        48
        #else
        44
        #endif
    }

    var body: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(input.formattedValue(currency: currency, plainNumber: plainNumber, maxDecimals: maxDecimals))
                        .font(DS.money(34, weight: .semibold))
                        .tracking(-0.6)
                        .foregroundStyle(amountColor)
                        .padding(.horizontal, input.replacesOnType ? 8 : 0)
                        .padding(.vertical, input.replacesOnType ? 2 : 0)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(input.replacesOnType ? DS.accentDark.opacity(0.6) : .clear)
                        )
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.18), value: input.expression)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .layoutPriority(1)
                    Spacer(minLength: 8)
                    if input.hasPendingOperation {
                        Text(input.expression)
                            .font(.system(size: 14).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    } else if !input.expression.isEmpty && allowsNegative {
                        Button {
                            Haptics.light()
                            input.replacesOnType = false
                            input.expression = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(DS.textTertiary)
                        }
                        .buttonStyle(PressOpacityButtonStyle())
                    }
                }
                .frame(height: 58)
                accessory
            }
            .padding(.horizontal, 16)
            .surfaceCard(radius: 18)
            .modifier(ShakeEffect(animatableData: shakeTrigger))
            .overlay(alignment: .top) {
                if let hint {
                    Label(hint, systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(DS.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(DS.bgPrimary))
                        .overlay(Capsule().strokeBorder(DS.warning.opacity(0.7), lineWidth: 1))
                        .offset(y: -14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            VStack(spacing: 6) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { keyButton($0) }
                    }
                }
            }
        }
        #if os(macOS)
        .focusable()
        .focusEffectDisabled()
        .focused($padFocused)
        .onAppear { padFocused = true }
        .onKeyPress(phases: .down) { press in
            if press.key == .return { handleDone(); return .handled }
            if press.key == .delete || press.key == .deleteForward {
                input.pressKey("⌫", maxDecimals: maxDecimals, allowsNegative: allowsNegative)
                return .handled
            }
            let map: [String: String] = ["+": "+", "-": "−", "*": "×", "x": "×", "/": "÷", ",": "."]
            let typed = press.characters
            if typed == "=" {
                if input.hasPendingOperation,
                   let evaluated = input.value(allowsZero: true, allowsNegative: allowsNegative, maxDecimals: maxDecimals) {
                    input.set(amount: evaluated, scale: maxDecimals)
                }
                return .handled
            }
            if typed == "c" || typed == "C" {
                input.replacesOnType = false
                input.expression = ""
                return .handled
            }
            if let symbol = map[typed] {
                if symbol == "−" && input.expression.isEmpty && allowsNegative {
                    input.pressKey("±", maxDecimals: maxDecimals, allowsNegative: allowsNegative)
                } else {
                    input.pressKey(symbol, maxDecimals: maxDecimals, allowsNegative: allowsNegative)
                }
                return .handled
            }
            if typed.count == 1, typed == "." || typed.first!.isWholeNumber {
                input.pressKey(typed, maxDecimals: maxDecimals, allowsNegative: allowsNegative)
                return .handled
            }
            return .ignored
        }
        #endif
    }

    private func handleDone() {
        if input.hasPendingOperation {
            if let evaluated = input.value(allowsZero: true, allowsNegative: allowsNegative, maxDecimals: maxDecimals) {
                input.set(amount: evaluated, scale: maxDecimals)
            } else {
                onCommit(nil)
            }
            return
        }
        if input.expression.isEmpty && allowsEmpty {
            onCommit(nil)
            return
        }
        if input.expression.isEmpty && allowsZero {
            onCommit(0)
            return
        }
        onCommit(input.value(allowsZero: allowsZero, allowsNegative: allowsNegative, maxDecimals: maxDecimals))
    }

    private func keyButton(_ key: String) -> some View {
        let isDone = key == "done"
        let isOperator = ["+×", "−÷", "clear", "±", "⌫"].contains(key)
        let opActive = (key == "+×" && (input.activeTrailingOperator == "+" || input.activeTrailingOperator == "×"))
            || (key == "−÷" && (input.activeTrailingOperator == "−" || input.activeTrailingOperator == "÷"))
        let fill: Color = isDone ? DS.accent : (opActive ? DS.accentDark : (isOperator ? DS.tile : DS.panel))
        let labelColor: Color = isDone ? DS.heroInk : (opActive ? DS.accentText : (isOperator ? DS.textSecondary : DS.textPrimary))

        return Button {
            Haptics.light()
            if isDone {
                handleDone()
            } else if key == "clear" {
                input.replacesOnType = false
                input.expression = ""
            } else {
                input.pressKey(key, maxDecimals: maxDecimals, allowsNegative: allowsNegative)
            }
        } label: {
            Group {
                switch key {
                case "⌫": Image(systemName: "delete.left").font(.system(size: 19, weight: .medium))
                case "+×": Text("+ ×")
                case "−÷": Text("− ÷")
                case "clear": Text("C")
                case "±": Text("±")
                case "done": Text(input.hasPendingOperation ? "=" : doneTitle)
                default: Text(key)
                }
            }
            .font(.system(size: isDone ? 16.5 : (isOperator ? 20 : 23),
                          weight: isDone ? .semibold : .medium).monospacedDigit())
            .foregroundStyle(labelColor)
            .frame(maxWidth: .infinity)
            .frame(height: keyHeight)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(!isDone && !isOperator ? DS.border.opacity(0.55) : .clear, lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.96))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                guard key == "⌫" else { return }
                Haptics.medium()
                input.replacesOnType = false
                input.expression = ""
            }
        )
    }
}

extension AmountPad where Accessory == EmptyView {
    init(input: EntryInput, currency: String = "CNY", plainNumber: Bool = false, maxDecimals: Int = 2,
         allowsZero: Bool = false, allowsNegative: Bool = false, allowsEmpty: Bool = false,
         amountColor: Color = DS.textPrimary, doneTitle: String = tr("Done"),
         hint: String? = nil, shakeTrigger: CGFloat = 0,
         onCommit: @escaping (Decimal?) -> Void) {
        self.input = input
        self.currency = currency
        self.plainNumber = plainNumber
        self.maxDecimals = maxDecimals
        self.allowsZero = allowsZero
        self.allowsNegative = allowsNegative
        self.allowsEmpty = allowsEmpty
        self.amountColor = amountColor
        self.doneTitle = doneTitle
        self.hint = hint
        self.shakeTrigger = shakeTrigger
        self.accessory = EmptyView()
        self.onCommit = onCommit
    }
}

struct AmountPadSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var subtitle: String? = nil
    var currency: String = "CNY"
    var plainNumber: Bool = false
    var maxDecimals: Int = 2
    var initial: Decimal? = nil
    var allowsZero: Bool = true
    var allowsNegative: Bool = false
    var allowsEmpty: Bool = false
    var amountColor: Color = DS.textPrimary
    let onSave: (Decimal?) -> Void

    @State private var input = EntryInput()
    @State private var hint: String?
    @State private var hintTask: Task<Void, Never>?
    @State private var shakeTrigger: CGFloat = 0

    var body: some View {
        VStack(spacing: 10) {
            ModalBar(title: title, subtitle: subtitle, leading: .close) {
                if allowsEmpty && !input.expression.isEmpty {
                    Button(tr("Clear")) {
                        Haptics.light()
                        onSave(nil)
                        dismiss()
                    }
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(DS.textSecondary)
                    .buttonStyle(PressOpacityButtonStyle())
                }
            }
            AmountPad(input: input, currency: currency, plainNumber: plainNumber, maxDecimals: maxDecimals,
                      allowsZero: allowsZero, allowsNegative: allowsNegative, allowsEmpty: allowsEmpty,
                      amountColor: amountColor, hint: hint, shakeTrigger: shakeTrigger) { result in
                if input.expression.isEmpty && allowsEmpty {
                    Haptics.success()
                    onSave(nil)
                    dismiss()
                } else if let result {
                    Haptics.success()
                    onSave(result)
                    dismiss()
                } else {
                    showHint(allowsZero ? tr("Enter a valid number") : tr("Enter a positive amount"))
                }
            }
            .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
            .padding(.bottom, 12)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 400, height: 430)
        #endif
        .onAppear {
            input.set(amount: initial, scale: maxDecimals)
            input.replacesOnType = !input.expression.isEmpty
        }
        .onChange(of: input.expression) { _, _ in
            if hint != nil {
                hintTask?.cancel()
                hint = nil
            }
        }
    }

    private func showHint(_ message: String) {
        Haptics.warning()
        hintTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            hint = message
            shakeTrigger += 1
        }
        hintTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { hint = nil }
        }
    }
}
