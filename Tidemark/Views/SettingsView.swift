import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @State private var showsPresets = false
    @State private var showsCategories = false
    @Query(sort: \Account.createdAt) private var allAccounts: [Account]

    private var accountChoices: [UUID?] {
        [nil] + allAccounts.filter { $0.isLedgerAccount && !$0.isArchived }.map(\.id)
    }

    private func accountLabel(_ id: UUID?) -> String {
        id.flatMap { id in allAccounts.first { $0.id == id }?.name } ?? tr("Last used")
    }

    var body: some View {
        @Bindable var app = app
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Settings"))
                    .font(DS.title(28))
                    .tracking(-0.3)
                    .foregroundStyle(DS.textPrimary)
                    .padding(.bottom, 10)

                MacSetupCard {
                    MacSetupAction(icon: "repeat", title: tr("Periodic Records")) {
                        showsPresets = true
                    }
                    MacSetupDivider()
                    MacSetupAction(icon: "square.grid.2x2", title: tr("Categories")) {
                        showsCategories = true
                    }
                    MacSetupDivider()
                    MacSetupMenu(icon: "arrow.up.right", tint: FlowPalette.expense, title: tr("Default expense account"),
                                 options: accountChoices, selection: $app.defaultExpenseAccountID, label: accountLabel)
                    MacSetupDivider()
                    MacSetupMenu(icon: "arrow.down.left", tint: FlowPalette.income, title: tr("Default income account"),
                                 options: accountChoices, selection: $app.defaultIncomeAccountID, label: accountLabel)
                }

                MacSetupCard {
                    MacSetupRow(icon: "icloud", title: tr("iCloud Sync")) {
                        SyncStatusView().fixedSize()
                    }
                    MacSetupDivider()
                    MacSetupAction(icon: "square.and.arrow.down", title: tr("Import Data")) {
                        app.pickLedgerExport(into: context)
                    }
                    MacSetupDivider()
                    MacSetupAction(icon: "square.and.arrow.up", title: tr("Export Data")) {
                        app.exportLedger(from: context)
                    }
                }

                MacSetupCard {
                    MacSetupAction(icon: "arrow.clockwise.icloud", title: tr("Back up now"),
                                   value: app.lastBackup.map { Fmt.relative($0) }) {
                        app.backUp(context)
                    }
                    MacSetupDivider()
                    MacSetupAction(icon: "doc.badge.arrow.up", title: tr("Export backup")) {
                        app.exportBackup(context)
                    }
                    MacSetupDivider()
                    MacSetupAction(icon: "clock.arrow.circlepath", title: tr("Restore from backup…")) {
                        app.restoreBackup(context)
                    }
                }
                if let message = app.backupMessage {
                    MacSetupNote(text: message, failed: app.backupFailed)
                }

                MacSetupCard {
                    MacSetupMenu(icon: "circle.lefthalf.filled", title: tr("Appearance"),
                                 options: AppAppearance.allCases, selection: $app.appearance) { $0.title }
                    MacSetupDivider()
                    MacSetupMenu(icon: "banknote", title: tr("Currency"),
                                 options: AppState.baseCurrencies, selection: $app.baseCurrency) { "\(Fmt.symbol(for: $0)) \($0)" }
                    MacSetupDivider()
                    MacSetupMenu(icon: "globe", title: tr("Language"),
                                 options: AppLanguage.allCases, selection: $app.language) { $0.displayName }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 38)
            .padding(.bottom, 32)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(DS.page)
        .sheet(isPresented: $showsPresets) { PresetsView() }
        .sheet(isPresented: $showsCategories) { CategoryManagerView() }
    }
}

private struct MacSetupCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .surfaceCard(radius: DS.radiusCard)
    }
}

private struct MacSetupIcon: View {
    let icon: String
    var tint: Color = DS.textPrimary

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .foregroundStyle(tint)
            .frame(width: 28, height: 28)
            .background(DS.tile)
            .clipShape(Circle())
    }
}

private struct MacSetupRow<Trailing: View>: View {
    let icon: String
    var tint: Color = DS.textPrimary
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            MacSetupIcon(icon: icon, tint: tint)
            Text(title)
                .font(.system(size: 14).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 12)
            trailing
        }
        .frame(minHeight: 50)
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
    }
}

private struct MacSetupAction: View {
    let icon: String
    var tint: Color = DS.textPrimary
    let title: String
    var value: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            MacSetupRow(icon: icon, tint: tint, title: title) {
                if let value {
                    Text(value)
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(DS.textTertiary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
            }
            .background(hovering ? DS.tile.opacity(0.6) : Color.clear)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct MacSetupMenu<Option: Hashable>: View {
    let icon: String
    var tint: Color = DS.textPrimary
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    @State private var hovering = false

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    if option == selection {
                        Label(label(option), systemImage: "checkmark")
                    } else {
                        Text(label(option))
                    }
                }
            }
        } label: {
            MacSetupRow(icon: icon, tint: tint, title: title) {
                Text(label(selection))
                    .font(.system(size: 13.5).monospacedDigit())
                    .foregroundStyle(DS.textSecondary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
            }
            .background(hovering ? DS.tile.opacity(0.6) : Color.clear)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct MacSetupDivider: View {
    var body: some View {
        Hairline(inset: 56)
    }
}

private struct MacSetupNote: View {
    let text: String
    var failed = true

    var body: some View {
        Text(text)
            .foregroundStyle(failed ? DS.warning : DS.textSecondary)
            .font(DS.caption)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
