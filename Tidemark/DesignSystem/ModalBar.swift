import SwiftUI

enum ModalLeading {
    case close
    case back
    case none
}

struct ModalBar<Badge: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var leading: ModalLeading = .close
    var onLeading: (() -> Void)? = nil
    @ViewBuilder var badge: Badge
    @ViewBuilder var trailing: Trailing
    @Environment(\.dismiss) private var dismiss

    static var margin: CGFloat {
        #if os(iOS)
        DS.phoneMargin
        #else
        20
        #endif
    }

    var body: some View {
        ZStack {
            HStack(spacing: 8) {
                badge
                VStack(spacing: 1) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12, weight: .regular).monospacedDigit())
                            .foregroundStyle(DS.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 76)

            HStack(spacing: 8) {
                if leading != .none {
                    Button {
                        Haptics.light()
                        if let onLeading { onLeading() } else { dismiss() }
                    } label: {
                        Image(systemName: leading == .back ? "chevron.left" : "xmark")
                            .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DS.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(DS.tile)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(tr(leading == .back ? "Back" : "Close"))
                }
                Spacer(minLength: 8)
                trailing
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }
}

extension ModalBar where Badge == EmptyView, Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, leading: ModalLeading = .close, onLeading: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.leading = leading
        self.onLeading = onLeading
        self.badge = EmptyView()
        self.trailing = EmptyView()
    }
}

extension ModalBar where Badge == EmptyView {
    init(title: String, subtitle: String? = nil, leading: ModalLeading = .close, onLeading: (() -> Void)? = nil,
         @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.leading = leading
        self.onLeading = onLeading
        self.badge = EmptyView()
        self.trailing = trailing()
    }
}

struct ModalCommitButton: View {
    var title: String = tr("Save")
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            Text(title)
                .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(enabled ? DS.heroInk : DS.textTertiary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 15)
                .frame(height: 34)
                .background(enabled ? DS.accent : DS.tile)
                .clipShape(Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressOpacityButtonStyle())
        .disabled(!enabled)
        .keyboardShortcut(.defaultAction)
    }
}

struct SegmentedCapsule<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    var fullWidth: Bool = true
    let label: (Value) -> String
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let active = option == selection
                Button {
                    guard selection != option else { return }
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.22)) { selection = option }
                } label: {
                    Text(label(option))
                        .font(.system(size: 13.5, weight: active ? .semibold : .medium).monospacedDigit())
                        .foregroundStyle(active ? DS.textPrimary : DS.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, fullWidth ? 8 : 13)
                        .frame(maxWidth: fullWidth ? .infinity : nil)
                        .frame(height: 32)
                        .background {
                            if active {
                                Capsule()
                                    .fill(DS.selection)
                                    .matchedGeometryEffect(id: "seg", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(DS.tile)
        .clipShape(Capsule())
    }
}

struct SearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(DS.textTertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 15).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button {
                    Haptics.light()
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(DS.textTertiary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressOpacityButtonStyle())
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(DS.tile)
        .clipShape(RoundedRectangle(cornerRadius: DS.radiusInner, style: .continuous))
    }
}

struct EmptyStateView<Actions: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(DS.textTertiary)
            Text(title)
                .font(.system(size: 16, weight: .medium).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .multilineTextAlignment(.center)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(DS.caption)
                    .foregroundStyle(DS.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            actions
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 180)
    }
}

extension EmptyStateView where Actions == EmptyView {
    init(icon: String, title: String, subtitle: String? = nil) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.actions = EmptyView()
    }
}
