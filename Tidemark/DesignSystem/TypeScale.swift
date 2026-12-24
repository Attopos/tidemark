import SwiftUI

enum TS {
    #if os(iOS)
    private static let k: CGFloat = 1
    #else
    private static let k: CGFloat = 1.06
    #endif

    static let cardTitle = Font.system(size: 16 * k, weight: .semibold).monospacedDigit()
    static let title = Font.system(size: 15 * k, weight: .medium).monospacedDigit()
    static let body = Font.system(size: 14.5 * k, weight: .regular).monospacedDigit()
    static let label = Font.system(size: 13 * k, weight: .regular).monospacedDigit()
    static let caption = Font.system(size: 12 * k, weight: .regular).monospacedDigit()
    static let micro = Font.system(size: 10.5 * k, weight: .regular).monospacedDigit()

    static let hero = DS.money(34 * k, weight: .semibold)
    static let figure = DS.money(19 * k, weight: .semibold)
    static let rowFigure = DS.money(15.5 * k, weight: .medium)

    static let cardPadding: CGFloat = 16 * k
    static let cardRadius: CGFloat = DS.radiusCard
    static let cardSpacing: CGFloat = 12
    static let gridGap: CGFloat = 10
    static let rowInsetH: CGFloat = 16
    static let rowInsetV: CGFloat = 12
    static let rowIcon: CGFloat = 36 * k
}
