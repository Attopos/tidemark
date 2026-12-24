import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        #if canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
        #else
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #endif
    }
}

#if canImport(UIKit) && !canImport(AppKit)
extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255.0, green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(hex & 0xFF) / 255.0, alpha: 1)
    }
}
#endif

#if canImport(AppKit)
extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1
        )
    }
}
#endif

enum DS {
    static let bgPrimary    = Color(light: 0xF5F4F7, dark: 0x0C0B0E)
    static let bgSecondary  = Color(light: 0xFFFFFF, dark: 0x161519)
    static let bgElevated   = Color(light: 0xEEECEF, dark: 0x211F25)

    static let accent       = Color(hex: 0xD93B86)
    static let selection    = Color(light: 0xFFFFFF, dark: 0x33303A)
    static let accentDark   = Color(light: 0xFBE4EE, dark: 0x38192A)
    static let accentText   = Color(light: 0xC0306B, dark: 0xF06EA0)

    static let textPrimary  = Color(light: 0x141217, dark: 0xF5F4F7)
    static let textSecondary = Color(light: 0x5E5A64, dark: 0x9B97A2)
    static let textTertiary = Color(light: 0x8E8A95, dark: 0x6A6672)

    static let border       = Color(light: 0xE4E2E8, dark: 0x2B2832)

    static let finBlue      = Color(light: 0x5E5A64, dark: 0xB5B1BB)
    static let positive     = Color(light: 0x0A875C, dark: 0x3DD9A0)
    static let negative     = Color(hex: 0xD93B86)
    static let warning      = Color(light: 0xC47F00, dark: 0xF5B83D)

    static let categorical: [Color] = [
        Color(hex: 0xD93B86), Color(hex: 0xC9C5CF), Color(hex: 0xC4276A),
        Color(hex: 0x8E8A96), Color(hex: 0xFFB8D4), Color(hex: 0x5F5B66), Color(hex: 0x7A2350),
    ]
    static let categoricalOther = Color(hex: 0x4A4750)

    static func categoryColor(_ index: Int) -> Color {
        index >= 0 && index < categorical.count ? categorical[index] : categoricalOther
    }

    static let heroInk = Color.white
    static let heroInkSecondary = Color.white.opacity(0.75)

    static let radiusCard: CGFloat = 20
    static let radiusInner: CGFloat = 12
    static let radiusControl: CGFloat = 8
    static let cardRadius: CGFloat = 20
    static let smallRadius: CGFloat = 12
    static let pagePadding: CGFloat = 28
    static let cardPadding: CGFloat = 18
    static let gridGap: CGFloat = 14

    static func editorial(_ size: CGFloat = 38) -> Font {
        .system(size: size, weight: .semibold).monospacedDigit()
    }
    static let sectionTitle = Font.system(size: 16, weight: .semibold).monospacedDigit()
    static let label = Font.system(size: 13, weight: .regular).monospacedDigit()
    static let body = Font.system(size: 15, weight: .regular).monospacedDigit()
    static let caption = Font.system(size: 13, weight: .regular).monospacedDigit()

    static func money(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
    static let moneyHero = money(36, weight: .semibold)
    static let moneyLarge = money(28, weight: .semibold)
    static let moneyMedium = money(18, weight: .medium)
    static let moneySmall = money(15, weight: .medium)
    static let moneyTable = money(15, weight: .medium)
}

struct SurfaceCard: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var radius: CGFloat = DS.radiusCard
    var fill: Color = DS.panel

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.075) : Color.black.opacity(0.06),
                    lineWidth: 0.5
                )
            )
            .shadow(color: colorScheme == .dark ? .clear : Color.black.opacity(0.04), radius: 12, y: 3)
    }
}

struct Hairline: View {
    var inset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(DS.border.opacity(0.6))
            .frame(height: 0.5)
            .padding(.leading, inset)
    }
}

extension View {
    func surfaceCard(radius: CGFloat = DS.radiusCard, fill: Color = DS.panel) -> some View {
        modifier(SurfaceCard(radius: radius, fill: fill))
    }
}

