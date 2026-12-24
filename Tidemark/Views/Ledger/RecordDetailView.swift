import SwiftUI
import SwiftData

struct RecordDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.amountsHidden) private var amountsHidden
    @Bindable var transaction: Transaction

    @State private var editingField: RecordField?
    @State private var confirmingDelete = false

    private struct Row: Identifiable {
        let label: String
        let value: String
        var isPlaceholder = false
        var tint: Color? = nil
        var account: Account? = nil
        var field: RecordField?
        var opensEditor: Bool { field != nil }
        var id: String { label }
    }

    private var none: String { tr("None") }
    private var isFlow: Bool { transaction.kind == .expense || transaction.kind == .income }
    private var isTransfer: Bool { transaction.kind == .transfer || transaction.kind == .liabilityPayment }

    private var categoryTitle: String {
        let parts = [transaction.category, transaction.subcategory].filter { !$0.isEmpty }.map(CategoryName.label)
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        return transaction.kind.displayName
    }

    private var typeText: String {
        if isFlow {
            let parts = [transaction.category, transaction.subcategory].filter { !$0.isEmpty }.map(CategoryName.label)
            return parts.isEmpty ? transaction.kind.displayName : "\(transaction.kind.displayName) · \(parts.joined(separator: " · "))"
        }
        let kindName = tr(LedgerExportType.canonical(transaction.category.isEmpty
                                                      ? transaction.kind.displayName : transaction.category))
        return "\(transaction.kind.displayName) · \(kindName)"
    }

    private var amountColor: Color {
        if transaction.excludeFromStats { return DS.textSecondary }
        switch transaction.kind {
        case .income: return FlowPalette.income
        case .expense: return FlowPalette.expense
        default: return DS.textPrimary
        }
    }

    private var heroAmountText: String {
        switch transaction.kind {
        case .expense: return Fmt.money(-transaction.amount, transaction.currencyCode)
        case .income: return Fmt.money(transaction.amount, transaction.currencyCode, showSign: true)
        default: return Fmt.money(transaction.amount, transaction.currencyCode)
        }
    }

    private var ledger: String? {
        guard let raw = transaction.rawPayload, let data = raw.data(using: .utf8),
              let fields = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        let value = fields["Ledger"] ?? fields["账本"] ?? ""
        return value.isEmpty ? nil : value
    }

    private func accountText(_ account: Account?) -> String {
        guard let account else { return none }
        let type = account.typeLabel.isEmpty ? account.guessedTypeLabel : account.typeLabel
        return type.isEmpty ? account.name : "\(account.name) (\(type))"
    }

    private var currencyText: String {
        let code = transaction.currencyCode.uppercased()
        let name = L10n.current.locale.localizedString(forCurrencyCode: code) ?? code
        return name == code ? code : "\(name) (\(code))"
    }

    private func money(_ value: Decimal) -> String {
        value == 0 ? none : Fmt.money(value, transaction.currencyCode)
    }

    private var groups: [[Row]] {
        var first = [Row(label: tr("Type"), value: typeText, field: isFlow ? .type : nil)]
        if let ledger { first.append(Row(label: tr("Ledger"), value: ledger)) }

        var second = [
            Row(label: tr("Date"), value: Fmt.localizedDateTime(transaction.date), field: .date),
            Row(label: tr("Amount"), value: Fmt.money(transaction.amount, transaction.currencyCode),
                tint: amountColor, field: .amount),
            Row(label: tr("Currency"), value: currencyText, field: .currency),
        ]
        if isTransfer {
            second.append(Row(label: tr("From account"), value: accountText(transaction.account),
                              isPlaceholder: transaction.account == nil, account: transaction.account, field: .account))
            second.append(Row(label: tr("To account"), value: accountText(transaction.transferAccount),
                              isPlaceholder: transaction.transferAccount == nil, account: transaction.transferAccount, field: .toAccount))
            if let target = transaction.transferAccount {
                let arrived = transaction.transferAmount.map { Fmt.money($0, target.currencyCode) } ?? none
                second.append(Row(label: tr("Arrived"), value: arrived,
                                  isPlaceholder: transaction.transferAmount == nil, field: .arrived))
            }
        } else {
            second.append(Row(label: tr("Account"), value: accountText(transaction.account),
                              isPlaceholder: transaction.account == nil, account: transaction.account, field: .account))
        }

        let remark = transaction.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let third = [
            Row(label: tr("Remark"), value: remark.isEmpty ? none : remark, isPlaceholder: remark.isEmpty, field: .remark),
            Row(label: tr("Address"), value: transaction.address.isEmpty ? none : transaction.address,
                isPlaceholder: transaction.address.isEmpty, field: .address),
        ]

        var fourth: [Row] = []
        if transaction.kind == .expense {
            fourth.append(Row(label: tr("Discount"), value: money(transaction.discountAmount),
                              isPlaceholder: transaction.discountAmount == 0, field: .discount))
            fourth.append(Row(label: tr("Refund"), value: money(transaction.refundAmount),
                              isPlaceholder: transaction.refundAmount == 0, field: .refund))
            var value = transaction.claimStatus.displayName
            if transaction.claimStatus == .claimed { value += " · \(money(transaction.claimAmount))" }
            fourth.append(Row(label: tr("Reimbursement"), value: value,
                              isPlaceholder: transaction.claimStatus == .none,
                              tint: transaction.claimStatus == .pending ? DS.accentText : nil,
                              field: .reimbursement))
        }
        fourth.append(Row(label: tr("Fee"), value: money(transaction.feeAmount),
                          isPlaceholder: transaction.feeAmount == 0, field: .fee))
        return [first, second, third, fourth].filter { !$0.isEmpty }
    }

    var body: some View {
        let _ = amountsHidden
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    heroCard
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, rows in card(rows) }
                    if transaction.canBeExcluded { excludeCard }
                    deleteCard
                }
                .padding(.horizontal, margin)
                .padding(.top, 4)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 480, height: 680)
        #endif
        .sheet(item: $editingField) { field in
            RecordFieldEditor(transaction: transaction, field: field)
                #if os(iOS)
                .presentationDetents(field.detents)
                .presentationDragIndicator(.visible)
                #endif
        }
        #if DEBUG && os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: PerfProbe.openField)) { note in
            if let raw = note.object as? String, let field = RecordField(rawValue: raw) { open(field) }
        }
        #endif
        .confirmationDialog(trf("Delete %@?", Fmt.money(transaction.amount, transaction.currencyCode)),
                            isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) {
                Haptics.medium()
                context.delete(transaction)
                try? context.save()
                dismiss()
            }
            Button(tr("Cancel"), role: .cancel) {}
        }
    }

    private var margin: CGFloat {
        #if os(iOS)
        DS.phoneMargin
        #else
        22
        #endif
    }

    private var header: some View {
        ZStack {
            Text(tr("Record Details"))
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(DS.tile)
                        .clipShape(Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PressOpacityButtonStyle())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(tr("Close"))
                Spacer()
            }
        }
        .padding(.horizontal, margin)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                if isFlow { open(.type) }
            } label: {
                HStack(spacing: 12) {
                    CategoryIcon(name: transaction.subcategory.isEmpty ? transaction.category : transaction.subcategory,
                                 kind: transaction.kind, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(categoryTitle)
                            .font(.system(size: 16.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(DS.textPrimary)
                            .lineLimit(1)
                        Text(Fmt.localizedDateTime(transaction.date))
                            .font(.system(size: 12.5).monospacedDigit())
                            .foregroundStyle(DS.textTertiary)
                    }
                    Spacer(minLength: 0)
                    if transaction.excludeFromStats {
                        TagChip(text: tr("Not counted"), color: DS.textSecondary)
                    } else if transaction.claimStatus == .pending {
                        TagChip(text: tr("Pending"), color: DS.accentText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Hairline()

            Button { open(.amount) } label: {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(heroAmountText)
                        .font(DS.money(36, weight: .semibold))
                        .tracking(-0.6)
                        .foregroundStyle(amountColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Spacer(minLength: 0)
                    if transaction.kind == .expense && transaction.netAmount != transaction.amount {
                        Text("\(tr("Net")) \(Fmt.money(transaction.netAmount, transaction.currencyCode))")
                            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(DS.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(DS.tile))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressOpacityButtonStyle(scale: 0.99))
        }
        .padding(18)
        .surfaceCard(radius: DS.radiusCard)
    }

    private func card(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if row.opensEditor {
                    Button {
                        Haptics.light()
                        open(row.field)
                    } label: {
                        rowView(row)
                    }
                    .buttonStyle(RowPressButtonStyle())
                } else {
                    rowView(row)
                }
                if index < rows.count - 1 {
                    Hairline(inset: 16)
                }
            }
        }
        .surfaceCard(radius: DS.radiusCard)
    }

    private func open(_ field: RecordField?) {
        guard let field else { return }
        editingField = field
    }

    private func rowView(_ row: Row) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(row.label)
                .font(.system(size: 15, weight: .regular).monospacedDigit())
                .foregroundStyle(DS.textSecondary)
                .fixedSize()
            Spacer(minLength: 12)
            if let account = row.account {
                AccountIcon(account: account, size: 22)
            }
            Text(row.value)
                .font(.system(size: 15, weight: row.isPlaceholder ? .regular : .medium).monospacedDigit())
                .foregroundStyle(row.tint ?? (row.isPlaceholder ? DS.textTertiary : DS.textPrimary))
                .multilineTextAlignment(.trailing)
                .lineLimit(3)
            if row.opensEditor {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var excludeCard: some View {
        Toggle(isOn: Binding(get: { transaction.excludeFromStats },
                             set: { _ in
                                 Haptics.selection()
                                 transaction.toggleExcluded(in: context)
                             })) {
            Text(transaction.kind == .income ? tr("Exclude from income") : tr("Exclude from expense"))
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
        }
        .toggleStyle(.switch)
        .tint(DS.accent)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .surfaceCard(radius: DS.radiusCard)
    }

    private var deleteCard: some View {
        let shape = RoundedRectangle(cornerRadius: DS.radiusCard, style: .continuous)
        return Button {
            Haptics.light()
            confirmingDelete = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "trash")
                    .font(.system(size: 15, weight: .medium))
                Text(tr("Delete"))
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
    }
}
