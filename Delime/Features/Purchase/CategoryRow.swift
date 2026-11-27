import DelimeCore
import PhotosUI
import SwiftData
import SwiftUI

// MARK: - Category

/// The suggestion first, then recent categories, then "More" (SPEC §5.4).
struct CategoryRow: View {
    @Binding var selection: UUID?
    @Binding var picked: Bool
    @Binding var showsMore: Bool
    var suggestion: UUID?
    @Query(filter: #Predicate<Category> { !$0.isArchived }, sort: \Category.sortIndex) private var categories: [Category]
    @Query(sort: \Purchase.createdAt, order: .reverse) private var recentPurchases: [Purchase]

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            // Chips wider than the screen can't scroll into view: one row per choice instead.
            ForEach(shown.prefix(4)) { category in
                Button {
                    selection = category.id
                    picked = true
                } label: {
                    HStack(spacing: Spacing.m) {
                        CategoryBadge(symbol: category.symbol, colorIndex: category.colorIndex, size: .small)
                        Text(category.name)
                        Spacer(minLength: 0)
                        if category.id == selection {
                            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                                .imageScale(.small)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        }
                    }
                    .contentShape(.rect)
                }
                .tint(.primary)
                .accessibilityAddTraits(category.id == selection ? .isSelected : [])
            }
            Button("More categories", systemImage: "ellipsis.circle") { showsMore = true }
        } else {
            // Wraps instead of scrolling, so every choice and More are in view.
            FlowLayout {
                ForEach(shown) { category in
                    CategoryChip(category: category, isSelected: category.id == selection) {
                        selection = category.id
                        picked = true
                    }
                }
                Button {
                    showsMore = true
                } label: {
                    Label("More", systemImage: "ellipsis")
                        .padding(.horizontal, Spacing.m)
                        .frame(minHeight: 44)
                        .foregroundStyle(.primary)
                        .background(Color(.tertiarySystemFill), in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("More categories"))
            }
            .padding(.vertical, Spacing.xs)
        }
    }

    /// The selected one (when it isn't otherwise shown), the suggestion, then the 4 most recent.
    private var shown: [Category] {
        var ids: [UUID] = []
        func add(_ id: UUID?) { if let id, !ids.contains(id) { ids.append(id) } }
        add(selection)
        add(suggestion)
        for purchase in recentPurchases.prefix(60) where ids.count < 4 { add(purchase.category?.id) }
        for category in categories where ids.count < 4 { add(category.id) }
        return ids.compactMap { id in categories.first { $0.id == id } }
    }
}

struct CategoryChip: View {
    let category: Category
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s) {
                CategoryBadge(symbol: category.symbol, colorIndex: category.colorIndex, size: .small)
                Text(category.name).lineLimit(1)
                if isSelected {
                    Image(systemName: "checkmark").font(.footnote.weight(.bold))
                }
            }
            .padding(.leading, Spacing.xs)
            .padding(.trailing, Spacing.m)
            .frame(minHeight: 44)
            .foregroundStyle(.primary)
            .background(isSelected ? Color.accentColor.opacity(0.18) : Color(.tertiarySystemFill), in: .capsule)
            .overlay {
                if isSelected { Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Every active category in a grid; the purchase editor's "More".
struct CategoryPickerSheet: View {
    @Binding var selection: UUID?
    let onPick: () -> Void
    @State private var creates = false
    @Query(sort: \Category.sortIndex) private var everyCategory: [Category]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(filter: #Predicate<Category> { !$0.isArchived }, sort: \Category.sortIndex) private var categories: [Category]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s, alignment: .top),
                                         count: typeSize.isAccessibilitySize ? 2 : 4), spacing: Spacing.m) {
                    ForEach(categories) { category in
                        Button {
                            selection = category.id
                            onPick()
                            dismiss()
                        } label: {
                            VStack(spacing: Spacing.xs) {
                                CategoryBadge(symbol: category.symbol, colorIndex: category.colorIndex, size: .large)
                                    .padding(Spacing.xs)
                                    .overlay {
                                        if category.id == selection { Circle().strokeBorder(Color.brand, lineWidth: 3) }
                                    }
                                Text(category.name)
                                    .font(.caption)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64, alignment: .top)
                            .padding(.vertical, Spacing.xs)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(category.id == selection ? .isSelected : [])
                    }
                }
                .padding(Spacing.l)
                Button("New category…", systemImage: "plus") { creates = true }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .padding(.bottom, Spacing.xl)
            }
            .sheet(isPresented: $creates) {
                CategoryEditorSheet(category: nil, newColor: CategoriesView.leastUsedColor(everyCategory)) { created in
                    selection = created.id
                    onPick()
                    dismiss()
                }
            }
            .navigationTitle("Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
