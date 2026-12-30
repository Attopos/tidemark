import SwiftUI
import UIKit

struct PhoneHeader<Leading: View, Trailing: View>: View {
    let title: String
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack {
            Text(title)
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 68)
            HStack(spacing: 16) {
                leading
                    .tint(DS.textPrimary)
                Spacer(minLength: 0)
                trailing
                    .tint(DS.accentText)
            }
        }
        .font(.system(size: 16, weight: .medium).monospacedDigit())
        .frame(height: Self.rowHeight)
        .padding(.horizontal, DS.phoneMargin)
        .padding(.top, DS.phoneTopMargin - (Self.rowHeight - TextMetrics.lineHeight(size: 17, weight: .semibold)) / 2
                 - TextMetrics.capInset(size: 17, weight: .semibold))
        .padding(.bottom, 10)
    }

    static var rowHeight: CGFloat { 32 }
}

extension PhoneHeader where Leading == EmptyView {
    init(title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.leading = EmptyView()
        self.trailing = trailing()
    }
}

extension PhoneHeader where Leading == EmptyView, Trailing == EmptyView {
    init(title: String) {
        self.title = title
        self.leading = EmptyView()
        self.trailing = EmptyView()
    }
}

struct PhoneBackButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            Haptics.light()
            dismiss()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .frame(width: 34, height: 34)
                .background(DS.tile)
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressOpacityButtonStyle())
        .accessibilityLabel(tr("Back"))
    }
}

extension View {
    func phoneHeader<Header: View>(background: Color = DS.page, @ViewBuilder _ header: () -> Header) -> some View {
        let header = header()
        return self
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                header.background(background)
            }
    }
}

extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1 && transitionCoordinator == nil
    }
}
