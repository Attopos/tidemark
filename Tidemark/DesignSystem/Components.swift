import SwiftUI

struct MoneyText: View {
    @Environment(\.amountsHidden) private var amountsHidden
    let amount: Decimal
    let code: String
    var font: Font = DS.moneyMedium
    var color: Color = DS.textPrimary
    var showSign = false
    var compact = false
    var wholeDigits = false

    init(_ amount: Decimal, _ code: String, font: Font = DS.moneyMedium,
         color: Color = DS.textPrimary, showSign: Bool = false,
         compact: Bool = false, wholeDigits: Bool = false) {
        self.amount = amount
        self.code = code
        self.font = font
        self.color = color
        self.showSign = showSign
        self.compact = compact
        self.wholeDigits = wholeDigits
    }

    var body: some View {
        let _ = amountsHidden
        Text(compact ? Fmt.moneyCompact(amount, code) : Fmt.money(amount, code, showSign: showSign, wholeDigits: wholeDigits))
            .font(font)
            .foregroundStyle(color)
    }
}

struct AccentButtonStyle: ButtonStyle {
    var prominent = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium).monospacedDigit())
            .lineLimit(1)
            .foregroundStyle(prominent ? DS.heroInk : DS.accentText)
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .background(prominent ? DS.accent : DS.accentDark)
            .clipShape(Capsule())
            .opacity(!isEnabled ? 0.42 : (configuration.isPressed ? 0.75 : 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .regular).monospacedDigit())
            .lineLimit(1)
            .foregroundStyle(DS.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7.5)
            .background(DS.bgElevated)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(DS.border, lineWidth: 1))
            .opacity(!isEnabled ? 0.42 : (configuration.isPressed ? 0.72 : 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PressOpacityButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(!isEnabled ? 0.4 : (configuration.isPressed ? 0.65 : 1))
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RowPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? DS.tile.opacity(0.65) : Color.clear)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: sin(animatableData * .pi * 4) * 7, y: 0))
    }
}

struct DataQualityIssue: Identifiable {
    enum Severity { case info, warning }
    let id = UUID()
    let severity: Severity
    let icon: String
    let message: String

    init(severity: Severity, icon: String, message: String) {
        self.severity = severity
        self.icon = icon
        self.message = message
    }
}

struct IssueBanner: View {
    let issue: DataQualityIssue
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: issue.icon)
                .font(.system(size: 14.5).monospacedDigit())
                .foregroundStyle(issue.severity == .warning ? DS.warning : DS.finBlue)
            Text(issue.message)
                .font(DS.caption)
                .foregroundStyle(DS.textSecondary)
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background((issue.severity == .warning ? DS.warning : DS.finBlue).opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous)
                .strokeBorder((issue.severity == .warning ? DS.warning : DS.finBlue).opacity(0.25), lineWidth: 1)
        )
    }
}

extension View {
    @ViewBuilder
    func editorSheet(width: CGFloat) -> some View {
        #if os(macOS)
        self.padding(24)
            .frame(width: width)
            .background(DS.panel)
        #else
        ScrollView {
            self.padding(.horizontal, DS.phoneMargin)
                .padding(.top, DS.phoneTopMargin)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .background(DS.panel)
        #endif
    }

    func onOpenGesture(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onTapGesture(count: 2, perform: action)
        #else
        onTapGesture(perform: action)
        #endif
    }
}

extension View {
    func integerKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }

    func amountKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }

    func signedAmountKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numbersAndPunctuation)
        #else
        self
        #endif
    }
}

struct AmountsLabel: View {
    let title: String
    var color: Color = DS.textSecondary
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: size, weight: .regular).monospacedDigit())
                .foregroundStyle(color)
            AmountsEye(size: size - 1)
        }
    }
}

struct AmountsEye: View {
    @Environment(AppState.self) private var app
    var size: CGFloat = 15

    var body: some View {
        Button {
            Haptics.light()
            app.amountsHidden.toggle()
        } label: {
            Image(systemName: app.amountsHidden ? "eye.slash" : "eye")
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(DS.textSecondary)
                .frame(width: 34, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle())
        .accessibilityLabel(app.amountsHidden ? tr("Show amounts") : tr("Hide amounts"))
    }
}

struct AmountsToggle: View {
    @Binding var hidden: Bool

    var body: some View {
        Button {
            Haptics.light()
            hidden.toggle()
        } label: {
            Image(systemName: hidden ? "eye.slash" : "eye")
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(DS.textSecondary)
                .frame(width: 32, height: 32)
                .background(DS.tile)
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressOpacityButtonStyle())
        .help(hidden ? tr("Show amounts") : tr("Hide amounts"))
    }
}

struct FloatingAddButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 23, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.ink)
                .frame(width: 56, height: 56)
                .background(DS.accent)
                .clipShape(Circle())
                .shadow(color: DS.accent.opacity(0.35), radius: 12, y: 5)
                .contentShape(Circle())
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.92))
        .accessibilityLabel(tr("Add record"))
        .help(tr("Add record"))
    }
}
