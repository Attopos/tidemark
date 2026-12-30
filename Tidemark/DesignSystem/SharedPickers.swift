import SwiftUI
import SwiftData

enum CurrencyCatalog {
    static let priority = ["CNY", "USD", "HKD", "EUR", "JPY", "GBP"]

    static var all: [String] {
        priority + Fmt.currencySymbols.keys.filter { !priority.contains($0) }.sorted()
    }

    static func displayName(_ code: String) -> String {
        let localized = L10n.current.locale.localizedString(forCurrencyCode: code) ?? code
        return localized == code ? code : localized
    }

    static func shortLabel(_ code: String) -> String {
        let sym = Fmt.symbol(for: code).trimmingCharacters(in: .whitespaces)
        return sym == code ? code : "\(sym) \(code)"
    }
}

struct CurrencyBadge: View {
    let code: String
    var size: CGFloat = 28

    var body: some View {
        let upper = code.uppercased()
        if AccountBrand.flagCurrencies.contains(upper) {
            AccountBrandBadge(brand: .flag(upper), size: size)
        } else {
            Text(Fmt.symbol(for: upper).trimmingCharacters(in: .whitespaces))
                .font(.system(size: size * 0.38, weight: .semibold).monospacedDigit())
                .foregroundStyle(DS.textPrimary)
                .frame(width: size, height: size)
                .background(DS.tile)
                .clipShape(Circle())
        }
    }
}

struct CurrencyPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var title: String = tr("Currency")
    var codes: [String] = CurrencyCatalog.all
    let selected: String
    let onSelect: (String) -> Void
    @State private var query = ""

    private var filtered: [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return codes }
        return codes.filter { code in
            code.lowercased().contains(q)
                || CurrencyCatalog.displayName(code).lowercased().contains(q)
                || Fmt.symbol(for: code).lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            ModalBar(title: title, leading: .close)
            if codes.count > 6 {
                SearchField(placeholder: tr("Search"), text: $query)
                    .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
            }
            ScrollView {
                FormCard {
                    ForEach(Array(filtered.enumerated()), id: \.element) { index, code in
                        if index > 0 { FormDivider(inset: 56) }
                        Button {
                            Haptics.selection()
                            onSelect(code)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                CurrencyBadge(code: code, size: 28)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(CurrencyCatalog.displayName(code))
                                        .font(.system(size: 15.5, weight: .medium).monospacedDigit())
                                        .foregroundStyle(DS.textPrimary)
                                    Text(CurrencyCatalog.shortLabel(code))
                                        .font(.system(size: 12).monospacedDigit())
                                        .foregroundStyle(DS.textTertiary)
                                }
                                Spacer()
                                if code.uppercased() == selected.uppercased() {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DS.accentText)
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 54)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowPressButtonStyle())
                    }
                }
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 400, height: 500)
        #endif
    }
}

struct DateQuickSheet: View {
    @Environment(\.dismiss) private var dismiss
    var title: String = tr("Date")
    @Binding var date: Date
    var includesTime: Bool = true
    var onCommit: (() -> Void)? = nil

    private func setDayOffset(_ days: Int) {
        Haptics.selection()
        let cal = Calendar.current
        guard let targetDay = cal.date(byAdding: .day, value: days, to: Date()) else { return }
        let hm = cal.dateComponents([.hour, .minute], from: date)
        date = cal.date(bySettingHour: hm.hour ?? 12, minute: hm.minute ?? 0, second: 0, of: targetDay) ?? targetDay
    }

