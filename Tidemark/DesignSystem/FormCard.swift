import SwiftUI

struct FormCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .surfaceCard(radius: DS.radiusCard)
    }
}

struct FormDivider: View {
    var inset: CGFloat = 16

    var body: some View {
        Hairline(inset: inset)
    }
}

struct FormIcon: View {
    let symbol: String
    var tint: Color = DS.textPrimary

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium).monospacedDigit())
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)
            .background(DS.tile)
            .clipShape(Circle())
    }
}

struct FormRow<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var titleColor: Color = DS.textPrimary
    var showsChevron: Bool = false
    var action: (() -> Void)? = nil
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Group {
            if let action {
                Button {
                    Haptics.light()
                    action()
                } label: {
                    rowBody
                }
                .buttonStyle(RowPressButtonStyle())
            } else {
                rowBody
            }
        }
    }

    private var rowBody: some View {
        HStack(spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .regular).monospacedDigit())
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .regular).monospacedDigit())
                        .foregroundStyle(DS.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

extension FormRow where Leading == EmptyView {
    init(title: String, subtitle: String? = nil, value: String, isPlaceholder: Bool = false,
         valueColor: Color? = nil, showsChevron: Bool = true, action: (() -> Void)? = nil)
    where Trailing == Text {
        self.title = title
        self.subtitle = subtitle
        self.showsChevron = showsChevron && action != nil
        self.action = action
        self.leading = EmptyView()
        self.trailing = Text(value)
            .font(.system(size: 15, weight: isPlaceholder ? .regular : .medium).monospacedDigit())
            .foregroundStyle(valueColor ?? (isPlaceholder ? DS.textTertiary : DS.textPrimary))
    }

    init(title: String, subtitle: String? = nil, showsChevron: Bool = false,
         action: (() -> Void)? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.showsChevron = showsChevron
        self.action = action
        self.leading = EmptyView()
        self.trailing = trailing()
    }
}

struct FormTextRow: View {
    let title: String
    @Binding var text: String
    var prompt: String = ""
    var error: String? = nil
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 15.5, weight: .regular).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                    .fixedSize()
                TextField("", text: $text, prompt: Text(prompt).foregroundStyle(DS.textTertiary))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { onSubmit?() }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            if let error, !error.isEmpty {
                Text(error)
                    .font(.system(size: 12.5).monospacedDigit())
                    .foregroundStyle(FlowPalette.expense)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
        }
    }
}

struct FormToggleRow: View {
    let title: String
    var subtitle: String? = nil
    var symbol: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                if let symbol { FormIcon(symbol: symbol) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                    }
                }
            }
        }
        .toggleStyle(.switch)
        .tint(DS.accent)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}

struct DestructiveCardButton: View {
    let title: String
    let confirmTitle: String
    var message: String? = nil
    let onDelete: () -> Void
    @State private var confirming = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.radiusCard, style: .continuous)
        Button {
            Haptics.light()
            confirming = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "trash")
                    .font(.system(size: 15, weight: .medium))
                Text(title)
                    .font(.system(size: 15.5, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(DS.accentText)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(FlowPalette.expense.opacity(0.08))
            .clipShape(shape)
            .overlay(shape.strokeBorder(FlowPalette.expense.opacity(0.24), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.98))
        .confirmationDialog(confirmTitle, isPresented: $confirming, titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) {
                Haptics.medium()
                onDelete()
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            if let message, !message.isEmpty { Text(message) }
        }
    }
}

struct FormNote: View {
    let text: String
    var warning: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 12.5).monospacedDigit())
            .foregroundStyle(warning ? DS.warning : DS.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
    }
}
