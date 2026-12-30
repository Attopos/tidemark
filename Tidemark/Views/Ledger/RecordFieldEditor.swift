import SwiftUI
import SwiftData

enum RecordField: String, Identifiable {
    case type, date, amount, currency, account, toAccount, arrived, remark, address, discount, refund, fee, reimbursement

    var id: String { rawValue }

    var title: String {
        switch self {
        case .type: return tr("Type")
        case .date: return tr("Date")
        case .amount: return tr("Amount")
        case .currency: return tr("Currency")
        case .account: return tr("Account")
        case .toAccount: return tr("To account")
        case .arrived: return tr("Arrived")
        case .remark: return tr("Remark")
        case .address: return tr("Address")
        case .discount: return tr("Discount")
        case .refund: return tr("Refund")
        case .fee: return tr("Fee")
        case .reimbursement: return tr("Reimbursement")
        }
    }

    var isNumber: Bool { [.amount, .arrived, .discount, .refund, .fee].contains(self) }

    #if os(iOS)
    var detents: Set<PresentationDetent> {
        switch self {
        case .type, .currency, .account, .toAccount: return [.medium, .large]
        case .date: return [.height(540), .large]
        case .reimbursement: return [.height(500), .large]
        case .amount, .arrived, .discount, .refund, .fee: return [.height(430), .large]
        default: return [.height(250), .medium]
        }
    }
    #endif
}

