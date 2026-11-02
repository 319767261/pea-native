import SwiftUI
import PeaCore

/// 进货入库：选已有商品，填数量与进货价；进货价会覆盖商品当前进价。
struct PurchaseSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var selected: Product?
    @State private var quantity = 10
    @State private var costText = ""
    @State private var scannerPresented = false
    @State private var newCode: String?
    @State private var newName = ""
    @State private var newPrice = ""
    @State private var newCost = ""
    @State private var newQuantity = "1"
    @State private var newCategory = ""
    @State private var newLow = "10"

    private var matches: [Product] {
        let key = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return Array(store.ledger.products.prefix(12)) }
        return store.ledger.products.filter {
            $0.code.lowercased().contains(key) || $0.name.lowercased().contains(key)
        }
    }

    private var cost: Money { Money(string: costText) ?? .zero }
    private var total: Money { cost * quantity }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let code = newCode {
                        createView(code)
                    } else if let product = selected {
                        PeaCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("[\(product.category)] \(product.name)")
                                    .font(.system(size: 16, weight: .semibold))
                                HStack(spacing: 12) {
                                    Text("货号 \(product.code)")
                                    Text("库存 \(product.stock) 件")
                                    Text("现进价 \(product.cost.formatted)")
                                }
                                .font(.system(size: 11))
                                .foregroundStyle(PeaTheme.muted)
                            }
                        }

                        PeaCard {
                            VStack(spacing: 14) {
                                HStack {
                                    Text("进货数量").font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    HStack(spacing: 0) {
                                        Button { if quantity > 1 { quantity -= 1 } } label: {
                                            Image(systemName: "minus").frame(width: 38, height: 34)
                                        }
                                        TextField("10", value: $quantity, format: .number)
                                            .keyboardType(.numberPad)
                                            .multilineTextAlignment(.center)
                                            .frame(width: 54)
                                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                                        Button { quantity += 1 } label: {
                                            Image(systemName: "plus").frame(width: 38, height: 34)
                                        }
                                    }
                                    .foregroundStyle(PeaTheme.success)
                                    .background(PeaTheme.successSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }

                                Divider()

                                HStack {
                                    Text("进货价").font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Text("¥").foregroundStyle(PeaTheme.muted)
                                        TextField("0.00", text: $costText)
                                            .keyboardType(.decimalPad)
                                            .multilineTextAlignment(.trailing)
                                            .frame(width: 100)
                                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                    }
                                }

                                Divider()

                                HStack {
                                    Text("进货总额").font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    AmountText(money: total, size: 22)
                                }
                            }
                        }

                        Button {
                            confirm(product)
                        } label: {
                            Text("确认入库")
                        }
                        .buttonStyle(PeaPrimaryButtonStyle())
                        .disabled(quantity < 1 || cost <= .zero)
                        .opacity(cost <= .zero ? 0.5 : 1)

                        Button("重新选择商品") {
                            withAnimation(.snappy) {
                                selected = nil
                                keyword = ""
                            }
                        }
                        .buttonStyle(PeaSecondaryButtonStyle())
                    } else {
                        searchField
                        PeaCard(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(matches.enumerated()), id: \.element.id) { index, product in
                                    if index > 0 { Divider().padding(.leading, 14) }
                                    Button { select(product) } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(product.name).font(.system(size: 15, weight: .medium))
                                                Text("货号 \(product.code) · 库存 \(product.stock)")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(PeaTheme.muted)
                                            }
                                            Spacer()
                                            Text(product.cost.formatted)
                                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                                .foregroundStyle(PeaTheme.muted)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 11)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                if matches.isEmpty {
                                    Text("没有匹配的商品")
                                        .font(.system(size: 13))
                                        .foregroundStyle(PeaTheme.muted)
                                        .padding(16)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("进货入库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if selected == nil && newCode == nil {
                        Button {
                            scannerPresented = true
                        } label: {
                            Label("扫码", systemImage: "barcode.viewfinder")
                        }
                        .tint(PeaTheme.success)
                    }
                }
            }
            .sheet(isPresented: $scannerPresented) {
                BarcodeScannerSheet { code in handleScan(code) }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: 扫到未知条码 → 现场建档入库

    private func createView(_ code: String) -> some View {
        Group {
            PeaCard {
                VStack(spacing: 14) {
                    HStack {
                        Text("新条码").font(.system(size: 14, weight: .medium))
                        Spacer()
                        Text(code)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PeaTheme.success)
                    }
                    Text("这个条码还没建档，填好下面几项就能直接入库")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            PeaCard {
                VStack(spacing: 14) {
                    labeledField("商品名称", text: $newName, placeholder: "如：纯棉家居服")
                    Divider()
                    HStack {
                        Text("分类").font(.system(size: 14, weight: .medium))
                        Spacer()
                        Picker("分类", selection: $newCategory) {
                            ForEach(store.ledger.categories, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .tint(PeaTheme.success)
                    }
                    Divider()
                    labeledField("售价", text: $newPrice, placeholder: "0.00", keyboard: .decimalPad, money: true)
                    Divider()
                    labeledField("进货价", text: $newCost, placeholder: "0.00", keyboard: .decimalPad, money: true)
                    Divider()
                    labeledField("入库数量", text: $newQuantity, placeholder: "1", keyboard: .numberPad)
                    Divider()
                    labeledField("低库存预警线", text: $newLow, placeholder: "10", keyboard: .numberPad)
                }
            }

            Button {
                createAndPurchase(code)
            } label: {
                Text("建档并入库")
            }
            .buttonStyle(PeaPrimaryButtonStyle())
            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty
                      || (Money(string: newPrice) ?? .zero) <= .zero
                      || (Money(string: newCost) ?? .zero) <= .zero
                      || (Int(newQuantity) ?? 0) < 1)

            Button("取消建档") {
                withAnimation(.snappy) { newCode = nil }
            }
            .buttonStyle(PeaSecondaryButtonStyle())
        }
    }

    private func labeledField(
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
                .frame(maxWidth: 150)
                .monospacedDigit()
        }
    }

    private func handleScan(_ code: String) {
        scannerPresented = false
        if let product = store.ledger.products.first(where: { $0.code == code }) {
            select(product)
            return
        }
        // 未知条码：进入建档流程
        withAnimation(.snappy) {
            selected = nil
            newCode = code
            newName = ""
            newPrice = ""
            newCost = ""
            newQuantity = "1"
            newLow = "10"
            newCategory = store.ledger.categories.first ?? "家居服"
        }
    }

    private func createAndPurchase(_ code: String) {
        let name = newName.trimmingCharacters(in: .whitespaces)
        let price = Money(string: newPrice) ?? .zero
        let cost = Money(string: newCost) ?? .zero
        let quantity = Int(newQuantity) ?? 1
        let low = Int(newLow) ?? 10

        let product: Product? = store.mutate { ledger in
            try ledger.purchaseNewProduct(
                code: code,
                name: name,
                category: newCategory,
                price: price,
                cost: cost,
                quantity: quantity,
                lowStock: low
            )
        }
        guard let product else { return }
        store.show("已建档并入库：\(product.name) +\(quantity) 件", kind: .success)
        newCode = nil
        dismiss()
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(PeaTheme.muted)
            TextField("输入货号或品名", text: $keyword)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(PeaTheme.line, lineWidth: 0.8)
        )
    }

    private func select(_ product: Product) {
        withAnimation(.snappy) {
            selected = product
            quantity = 10
            costText = product.cost.isZero ? "" : product.cost.plainString
        }
    }

    private func confirm(_ product: Product) {
        let qty = quantity
        let unitCost = cost
        let record: Purchase? = store.mutate { ledger in
            try ledger.recordPurchase(productID: product.id, quantity: qty, cost: unitCost)
        }
        guard let record else { return }
        store.show("入库成功：\(record.name) +\(qty) 件，\(record.total.formatted)", kind: .success)
        dismiss()
    }
}