    var body: some View {
        VStack(spacing: 12) {
            ModalBar(title: title, leading: .close) {
                ModalCommitButton(title: tr("Done")) {
                    onCommit?()
                    dismiss()
                }
            }

            HStack(spacing: 8) {
                quickChip(tr("Today"), offset: 0)
                quickChip(tr("Yesterday"), offset: -1)
                quickChip(tr("2 days ago"), offset: -2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)

            DatePicker("", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(DS.accentText)
                .padding(.horizontal, 14)

            if includesTime {
                FormCard {
                    DatePicker(tr("Time"), selection: $date, displayedComponents: .hourAndMinute)
                        .font(.system(size: 15.5).monospacedDigit())
                        .foregroundStyle(DS.textPrimary)
                        .tint(DS.accentText)
                        .padding(.horizontal, 16)
                        .frame(height: 50)
                }
                .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
            }
            Spacer(minLength: 0)
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 390, height: includesTime ? 520 : 450)
        #endif
    }

    private func quickChip(_ label: String, offset: Int) -> some View {
        let target = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        let active = Calendar.current.isDate(date, inSameDayAs: target)
        return Button { setDayOffset(offset) } label: {
            Text(label)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(active ? DS.accentText : DS.textSecondary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(active ? DS.accentDark : DS.tile))
        }
        .buttonStyle(PressOpacityButtonStyle())
    }
}

struct CategoryGridPicker: View {
    @Environment(\.modelContext) private var context
    let kind: TransactionKind
    @Binding var category: String
    @Binding var subcategory: String
    var allowsEditing: Bool = true
    var onPicked: ((String, String) -> Void)? = nil

    @State private var stats = EntryStats()
    @State private var hasLoaded = false
    @State private var editingTarget: CategoryEditTarget?

    private var names: [String] {
        var list = stats.categories[kind] ?? []
        if !category.isEmpty && !list.contains(category) { list.insert(category, at: 0) }
        return list
    }

    private func subs(_ parent: String) -> [String] {
        var list = stats.subcategories[kind]?[parent] ?? []
        if parent == category && !subcategory.isEmpty && !list.contains(subcategory) { list.insert(subcategory, at: 0) }
        return list
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 5)
        let items: [String?] = names.map { Optional($0) } + (allowsEditing ? [nil] : [])
        let rows = stride(from: 0, to: max(1, items.count), by: 5).map {
            Array(items[$0..<Swift.min($0 + 5, items.count)])
        }

        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, item in
                                if let name = item {
                                    let children = subs(name)
                                    cell(name: name, parent: "", selected: category == name, size: 42,
                                         hasChildren: !children.isEmpty) {
                                        Haptics.selection()
                                        category = name
                                        subcategory = ""
                                        if children.isEmpty { onPicked?(name, "") }
                                    }
                                } else if hasLoaded && allowsEditing {
                                    addCell
                                }
                            }
                        }
                        if !category.isEmpty, row.contains(where: { $0 == category }), !subs(category).isEmpty {
                            VStack(spacing: 10) {
                                LazyVGrid(columns: columns, spacing: 14) {
                                    ForEach(subs(category), id: \.self) { sub in
                                        cell(name: sub, parent: category, selected: subcategory == sub, size: 38,
                                             hasChildren: false) {
                                            Haptics.selection()
                                            let next = subcategory == sub ? "" : sub
                                            subcategory = next
                                            onPicked?(category, next)
                                        }
                                    }
                                }
                                if onPicked != nil {
                                    Button {
                                        Haptics.selection()
                                        subcategory = ""
                                        onPicked?(category, "")
                                    } label: {
                                        Text("\(tr("Use")) \(CategoryName.label(category))")
                                            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                            .foregroundStyle(subcategory.isEmpty ? DS.accentText : DS.textSecondary)
                                            .padding(.horizontal, 12)
                                            .frame(height: 28)
                                            .background(Capsule().fill(subcategory.isEmpty ? DS.accentDark : DS.tile))
                                    }
                                    .buttonStyle(PressOpacityButtonStyle())
                                }
                            }
                            .padding(.vertical, 14)
                            .padding(.horizontal, 6)
                            .surfaceCard(radius: DS.radiusCard)
                            .padding(.horizontal, 4)
                            .id("grid-sub-\(category)")
                            .transition(.opacity)
                        }
                    }
                    if hasLoaded && names.isEmpty {
                        EmptyStateView(icon: "square.grid.2x2", title: tr("No categories yet"))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 20)
                .animation(.easeOut(duration: 0.16), value: category)
            }
            .scrollIndicators(.hidden)
            .onChange(of: category) { _, selected in
                guard !selected.isEmpty, !subs(selected).isEmpty else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(.easeOut(duration: 0.22)) {
                        proxy.scrollTo("grid-sub-\(selected)", anchor: .bottom)
                    }
                }
            }
        }
        .task { reload() }
        .onReceive(NotificationCenter.default.publisher(for: CategoryStyles.didChange)) { _ in reload() }
        .sheet(item: $editingTarget) { target in
            CategoryEditor(target: target, parents: names) { savedParent, savedName in
                reload()
                if savedParent.isEmpty {
                    category = savedName
                    subcategory = ""
                } else {
                    category = savedParent
                    subcategory = savedName
                }
            } onDelete: {
                reload()
            }
            #if os(iOS)
            .presentationDragIndicator(.visible)
            #endif
        }
    }

    private func reload() {
        stats = EntryStats.latest ?? EntryStats.load(context)
        hasLoaded = true
        let container = context.container
        Task { @MainActor in stats = await EntryStats.refresh(container) }
    }

    @ViewBuilder
    private func cell(name: String, parent: String, selected: Bool, size: CGFloat, hasChildren: Bool,
                      action: @escaping () -> Void) -> some View {
        let parts = CategoryName.split(name)
        let view = Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle().fill(selected ? DS.accent : DS.tile)
                    if let symbol = CategoryName.displaySymbol(for: name) {
                        Image(systemName: symbol)
                            .font(.system(size: size * 0.43, weight: .medium).monospacedDigit())
                            .foregroundStyle(selected ? DS.heroInk : DS.textPrimary)
                    } else {
                        Text(String(parts.label.prefix(1)).uppercased())
                            .font(.system(size: size * 0.42, weight: .semibold).monospacedDigit())
                            .foregroundStyle(selected ? DS.heroInk : DS.textPrimary)
                    }
                }
                .frame(width: size, height: size)
                .overlay(alignment: .bottomTrailing) {
                    if hasChildren {
                        Circle()
                            .fill(selected ? DS.accentText : DS.textSecondary)
                            .frame(width: 6, height: 6)
                            .padding(2)
                            .background(Circle().fill(DS.page))
                            .offset(x: 1, y: 1)
                    }
                }
                Text(parts.label)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(selected ? DS.accentText : DS.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .truncationMode(.tail)
                    .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle(scale: 0.94))

        if allowsEditing {
            #if os(iOS)
            view
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contextMenu { modifyMenu(name: name, parent: parent) }
            #else
            view
                .contextMenu { modifyMenu(name: name, parent: parent) }
            #endif
        } else {
            view
        }
    }

    private func presentEditor(_ target: CategoryEditTarget) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            editingTarget = target
        }
    }

    @ViewBuilder
    private func modifyMenu(name: String, parent: String) -> some View {
        Button {
            presentEditor(CategoryEditTarget(kind: kind, name: name, parent: parent, isNew: false))
        } label: {
            Label(tr("Modify"), systemImage: "pencil")
        }
        if parent.isEmpty {
            Button {
                presentEditor(CategoryEditTarget(kind: kind, name: "", parent: name, isNew: true))
            } label: {
                Label(tr("Add subcategory"), systemImage: "plus.circle")
            }
        }
    }

    private var addCell: some View {
        Button {
            Haptics.light()
            editingTarget = CategoryEditTarget(kind: kind, name: "", parent: "", isNew: true)
        } label: {
            VStack(spacing: 7) {
                Circle()
                    .strokeBorder(DS.border, style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))
                    .frame(width: 42, height: 42)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(DS.textSecondary)
                    }
                Text(tr("New"))
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressOpacityButtonStyle())
    }
}

struct CategoryPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var title: String = tr("Category")
    let kind: TransactionKind
    @State private var category: String
    @State private var subcategory: String
    let onSelect: (String, String) -> Void

    init(title: String = tr("Category"), kind: TransactionKind, category: String, subcategory: String,
         onSelect: @escaping (String, String) -> Void) {
        self.title = title
        self.kind = kind
        _category = State(initialValue: category)
        _subcategory = State(initialValue: subcategory)
        self.onSelect = onSelect
    }

    var body: some View {
        VStack(spacing: 8) {
            ModalBar(title: title, leading: .close) {
                ModalCommitButton(title: tr("Done"), enabled: !category.isEmpty) {
                    onSelect(category, subcategory)
                    dismiss()
                }
            }
            CategoryGridPicker(kind: kind, category: $category, subcategory: $subcategory) { pickedCat, pickedSub in
                onSelect(pickedCat, pickedSub)
                dismiss()
            }
        }
        .background(DS.page)
        #if os(macOS)
        .frame(width: 440, height: 540)
        #endif
    }
}
