import SwiftUI
import PeaCore

struct ProductsView: View {
    @Environment(AppStore.self) private var store

    @State private var keyword = ""
    @State private var category = "全部"
    @State private var lowStockFirst = false
    @State private var editorTarget: ProductEditorTarget?
    @State private var barcodeTarget: Product?

    private var categories: [String] { ["全部"] + store.ledger.categories }

    private var list: [Product] {
        let key = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        let matched = store.ledger.products.filter { product in
            let categoryOK = category == "全部" || product.category == category
            let keyOK = key.isEmpty
                || product.code.lowercased().contains(key)
                || product.name.lowercased().contains(key)
            return categoryOK && keyOK
        }
        guard lowStockFirst else { return matched }
        return matched.sorted { lhs, rhs in
            if lhs.stock != rhs.stock { return lhs.stock < rhs.stock }
            return lhs.code < rhs.code
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    searchField
                    if lowStockFirst { lowStockBanner }
                    categoryChips

                    if list.isEmpty {
                        PeaCard {
                            VStack(spacing: 8) {
                                Text("这里还没有商品")
                                    .font(.system(size: 14, weight: .medium))
                                Text("点右上角「+」建档，或从首页「进货入库」新增")
                                    .font(.system(size: 12))
                                    .foregroundStyle(PeaTheme.muted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                    } else {
                        ForEach(list) { product in
                            productCard(product)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("商品")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editorTarget = .create
                    } label: {
                        Image(systemName: "plus")
                    }
                    .tint(PeaTheme.primaryDark)
                }
            }
            .sheet(item: $editorTarget) { target in
                ProductEditorSheet(target: target)
            }
            .sheet(item: $barcodeTarget) { product in
                BarcodeCardSheet(product: product)
            }
        }
        .onAppear { consumeJump() }
        .onChange(of: store.jump) { _, _ in consumeJump() }
    }

    /// 从「我的 → 库存」跳过来时按库存升序，让缺货的先出现。
    private func consumeJump() {
        guard let jump = store.jump else { return }
        switch jump.target {
        case .productsAll:
            lowStockFirst = false
            store.jump = nil
        case .productsLowStock:
            lowStockFirst = true
            store.jump = nil
        case .reportSales, .reportExpenses, .reportTodayReturns:
            break   // 报表页自己消费
        }
    }

    private var lowStockBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PeaTheme.primaryDark)
            Text("按库存从少到多")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PeaTheme.ink)
            Spacer()
            Button("恢复默认") { lowStockFirst = false }
                .font(.system(size: 12))
                .foregroundStyle(PeaTheme.primaryDark)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(PeaTheme.muted)
            TextField("搜货号或品名", text: $keyword)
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

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { name in
                    Button {
                        withAnimation(.snappy) { category = name }
                    } label: {
                        Text(name)
                            .font(.system(size: 13, weight: category == name ? .semibold : .regular))
                            .foregroundStyle(category == name ? .white : PeaTheme.ink)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(
                                category == name ? AnyShapeStyle(PeaTheme.primaryGradient) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(PeaTheme.line, lineWidth: category == name ? 0 : 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func productCard(_ product: Product) -> some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("[\(product.category)] \(product.name)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PeaTheme.ink)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            Text("货号 \(product.code)")
                            Text("售价 \(product.price.formatted)")
                            if !product.cost.isZero {
                                Text("进价 \(product.cost.formatted)")
                            }
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text("库存 \(product.stock)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(product.isLowStock ? PeaTheme.danger : PeaTheme.primaryDark)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            product.isLowStock ? PeaTheme.dangerSoft : PeaTheme.primarySoft,
                            in: Capsule()
                        )
                }

                HStack(spacing: 8) {
                    Button {
                        barcodeTarget = product
                    } label: {
                        Text("条码")
                    }
                    .buttonStyle(PeaCompactGhostStyle())

                    Button {
                        editorTarget = .edit(product)
                    } label: {
                        Text("编辑")
                    }
                    .buttonStyle(PeaCompactGhostStyle())

                    Spacer()
                }
            }
        }
    }
}

struct PeaCompactGhostStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(PeaTheme.primaryDark)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: - 编辑器

enum ProductEditorTarget: Identifiable {
    case create
    case edit(Product)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let product): return product.id.uuidString
        }
    }
}

