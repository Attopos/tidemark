import SwiftUI
#if os(iOS)
import UIKit
#endif

struct PageTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    #if os(iOS)
    static var size: CGFloat { 32 }
    static var pageTop: CGFloat { 0 }
    #else
    static var pageTop: CGFloat { 8 }
    #endif

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                #if os(iOS)
                .font(.system(size: Self.size, weight: .semibold).monospacedDigit())
                .tracking(-0.4)
                .padding(.leading, -TextMetrics.leftBearing(of: title, size: Self.size, weight: .semibold))
                #else
                .font(DS.title(28))
                .tracking(-0.3)
                #endif
                .foregroundStyle(DS.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 8)
            trailing
        }
        #if os(iOS)
        .frame(height: TextMetrics.lineHeight(size: Self.size, weight: .semibold))
        .padding(.top, DS.phoneTopMargin - TextMetrics.capInset(size: Self.size, weight: .semibold))
        #endif
    }
}

#if os(iOS)
enum TextMetrics {
    static func font(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
    }

    static func lineHeight(size: CGFloat, weight: UIFont.Weight) -> CGFloat { font(size: size, weight: weight).lineHeight }

    static func capInset(size: CGFloat, weight: UIFont.Weight) -> CGFloat {
        let font = font(size: size, weight: weight)
        return font.lineHeight - (-font.descender) - font.capHeight
    }

    static func leftBearing(of text: String, size: CGFloat, weight: UIFont.Weight) -> CGFloat {
        guard let first = text.first else { return 0 }
        let font = font(size: size, weight: weight) as CTFont
        var characters = Array(String(first).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count) else { return 0 }
        let bounds = CTFontGetBoundingRectsForGlyphs(font, .horizontal, glyphs, nil, glyphs.count)
        return max(0, min(bounds.minX, 4))
    }
}
#endif

extension PageTitle where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        self.trailing = EmptyView()
    }
}

struct RoundIconButton: View {
    let symbol: String
    var size: CGFloat = 34
    var active = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            RoundIcon(symbol: symbol, size: size, active: active)
                .frame(minWidth: max(size, 34), minHeight: max(size, 36))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle())
    }
}

struct RoundIcon: View {
    let symbol: String
    var size: CGFloat = 34
    var active = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold).monospacedDigit())
            .foregroundStyle(active ? DS.ink : DS.textPrimary)
            .frame(width: size, height: size)
            .background(active ? DS.accent : DS.tile)
            .clipShape(Circle())
            .contentShape(Circle())
    }
}
