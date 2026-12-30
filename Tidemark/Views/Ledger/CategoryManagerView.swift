import SwiftUI
import SwiftData

struct CategoryManagerView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var showsDone = true

    @State private var kind: TransactionKind = .expense
    @State private var stats = EntryStats()
    @State private var editing: CategoryEditTarget?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsDone {
                ModalBar(title: tr("Categories"), leading: .close) {
                    addButton
                }
            }
            HStack(spacing: 10) {
                SegmentedCapsule(options: [TransactionKind.expense, .income], selection: $kind) {
                    $0.displayName
                }
                if !showsDone {
                    addButton
                }
            }
            .padding(.horizontal, showsDone ? ModalBar<EmptyView, EmptyView>.margin : 0)

            ScrollView {
                if names.isEmpty {
                    EmptyStateView(icon: "square.grid.2x2", title: tr("No categories yet"))
                        .surfaceCard(radius: DS.radiusCard)
                        .padding(.horizontal, showsDone ? ModalBar<EmptyView, EmptyView>.margin : 0)
                } else {
                    FormCard {
                        ForEach(Array(names.enumerated()), id: \.element) { index, name in
                            row(name, parent: "")
                            let children = subs(name)
                            ForEach(children, id: \.self) { sub in
                                FormDivider(inset: 48)
                                row(sub, parent: name)
                            }
                            if index < names.count - 1 {
                                FormDivider()
                            }
                        }
                    }
                    .padding(.horizontal, showsDone ? ModalBar<EmptyView, EmptyView>.margin : 0)
                    .padding(.bottom, 24)
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(minWidth: showsDone ? 460 : nil, minHeight: showsDone ? 560 : nil)
        .background(showsDone ? DS.page : Color.clear)
        .task { reload() }
        .onReceive(NotificationCenter.default.publisher(for: CategoryStyles.didChange)) { _ in reload() }
        .sheet(item: $editing) { target in
            CategoryEditor(target: target, parents: names)
                #if os(iOS)
                .presentationDragIndicator(.visible)
                #endif
        }
    }

    private var addButton: some View {
        RoundIconButton(symbol: "plus", active: true) {
            editing = CategoryEditTarget(kind: kind, name: "", parent: "", isNew: true)
        }
        .accessibilityLabel(tr("New category"))
    }

    private var names: [String] { stats.categories[kind] ?? [] }
    private func subs(_ parent: String) -> [String] { stats.subcategories[kind]?[parent] ?? [] }

    private func reload() {
        let fresh = EntryStats.load(context)
        EntryStats.latest = fresh
        stats = fresh
    }

    private func row(_ name: String, parent: String) -> some View {
        let indent = !parent.isEmpty
        return Button {
            Haptics.light()
            editing = CategoryEditTarget(kind: kind, name: name, parent: parent, isNew: false)
        } label: {
            HStack(spacing: 12) {
                CategoryIcon(name: name, kind: kind, size: indent ? 28 : 34)
                Text(CategoryName.label(name))
                    .font(.system(size: 15, weight: indent ? .regular : .medium).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.textTertiary)
            }
            .padding(.leading, indent ? 46 : 16)
            .padding(.trailing, 16)
            .frame(height: indent ? 46 : 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressButtonStyle())
    }
}

struct CategoryEditTarget: Identifiable {
    let kind: TransactionKind
    let name: String
    let parent: String
    let isNew: Bool

    var id: String { "\(kind.rawValue)|\(parent)|\(name)|\(isNew)" }
}

struct CategoryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var failure: String?
    let target: CategoryEditTarget
    let parents: [String]
    var onSave: ((String, String) -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    @State private var name = ""
    @State private var parent = ""
    @State private var symbol: String?
    @State private var canDelete = false
    @FocusState private var nameFocused: Bool
    private let styles = CategoryStyles.shared

    var body: some View {
        VStack(spacing: 0) {
            ModalBar(
                title: target.isNew ? tr("New category") : CategoryName.label(target.name),
                leading: .close
            ) {
                ModalCommitButton(title: tr("Save"), enabled: !trimmed.isEmpty) {
                    save()
                }
            }

            VStack(spacing: 14) {
                ZStack {
                    Circle().fill(DS.tile)
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(DS.accentText)
                    } else {
                        Text(String((trimmed.isEmpty ? "?" : trimmed).prefix(1)).uppercased())
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(DS.textPrimary)
                    }
                }
                .frame(width: 58, height: 58)
                .overlay(Circle().strokeBorder(DS.border.opacity(0.6), lineWidth: 0.5))

                FormCard {
                    HStack(spacing: 12) {
                        Text(tr("Name"))
                            .font(.system(size: 15.5).monospacedDigit())
                            .foregroundStyle(DS.textPrimary)
                            .fixedSize()
                        TextField("", text: $name, prompt: Text(tr("Name")).foregroundStyle(DS.textTertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 15.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(DS.textPrimary)
                            .multilineTextAlignment(.trailing)
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .onSubmit { nameFocused = false }
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)

                    if let failure {
                        Text(failure)
                            .font(.system(size: 12.5).monospacedDigit())
                            .foregroundStyle(FlowPalette.expense)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                    }

                    if target.isNew && !parents.isEmpty {
                        FormDivider()
                        Menu {
                            Button {
                                Haptics.selection()
                                parent = ""
                            } label: {
                                if parent.isEmpty {
                                    Label(tr("Top level"), systemImage: "checkmark")
                                } else {
                                    Text(tr("Top level"))
                                }
                            }
                            Divider()
                            ForEach(parents, id: \.self) { item in
                                Button {
                                    Haptics.selection()
                                    parent = item
                                } label: {
                                    if parent == item {
                                        Label(CategoryName.label(item), systemImage: "checkmark")
                                    } else {
                                        Text(CategoryName.label(item))
                                    }
                                }
                            }
                        } label: {
                            FormRow(
                                title: tr("Under"),
                                value: parent.isEmpty ? tr("Top level") : CategoryName.label(parent),
                                showsChevron: true
                            )
                        }
                        .buttonStyle(RowPressButtonStyle())
                    }
                }

                CategoryIconPicker(selection: $symbol) {
                    nameFocused = false
                }

                if canDelete {
                    DestructiveCardButton(
                        title: tr("Delete"),
                        confirmTitle: trf("Delete “%@”?", CategoryName.label(target.name))
                    ) {
                        styles.remove(CustomCategory(kind: target.kind.rawValue, name: target.name, parent: target.parent))
                        onDelete?()
                        dismiss()
                    }
                }
            }
            .padding(.horizontal, ModalBar<EmptyView, EmptyView>.margin)
            .padding(.bottom, 20)
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 620)
        #endif
        .background(DS.page)
        .onAppear {
            name = target.isNew ? "" : CategoryName.label(target.name)
            parent = target.parent
            symbol = target.isNew ? nil : CategoryName.displaySymbol(for: target.name)
            if !target.isNew && styles.isCustom(kind: target.kind, name: target.name, parent: target.parent) {
                canDelete = !hasTransactions()
            }
        }
    }

    private func hasTransactions() -> Bool {
        let kindRaw = target.kind.rawValue
        let name = target.name
        let parent = target.parent
        let descriptor: FetchDescriptor<Transaction>
        if parent.isEmpty {
            descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.kindRaw == kindRaw && $0.category == name })
        } else {
            descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.kindRaw == kindRaw && $0.category == parent && $0.subcategory == name })
        }
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        nameFocused = false
        failure = nil
        if target.isNew {
            let stats = EntryStats.latest ?? EntryStats.load(context)
            let existing = parent.isEmpty ? (stats.categories[target.kind] ?? []) : (stats.subcategories[target.kind]?[parent] ?? [])
            if existing.contains(where: { CategoryName.label($0).caseInsensitiveCompare(trimmed) == .orderedSame }) {
                Haptics.warning()
                failure = tr("A category with this name already exists.")
                return
            }
            let created = CategoryName.compose(symbol: symbol, rest: trimmed)
            styles.add(name: created, parent: parent, kind: target.kind)
            Haptics.success()
            onSave?(parent, created)
        } else {
            let renamed = CategoryRenamer.fullName(replacingLabelOf: target.name, with: trimmed, symbol: symbol)
            if renamed != target.name {
                do {
                    _ = try CategoryRenamer.rename(kind: target.kind, name: target.name, parent: target.parent,
                                                   to: renamed, in: context)
                } catch {
                    Haptics.warning()
                    failure = error.localizedDescription
                    return
                }
                Haptics.success()
                onSave?(target.parent, renamed)
            }
        }
        dismiss()
    }
}

