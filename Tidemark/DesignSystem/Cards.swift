import SwiftUI

struct PhoneCard<Accessory: View, Content: View>: View {
    static var twoColumns: [GridItem] { [GridItem(.flexible(), spacing: TS.gridGap), GridItem(.flexible(), spacing: TS.gridGap)] }

    let title: String
    var icon: String = ""
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(title)
                    .font(TS.cardTitle)
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
                accessory
            }
            .frame(minHeight: 28)
            content
        }
        .padding(TS.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(radius: DS.radiusCard)
    }
}

extension PhoneCard where Accessory == EmptyView {
    init(title: String, icon: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.accessory = EmptyView()
        self.content = content()
    }
}

struct PhoneChip: View {
    let text: String
    var symbol: String? = "arrow.left.arrow.right"
    var active = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 4) {
                Text(text)
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 10, weight: .medium).monospacedDigit())
                }
            }
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(active ? DS.accentText : DS.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .background(active ? DS.accentDark : DS.tile)
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressOpacityButtonStyle())
    }
}

struct HeroCard<Figures: View>: View {
    @Environment(\.amountsHidden) private var amountsHidden
    let label: String
    var labelColor: Color = DS.textSecondary
    let value: String
    @ViewBuilder var figures: Figures

    var body: some View {
        let _ = amountsHidden
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                AmountsLabel(title: label, color: labelColor, size: 13.5)
                Text(value)
                    .font(TS.hero)
                    .tracking(-0.6)
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Hairline()
            HStack(spacing: 16) { figures }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(radius: DS.radiusCard)
    }
}

struct InlineFigure: View {
    let label: String
    let value: String
    var valueColor: Color = DS.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 12, weight: .regular).monospacedDigit())
                .foregroundStyle(DS.textTertiary)
            Text(value)
                .font(.system(size: 14.5, weight: .medium).monospacedDigit())
                .foregroundStyle(valueColor)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