struct RecordFieldEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var transaction: Transaction
    let field: RecordField

    @State private var text = ""
    @State private var date = Date()
    @State private var claim: ClaimStatus = .none
    @State private var kind: TransactionKind = .expense
    @State private var category = ""
    @State private var subcategory = ""
    @State private var input = EntryInput()
    @State private var hint: String?
    @State private var hintTask: Task<Void, Never>?
    @State private var shakeTrigger: CGFloat = 0
    @FocusState private var focused: Bool

    private var showsHeaderCommit: Bool {
        switch field {
        case .remark, .address:
            return true
        case .reimbursement:
            return claim != .claimed
        default:
            return false
        }
    }

    var body: some View {
        if transaction.isDeleted || transaction.modelContext == nil {
            Color.clear
        } else {
            Group {
                switch field {
                case .date:
                    DateQuickSheet(title: field.title, date: $date, includesTime: true) {
                        transaction.date = date
                        commitOnly()
                    }
                case .currency:
                    CurrencyPickerSheet(title: field.title, selected: transaction.currencyCode) { code in
                        transaction.currencyCode = code
                        commitAndDismiss()
                    }
                default:
                    VStack(spacing: 0) {
                        ModalBar(title: field.title, leading: .close) {
                            if showsHeaderCommit {
                                ModalCommitButton(title: tr("Done")) {
                                    save()
                                }
                            }
                        }
                        content
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .background(DS.page)
                }
            }
            #if os(macOS)
            .frame(width: 460, height: field.isNumber ? 430 : (field == .remark || field == .address) ? 230 : 520)
            #endif
            .onAppear(perform: load)
            .task {
                guard field == .remark || field == .address else { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                focused = true
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch field {
        case .amount, .arrived, .discount, .refund, .fee:
            calculator
        case .remark, .address:
            inputField(placeholder: field.title)
        case .account, .toAccount:
            AccountPickerList(selected: field == .account ? transaction.account?.id : transaction.transferAccount?.id) { account in
                Haptics.selection()
                let isTransfer = transaction.kind == .transfer || transaction.kind == .liabilityPayment
                if field == .account {
                    if isTransfer && transaction.transferAccount?.id == account.id {
                        transaction.transferAccount = transaction.account
                    }
                    transaction.account = account
                } else {
                    if isTransfer && transaction.account?.id == account.id {
                        transaction.account = transaction.transferAccount
                    }
                    transaction.transferAccount = account
                }
                commitAndDismiss()
            }
        case .type:
            VStack(spacing: 12) {
                SegmentedCapsule(options: [TransactionKind.expense, .income], selection: $kind) {
                    $0.displayName
                }
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                .onChange(of: kind) { _, next in
                    if next != transaction.kind {
                        category = ""
                        subcategory = ""
                    } else {
                        category = transaction.category
                        subcategory = transaction.subcategory
                    }
                }

                CategoryGridPicker(kind: kind, category: $category, subcategory: $subcategory) { pickedCat, pickedSub in
                    choose(pickedCat, pickedSub)
                }
            }
        case .reimbursement:
            VStack(spacing: 14) {
                SegmentedCapsule(options: ClaimStatus.allCases, selection: $claim) {
                    $0.displayName
                }
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                .onChange(of: claim) { _, next in
                    if next == .claimed && input.expression.isEmpty {
                        let rest = max(Decimal(0), transaction.amount - transaction.refundAmount)
                        if rest > 0 {
                            input.set(amount: rest)
                            input.replacesOnType = true
                        }
                    }
                }

                if claim == .claimed {
                    AmountPad(
                        input: input,
                        currency: transaction.currencyCode,
                        allowsZero: true,
                        amountColor: FlowPalette.income,
                        hint: hint,
                        shakeTrigger: shakeTrigger
                    ) { result in
                        guard let result, result >= 0 else {
                            showHint(tr("Enter a valid number"))
                            return
                        }
                        transaction.claimStatus = .claimed
                        let rest = max(Decimal(0), transaction.amount - transaction.refundAmount)
                        transaction.claimAmount = min(result, rest)
                        commitAndDismiss()
                    }
                    .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                } else {
                    FormNote(text: claim == .pending
                             ? tr("Marked as pending reimbursement.")
                             : tr("Not counted as reimbursable."))
                        .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                    Spacer()
                }
            }
        case .date, .currency:
            EmptyView()
        }
    }

    private var currencyCode: String {
        field == .arrived ? (transaction.transferAccount?.currencyCode ?? transaction.currencyCode) : transaction.currencyCode
    }

    private var padAmountColor: Color {
        if field == .amount {
            switch transaction.kind {
            case .income: return FlowPalette.income
            case .expense: return FlowPalette.expense
            default: return DS.textPrimary
            }
        }
        return DS.textPrimary
    }

    private func showHint(_ message: String) {
        Haptics.warning()
        hintTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            hint = message
            shakeTrigger += 1
        }
        hintTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { hint = nil }
        }
    }

    private var calculator: some View {
        let allowsZero = field != .amount
        let allowsEmpty = field == .arrived
        return AmountPad(
            input: input,
            currency: currencyCode,
            allowsZero: allowsZero,
            allowsEmpty: allowsEmpty,
            amountColor: padAmountColor,
            hint: hint,
            shakeTrigger: shakeTrigger
        ) { result in
            if field == .arrived && input.expression.isEmpty {
                transaction.transferAmount = nil
                commitAndDismiss()
                return
            }
            guard let value = result else {
                showHint(allowsZero ? tr("Enter a valid number") : tr("Enter a positive amount"))
                return
            }
            if field == .amount && value <= 0 {
                showHint(tr("Enter a positive amount"))
                return
            }
            applyNumber(value)
        }
        .onChange(of: input.expression) { _, _ in
            if hint != nil {
                hintTask?.cancel()
                hint = nil
            }
        }
        .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
        .padding(.bottom, 12)
    }

    private func inputField(placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(placeholder, text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 16).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit {
                    focused = false
                    save()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .surfaceCard(radius: DS.radiusInner)
        }
        .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
    }

    private func choose(_ pickedCategory: String, _ pickedSubcategory: String) {
        Haptics.selection()
        if transaction.kind != kind {
            transaction.kind = kind
            if kind != .expense {
                transaction.refundAmount = 0
                transaction.claimStatus = .none
                transaction.claimAmount = 0
            }
        }
        transaction.category = pickedCategory
        transaction.subcategory = pickedSubcategory
        commitAndDismiss()
    }

    private func load() {
        kind = transaction.kind == .income ? .income : .expense
        category = transaction.category
        subcategory = transaction.subcategory
        date = transaction.date
        claim = transaction.claimStatus

        switch field {
        case .amount:
            input.set(amount: transaction.amount)
            input.replacesOnType = true
        case .arrived:
            input.set(amount: transaction.transferAmount)
            input.replacesOnType = !input.expression.isEmpty
        case .discount:
            if transaction.discountAmount > 0 { input.set(amount: transaction.discountAmount); input.replacesOnType = true }
        case .refund:
            if transaction.refundAmount > 0 { input.set(amount: transaction.refundAmount); input.replacesOnType = true }
        case .fee:
            if transaction.feeAmount > 0 { input.set(amount: transaction.feeAmount); input.replacesOnType = true }
        case .reimbursement:
            let initial = transaction.claimAmount > 0
                ? transaction.claimAmount
                : max(Decimal(0), transaction.amount - transaction.refundAmount)
            if initial > 0 { input.set(amount: initial); input.replacesOnType = true }
        case .remark:
            text = transaction.note
        case .address:
            text = transaction.address
        default:
            break
        }
    }

    private func applyNumber(_ value: Decimal) {
        switch field {
        case .amount:
            transaction.amount = value
            transaction.refundAmount = min(transaction.refundAmount, value)
            if transaction.claimStatus == .claimed {
                transaction.claimAmount = min(transaction.claimAmount, value - transaction.refundAmount)
            }
        case .arrived:
            transaction.transferAmount = value == 0 ? nil : value
        case .discount:
            transaction.discountAmount = value
        case .refund:
            transaction.refundAmount = min(value, transaction.amount)
        case .fee:
            transaction.feeAmount = value
        default:
            break
        }
        commitAndDismiss()
    }

    private func save() {
        focused = false
        switch field {
        case .remark:
            transaction.note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case .address:
            transaction.address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case .reimbursement:
            transaction.claimStatus = claim
            if claim != .claimed {
                transaction.claimAmount = 0
            }
        default:
            break
        }
        commitAndDismiss()
    }

    private func commitOnly() {
        Haptics.success()
        transaction.updatedAt = Date()
        try? context.save()
    }

    private func commitAndDismiss() {
        commitOnly()
        dismiss()
    }
}

struct AccountPickerList: View {
    @Query(sort: \Account.createdAt) private var allAccounts: [Account]
    let selected: UUID?
    var emptyOptionTitle: String? = nil
    var onSelectEmpty: (() -> Void)? = nil
    let choose: (Account) -> Void

    private var accounts: [Account] { allAccounts.filter { $0.isLedgerAccount && !$0.isArchived } }

    var body: some View {
        ScrollView {
            if accounts.isEmpty && emptyOptionTitle == nil {
                EmptyStateView(icon: "creditcard", title: tr("No accounts yet"))
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    if let emptyOptionTitle, let onSelectEmpty {
                        FormCard {
                            Button(action: onSelectEmpty) {
                                HStack {
                                    Text(emptyOptionTitle)
                                        .font(.system(size: 15.5, weight: .medium).monospacedDigit())
                                        .foregroundStyle(DS.textPrimary)
                                    Spacer()
                                    if selected == nil {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(DS.accentText)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(RowPressButtonStyle())
                        }
                    }

                    ForEach(AccountGroup.allCases) { group in
                        let members = accounts.filter { $0.group == group }
                        if !members.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(group.displayName)
                                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(DS.textSecondary)
                                    .padding(.leading, 4)
                                FormCard {
                                    ForEach(Array(members.enumerated()), id: \.element.id) { index, account in
                                        if index > 0 { FormDivider(inset: 60) }
                                        Button { choose(account) } label: {
                                            HStack(spacing: 12) {
                                                AccountIcon(account: account, size: 32)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(account.name)
                                                        .font(.system(size: 15.5, weight: .medium).monospacedDigit())
                                                        .foregroundStyle(DS.textPrimary)
                                                    let type = account.typeLabel.isEmpty ? account.guessedTypeLabel : account.typeLabel
                                                    Text(type.isEmpty ? account.currencyCode : "\(type) · \(account.currencyCode)")
                                                        .font(.system(size: 12).monospacedDigit())
                                                        .foregroundStyle(DS.textTertiary)
                                                }
                                                Spacer()
                                                if account.id == selected {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 14, weight: .semibold))
                                                        .foregroundStyle(DS.accentText)
                                                }
                                            }
                                            .padding(.horizontal, 16)
                                            .frame(minHeight: 56)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(RowPressButtonStyle())
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
    }
}

struct AccountPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let selected: UUID?
    let choose: (Account) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ModalBar(title: title, leading: .close)
            AccountPickerList(selected: selected) { account in
                Haptics.selection()
                choose(account)
                dismiss()
            }
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 420, height: 520)
        #endif
    }
}