struct CategoryIconPicker: View {
    @Binding var selection: String?
    var onPick: (() -> Void)? = nil
    @State private var group = CategoryIconLibrary.groups.first?.key ?? ""
    @State private var query = ""

    private let columns = [GridItem(.adaptive(minimum: 44, maximum: 56), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchField(placeholder: trf("Search %d icons", CategoryIconLibrary.count), text: $query)

            if query.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(CategoryIconLibrary.groups) { item in
                            Button {
                                Haptics.selection()
                                group = item.key
                            } label: {
                                Label(tr(item.title), systemImage: item.icon)
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 11)
                                    .frame(height: 32)
                                    .background(Capsule().fill(group == item.key ? DS.accentDark : DS.tile))
                                    .foregroundStyle(group == item.key ? DS.accentText : DS.textSecondary)
                            }
                            .buttonStyle(PressOpacityButtonStyle())
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(height: 34)
            }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(symbols, id: \.self) { name in
                        Button {
                            Haptics.selection()
                            selection = selection == name ? nil : name
                            onPick?()
                        } label: {
                            Image(systemName: name)
                                .font(.system(size: 18, weight: .medium))
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(selection == name ? DS.accent : DS.tile))
                                .foregroundStyle(selection == name ? DS.heroInk : DS.textPrimary)
                        }
                        .buttonStyle(PressOpacityButtonStyle())
                        .help(name)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if let selection, let match = CategoryIconLibrary.groups.first(where: { $0.symbols.contains(selection) }) {
                group = match.key
            }
        }
    }

    private var symbols: [String] {
        if !query.isEmpty { return CategoryIconLibrary.search(query) }
        return CategoryIconLibrary.groups.first { $0.key == group }?.symbols ?? []
    }
}
