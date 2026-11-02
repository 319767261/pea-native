import SwiftUI
import PeaCore

/// 库存盘点：列表独立滚动，确认按钮固定在底部；
/// 顶部搜索可定位到具体商品，底栏实时显示改动了几项。
struct StocktakeSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var counts: [UUID: String] = [:]
    @FocusState private var focusedProduct: UUID?

    private var products: [Product] {
        let key = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return store.ledger.products }
        return store.ledger.products.filter {
            $0.code.lowercased().contains(key) || $0.name.lowercased().contains(key)
        }
    }

    private var changedCount: Int {
        store.ledger.products.reduce(0) { partial, product in
            let typed = Int(counts[product.id] ?? "") ?? product.stock
            return partial + (typed == product.stock ? 0 : 1)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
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

                    Text("逐行填写实际库存，确认后自动调整并生成盘点记录")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(products.enumerated()), id: \.element.id) { index, product in
                                if index > 0 { Divider().padding(.leading, 14) }
                                row(product)
                            }
                            if products.isEmpty {
                                Text("没有匹配的商品")
                                    .font(.system(size: 13))
                                    .foregroundStyle(PeaTheme.muted)
                                    .padding(16)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PeaTheme.background)
            .navigationTitle("库存盘点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                footer
            }
        }
        .presentationDetents([.large])
        .onAppear(perform: seedCounts)
    }

    private func row(_ product: Product) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(product.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PeaTheme.ink)
                    .lineLimit(1)
                Text("货号 \(product.code) · 账面 \(product.stock) 件")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
            Spacer(minLength: 6)
            TextField("\(product.stock)", text: binding(for: product))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 76)
                .padding(.vertical, 7)
                .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .focused($focusedProduct, equals: product.id)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if changedCount > 0 {
                    Text("\(changedCount) 项有差异").font(.system(size: 12, weight: .semibold))
                } else {
                    Text("共 \(store.ledger.products.count) 个商品，暂无改动")
                        .font(.system(size: 12))
                }
                Text(keyword.isEmpty ? "填完直接点右边确认" : "筛选 \(products.count) 项")
                    .font(.system(size: 10))
                    .foregroundStyle(PeaTheme.muted)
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
            let text = counts[product.id] ?? "\(product.stock)"
            input[product.id] = Int(text) ?? product.stock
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