struct ProductEditorSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let target: ProductEditorTarget

    @State private var name = ""
    @State private var code = ""
    @State private var category = ""
    @State private var priceText = ""
    @State private var costText = ""
    @State private var stockText = "0"
    @State private var lowText = "3"
    @State private var showDeleteConfirm = false
    @State private var showScanner = false

    private var isEditing: Bool {
        if case .edit = target { return true }
        return false
    }

    private var existing: Product? {
        if case .edit(let product) = target { return product }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    PeaCard {
                        VStack(spacing: 14) {
                            field("商品名称", text: $name, placeholder: "如：纯棉家居服")
                            Divider()
                            codeRow
                            Divider()
                            HStack {
                                Text("分类").font(.system(size: 14, weight: .medium))
                                Spacer()
                                Picker("分类", selection: $category) {
                                    ForEach(store.ledger.categories, id: \.self) { Text($0).tag($0) }
                                }
                                .pickerStyle(.menu)
                                .tint(PeaTheme.primaryDark)
                            }
                        }
                    }

                    PeaCard {
                        VStack(spacing: 14) {
                            field("售价", text: $priceText, placeholder: "0.00", keyboard: .decimalPad, money: true)
                            Divider()
                            field("进价", text: $costText, placeholder: "0.00", keyboard: .decimalPad, money: true)
                            Divider()
                            field("库存", text: $stockText, placeholder: "0", keyboard: .numberPad)
                            Divider()
                            field("低库存预警线", text: $lowText, placeholder: "3", keyboard: .numberPad)
                        }
                    }

                    Button {
                        save()
                    } label: {
                        Text(isEditing ? "保存修改" : "保存商品")
                    }
                    .buttonStyle(PeaPrimaryButtonStyle())
                    .disabled(!canSave)

                    if let product = existing {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Text("删除这个商品")
                        }
                        .buttonStyle(PeaSecondaryButtonStyle())
                        .confirmationDialog(
                            "删除后库存与历史流水怎么处理？",
                            isPresented: $showDeleteConfirm,
                            titleVisibility: .visible
                        ) {
                            Button("删除商品，保留历史流水", role: .destructive) {
                                store.mutate { ledger -> Bool in
                                    ledger.deleteProduct(id: product.id)
                                    return true
                                }
                                store.show("商品已删除，历史流水保留", kind: .success)
                                dismiss()
                            }
                            Button("取消", role: .cancel) {}
                        } message: {
                            Text("卖过的流水不会被删掉，报表数字不变；只是之后不能再卖这件。")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle(isEditing ? "编辑商品" : "新增商品")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear(perform: load)
            // 扫到的条码直接填进货号，省去手敲一长串数字
            .sheet(isPresented: $showScanner) {
                BarcodeScannerSheet { scanned in
                    code = scanned
                }
            }
        }
        .presentationDetents([.large])
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !code.trimmingCharacters(in: .whitespaces).isEmpty
            && (Money(string: priceText) ?? .zero) > .zero
    }

    /// 货号一行：右侧多一个扫码按钮，扫到的条码直接填进来。
    private var codeRow: some View {
        HStack(spacing: 8) {
            Text("货号").font(.system(size: 14, weight: .medium))
            Spacer(minLength: 8)
            TextField("如：6901234567890", text: $code)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .frame(maxWidth: 150)
            Button {
                showScanner = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 13, weight: .semibold))
                    Text("扫码").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(PeaTheme.primaryDark)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func field(
        _ title: String,
        text: Binding<String>,
        placeholder: String,
        keyboard: UIKeyboardType = .default,
        money: Bool = false
    ) -> some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .medium))
            Spacer()
            if money { Text("¥").foregroundStyle(PeaTheme.muted) }
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 170)
                .monospacedDigit()
        }
    }

    private func load() {
        guard let product = existing else {
            category = store.ledger.categories.first ?? "家居服"
            return
        }
        name = product.name
        code = product.code
        category = product.category
        priceText = product.price.plainString
        costText = product.cost.plainString
        stockText = "\(product.stock)"
        lowText = "\(product.lowStock)"
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedCode = code.trimmingCharacters(in: .whitespaces)
        let price = Money(string: priceText) ?? .zero
        let cost = Money(string: costText) ?? .zero
        let stock = Int(stockText) ?? 0
        let low = Int(lowText) ?? 3

        if var product = existing {
            product.name = trimmedName
            product.code = trimmedCode
            product.category = category
            product.price = price
            product.cost = cost
            product.stock = max(0, stock)
            product.lowStock = low
            let updated = store.mutate { ledger -> Bool in
                try ledger.updateProduct(product)
                return true
            }
            guard updated == true else { return }
            store.show("修改已保存", kind: .success)
        } else {
            let created: Product? = store.mutate { ledger in
                try ledger.addProduct(
                    code: trimmedCode,
                    name: trimmedName,
                    category: category,
                    price: price,
                    cost: cost,
                    stock: max(0, stock),
                    lowStock: low
                )
            }
            guard created != nil else { return }
            store.show("商品已保存", kind: .success)
        }
        dismiss()
    }
}