enum Haptics {
    @MainActor static func light() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    @MainActor static func medium() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }

    @MainActor static func selection() {
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    @MainActor static func success() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    @MainActor static func warning() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }
}

private struct AmountsHiddenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var amountsHidden: Bool {
        get { self[AmountsHiddenKey.self] }
        set { self[AmountsHiddenKey.self] = newValue }
    }
}

enum Fmt {
    static let currencySymbols: [String: String] = [
        "CNY": "¥", "USD": "$", "EUR": "€", "GBP": "£", "JPY": "JP¥",
        "HKD": "HK$", "THB": "฿", "KRW": "₩", "VND": "₫", "TWD": "NT$",
        "SGD": "S$", "AUD": "A$", "CAD": "C$", "CHF": "Fr", "GEL": "₾",
        "TRY": "₺", "EGP": "E£", "USDT": "USDT ", "USDC": "USDC ",
    ]

    static func symbol(for code: String) -> String {
        currencySymbols[code.uppercased()] ?? "\(code.uppercased()) "
    }

    private static let groupedFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    private static let wholeFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 0
        return f
    }()

    private static let quantityFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 6
        return f
    }()

    nonisolated(unsafe) static var amountsHidden = false

    static func money(_ amount: Decimal, _ code: String, showSign: Bool = false, wholeDigits: Bool = false, maskable: Bool = true) -> String {
        if maskable && amountsHidden { return privacyMask }
        let number = NSDecimalNumber(decimal: abs(amount))
        let formatter = wholeDigits ? wholeFormatter : groupedFormatter
        let digits = formatter.string(from: number) ?? "\(number)"
        let sign = amount < 0 ? "-" : (showSign && amount > 0 ? "+" : "")
        return "\(sign)\(symbol(for: code))\(digits)"
    }

    static func moneyCompact(_ amount: Decimal, _ code: String) -> String {
        if amountsHidden { return privacyMask }
        let value = (amount as NSDecimalNumber).doubleValue
        let sign = value < 0 ? "-" : ""
        let magnitude = Swift.abs(value)
        let sym = symbol(for: code)
        switch magnitude {
        case 1_000_000...:
            return "\(sign)\(sym)\(String(format: "%.2fM", magnitude / 1_000_000))"
        case 10_000...:
            return "\(sign)\(sym)\(String(format: "%.1fk", magnitude / 1_000))"
        case 1_000...:
            return "\(sign)\(sym)\(String(format: "%.2fk", magnitude / 1_000))"
        default:
            return "\(sign)\(sym)\(String(format: magnitude == magnitude.rounded() ? "%.0f" : "%.2f", magnitude))"
        }
    }

    static func quantity(_ value: Decimal) -> String {
        quantityFormatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }

    static func percent(_ fraction: Double, decimals: Int = 1, showSign: Bool = true) -> String {
        let sign = fraction < 0 ? "-" : (showSign && fraction > 0 ? "+" : "")
        return "\(sign)\(String(format: "%.\(decimals)f", Swift.abs(fraction) * 100))%"
    }

    static let dateMedium: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d, yyyy"
        return f
    }()
    static let dateShort: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()
    static let dateTime: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d, yyyy HH:mm"
        return f
    }()
    static let monthShort: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM"
        return f
    }()
    static let monthYear: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM yyyy"
        return f
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    static func compactDate(_ date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return tr("Today") }
        if calendar.isDateInYesterday(date) { return tr("Yesterday") }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        let locale = L10n.current.locale
        if sameYear { return date.formatted(.dateTime.month(.abbreviated).day().locale(locale)) }
        return date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
    }

    static func localizedDateTime(_ date: Date) -> String {
        date.formatted(.dateTime.year().month(.abbreviated).day().hour().minute().locale(L10n.current.locale))
    }

    static func relative(_ date: Date) -> String {
        relativeFormatter.locale = L10n.current.locale
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    static let privacyMask = "•••••"
}

@inline(__always) func abs(_ d: Decimal) -> Decimal { d < 0 ? -d : d }

extension Decimal {
    var doubleValue: Double { (self as NSDecimalNumber).doubleValue }
    var isPositive: Bool { self > 0 }
    func rounded(_ scale: Int) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }
}
