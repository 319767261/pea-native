import SwiftUI
import PeaCore

/// 库存盘点：按分类分块列出商品，逐行填实际数量。
///
/// 商品一多，平铺成一条长列表就找不到重点，所以这里做了三件事：
///   1. 顶部一条横向分类条，点一下只看这一类，还能看到每类有多少件；
///   2. 看「全部」时按分类分成几张卡，每张卡自带标题和「几项差异」；
///   3. 填过的行整行变色，旁边标出「多 2」「少 1」，扫一眼就知道改了哪些。
struct StocktakeSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    /// nil 表示看全部
    @State private var category: String?
    @State private var counts: [UUID: String] = [:]
    @FocusState private var focusedProduct: UUID?

    // MARK: 数据

    private var trimmedKeyword: String {
        keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 只留真有商品的分类：建了分类还没上货时，点进去是空的，不如不显示
    private var categories: [String] {
        let used = Set(store.ledger.products.map(\.category))
        var ordered: [String] = []
        for name in store.ledger.categories where used.contains(name) && !ordered.contains(name) {
            ordered.append(name)
        }
        for name in store.ledger.products.map(\.category) where !ordered.contains(name) {
            ordered.append(name)
        }
        return ordered
    }

    private var visibleProducts: [Product] {
        var list = store.ledger.products
        if let category {
            list = list.filter { $0.category == category }
        }
        let key = trimmedKeyword.lowercased()
        if !key.isEmpty {
            list = list.filter {
                $0.code.lowercased().contains(key) || $0.name.lowercased().contains(key)
            }
        }
        return list
    }

    private var isFiltering: Bool {
        category != nil || !trimmedKeyword.isEmpty
    }

    private struct Section: Identifiable {
        var title: String?
        var products: [Product]
        var id: String { title ?? "__all__" }
    }

    private var sections: [Section] {
        let list = visibleProducts
        // 已经筛选过就不再分组：用户清楚自己看的是哪一类，多一层标题反而添乱
        guard !isFiltering else { return [Section(title: nil, products: list)] }

        var buckets: [String: [Product]] = [:]
        for product in list {
            buckets[product.category, default: []].append(product)
        }
        return categories.compactMap { name in
            guard let items = buckets[name], !items.isEmpty else { return nil }
            return Section(title: name, products: items)
        }
    }

    private func typedCount(_ product: Product) -> Int {
        Int(counts[product.id] ?? "") ?? product.stock
    }

    /// 实际填的减账面：正数是多出来，负数是少了
    private func difference(_ product: Product) -> Int {
        typedCount(product) - product.stock
    }

    private var changedCount: Int {
        store.ledger.products.reduce(0) { $0 + (difference($1) == 0 ? 0 : 1) }
    }

    private func changedCount(in products: [Product]) -> Int {
        products.reduce(0) { $0 + (difference($1) == 0 ? 0 : 1) }
    }

    // MARK: 界面

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    searchField
                    categoryBar

                    Text("逐行填写实际库存，确认后自动调整并生成盘点记录")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)

                    if sections.isEmpty {
                        emptyState
                    } else {
                        ForEach(sections) { section in
                            sectionView(section)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PeaTheme.background)
            .navigationTitle("库存盘点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focusedProduct = nil }
                }
            }
            .safeAreaInset(edge: .bottom) {
                footer
            }
        }
        .presentationDetents([.large])
        .onAppear(perform: seedCounts)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(PeaTheme.muted)
            TextField("搜索品名或货号，快速定位", text: $keyword)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !keyword.isEmpty {
                Button { keyword = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(PeaTheme.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(PeaTheme.line, lineWidth: 0.8)
        )
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip("全部", count: store.ledger.products.count, active: category == nil) {
                    category = nil
                }
                ForEach(categories, id: \.self) { name in
                    categoryChip(
                        name,
                        count: store.ledger.products.reduce(0) { $0 + ($1.category == name ? 1 : 0) },
                        active: category == name
                    ) {
                        category = name
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func categoryChip(_ title: String, count: Int, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(active ? .white.opacity(0.85) : PeaTheme.muted)
                    .monospacedDigit()
            }
            .font(.system(size: 13, weight: active ? .semibold : .regular))
            .foregroundStyle(active ? .white : PeaTheme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                active ? AnyShapeStyle(PeaTheme.violet) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(PeaTheme.line, lineWidth: active ? 0 : 0.8)
            )
            .shadow(color: active ? PeaTheme.violet.opacity(0.25) : .clear, radius: 6, y: 3)
        }
        .buttonStyle(.plain)
    }

    private func sectionView(_ section: Section) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title = section.title {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PeaTheme.ink.opacity(0.75))
                    Text("\(section.products.count) 件")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                    Spacer(minLength: 0)
                    if changedCount(in: section.products) > 0 {
                        Text("\(changedCount(in: section.products)) 项差异")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(PeaTheme.warning)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(PeaTheme.warningSoft, in: Capsule())
                    }
                }
                .padding(.horizontal, 4)
            }

            PeaCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(section.products.enumerated()), id: \.element.id) { index, product in
                        if index > 0 { Divider().padding(.leading, 14) }
                        row(product)
                    }
                }
                // 改动行的底色是矩形，不裁一下会在卡片圆角处冒出两个直角
                .clipShape(RoundedRectangle(cornerRadius: PeaTheme.cardRadius, style: .continuous))
            }
        }
    }

    private func row(_ product: Product) -> some View {
        let diff = difference(product)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(product.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PeaTheme.ink)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("货号 \(product.code)")
                    Text("账面 \(product.stock)")
                    if diff != 0 {
                        Text(diff > 0 ? "多 \(diff)" : "少 \(-diff)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(diff > 0 ? PeaTheme.success : PeaTheme.danger, in: Capsule())
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(PeaTheme.muted)
                .lineLimit(1)
            }
            Spacer(minLength: 6)
            TextField("\(product.stock)", text: binding(for: product))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 74)
                .padding(.vertical, 7)
                .background(
                    diff == 0 ? PeaTheme.primarySoft : PeaTheme.warningSoft,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(diff == 0 ? PeaTheme.ink : PeaTheme.warning)
                .monospacedDigit()
                .focused($focusedProduct, equals: product.id)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(diff == 0 ? Color.clear : PeaTheme.warningSoft.opacity(0.4))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "shippingbox")
                .font(.system(size: 28))
                .foregroundStyle(PeaTheme.muted.opacity(0.55))
            Text(emptyText)
                .font(.system(size: 13))
                .foregroundStyle(PeaTheme.muted)
                .multilineTextAlignment(.center)
            if isFiltering {
                Button("清除筛选") {
                    withAnimation(.snappy) {
                        category = nil
                        keyword = ""
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PeaTheme.violet)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var emptyText: String {
        if store.ledger.products.isEmpty { return "还没有商品，先去「商品」页添加" }
        if !trimmedKeyword.isEmpty { return "没有匹配「\(trimmedKeyword)」的商品" }
        if let category { return "「\(category)」下还没有商品" }
        return "没有可盘点的商品"
    }

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if changedCount > 0 {
                    Text("\(changedCount) 项有差异")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PeaTheme.warning)
                } else {
                    Text("暂无改动")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PeaTheme.ink)
                }
                Text(footerSubtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(PeaTheme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                confirm()
            } label: {
                Text("确认盘点").padding(.horizontal, 8)
            }
            .buttonStyle(PeaButtonCompactStyle(tint: PeaTheme.violet))
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private var footerSubtitle: String {
        let total = store.ledger.products.count
        if isFiltering {
            return "共 \(total) 个商品 · 当前显示 \(visibleProducts.count) 个"
        }
        return "共 \(total) 个商品"
    }

    // MARK: 动作

    private func binding(for product: Product) -> Binding<String> {
        Binding(
            get: { counts[product.id] ?? "\(product.stock)" },
            set: { counts[product.id] = $0 }
        )
    }

    private func seedCounts() {
        guard counts.isEmpty else { return }
        for product in store.ledger.products {
            counts[product.id] = "\(product.stock)"
        }
    }

    private func confirm() {
        var input: [UUID: Int] = [:]
        for product in store.ledger.products {
            input[product.id] = typedCount(product)
        }
        let record: Stocktake? = store.mutate { ledger in
            ledger.applyStocktake(counts: input)
        }
        guard let record else { return }
        if record.items.isEmpty {
            store.show("盘点完成，账实相符", kind: .success)
        } else {
            store.show("盘点完成：\(record.items.count) 项库存已调整", kind: .success)
        }
        dismiss()
    }
}

/// 固定底栏用的小号实心按钮
struct PeaButtonCompactStyle: ButtonStyle {
    var tint: Color = PeaTheme.primaryDark

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 11)
            .padding(.horizontal, 18)
            .background(tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}
