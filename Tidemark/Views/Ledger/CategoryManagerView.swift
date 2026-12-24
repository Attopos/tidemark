import SwiftUI
import SwiftData

struct CategoryManagerView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var showsDone = true

    @State private var kind: TransactionKind = .expense
    @State private var stats = EntryStats()
    @State private var editing: CategoryEditTarget?
    private let styles = CategoryStyles.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if showsDone {
                    Text(tr("Categories"))
                        .font(DS.title(20))
                        .foregroundStyle(DS.textPrimary)
                }
                Spacer()
                Button {
                    editing = CategoryEditTarget(kind: kind, name: "", parent: "", isNew: true)
                } label: {
                    Label(tr("Add"), systemImage: "plus")
                        .font(.system(size: 14, weight: .regular).monospacedDigit())
                }
                .buttonStyle(.plain)
                .foregroundStyle(DS.accentText)
                if showsDone {
                    Button(tr("Done")) { dismiss() }
                        .buttonStyle(GhostButtonStyle())
                        .keyboardShortcut(.cancelAction)
                }
            }
            Picker("", selection: $kind) {
                Text(TransactionKind.expense.displayName).tag(TransactionKind.expense)
                Text(TransactionKind.income.displayName).tag(TransactionKind.income)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            ScrollView {
                if names.isEmpty {
                    Text(tr("No categories yet"))
                        .font(DS.body)
                        .foregroundStyle(DS.textTertiary)
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(names.enumerated()), id: \.element) { index, name in
                            row(name, parent: "")
                            let children = subs(name)
                            ForEach(children, id: \.self) { sub in
                                Divider().overlay(DS.border.opacity(0.45)).padding(.leading, 46)
                                row(sub, parent: name)
                            }
                            if index < names.count - 1 {
                                Divider().overlay(DS.border.opacity(0.45)).padding(.leading, 16)
                            }
                        }
                    }
                    .background(DS.panel)
                    .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(showsDone ? 20 : 0)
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
            editing = CategoryEditTarget(kind: kind, name: name, parent: parent, isNew: false)
        } label: {
            HStack(spacing: 12) {
                CategoryIcon(name: name, kind: kind, size: indent ? 28 : 34)
                Text(CategoryName.label(name))
                    .font(.system(size: 15).monospacedDigit())
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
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
    @State private var confirmingDelete = false
    @State private var canDelete = false
    @FocusState private var nameFocused: Bool
    private let styles = CategoryStyles.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button(tr("Cancel")) { dismiss() }
                    .buttonStyle(GhostButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text(target.isNew ? tr("New category") : CategoryName.label(target.name))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                Spacer()
                Button(tr("Save")) { save() }
                    .buttonStyle(AccentButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty)
            }
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(DS.bgElevated)
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 22))
                            .foregroundStyle(DS.textPrimary)
                    } else {
                        Text(String(trimmed.prefix(1)).uppercased())
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(DS.textPrimary)
                    }
                }
                .frame(width: 52, height: 52)
                if target.isNew {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField(tr("Name"), text: $name)
                            .textFieldStyle(.plain)
                            .font(.system(size: 17))
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .onSubmit { nameFocused = false }
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(DS.bgElevated)
                            .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                        Picker(tr("Under"), selection: $parent) {
                            Text(tr("Top level")).tag("")
                            ForEach(parents, id: \.self) { Text(CategoryName.label($0)).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                } else {
                    TextField(tr("Name"), text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 17))
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .onSubmit { nameFocused = false }
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .background(DS.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                    if canDelete {
                        Button(tr("Delete"), role: .destructive) {
                            confirmingDelete = true
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                }
            }
            if let failure {
                Text(failure).font(DS.caption).foregroundStyle(DS.negative)
            }
            CategoryIconPicker(selection: $symbol) { nameFocused = false }
        }
        .padding(18)
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 600)
        #endif
        .background(DS.page)
        .confirmationDialog(trf("Delete “%@”?", CategoryName.label(target.name)),
                            isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) {
                Haptics.medium()
                styles.remove(CustomCategory(kind: target.kind.rawValue, name: target.name, parent: target.parent))
                onDelete?()
                dismiss()
            }
            Button(tr("Cancel"), role: .cancel) {}
        }
        .onAppear {
            name = target.isNew ? "" : CategoryName.label(target.name)
            parent = target.parent
            symbol = target.isNew ? nil : CategoryName.displaySymbol(for: target.name)
            if !target.isNew && styles.isCustom(kind: target.kind, name: target.name, parent: target.parent) {
                canDelete = !hasTransactions()
            }
            if target.isNew {
                Task { @MainActor in nameFocused = true }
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
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(DS.textTertiary)
                TextField(trf("Search %d icons", CategoryIconLibrary.count), text: $query)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressOpacityButtonStyle())
                    .foregroundStyle(DS.textTertiary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(DS.bgElevated)
            .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
            if query.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(CategoryIconLibrary.groups) { item in
                            Button {
                                Haptics.selection()
                                group = item.key
                            } label: {
                                Label(tr(item.title), systemImage: item.icon)
                                    .font(.system(size: 13))
                                    .padding(.horizontal, 11)
                                    .frame(height: 32)
                                    .background(Capsule().fill(group == item.key ? DS.accentDark : DS.bgElevated))
                                    .foregroundStyle(group == item.key ? DS.accentText : DS.textPrimary)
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
                                .font(.system(size: 19))
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(selection == name ? DS.accent : DS.bgElevated))
                                .foregroundStyle(selection == name ? DS.ink : DS.textPrimary)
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
