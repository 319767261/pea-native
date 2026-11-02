import SwiftUI
import PeaCore

/// 费用支出：列表 + 记一笔。保存后回到列表，与网页版一致。
struct ExpenseSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var editing: Expense?
    @State private var isComposing = false
    @State private var category = Expense.defaultCategories[0]
    @State private var amountText = ""
    @State private var note = ""

    private var list: [Expense] {
        store.ledger.expenses.sorted { $0.time > $1.time }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isComposing || editing != nil {
                    editor
                } else {
                    listView
                }
            }
            .background(PeaTheme.background)
            .navigationTitle(editing == nil ? (isComposing ? "记费用" : "费用支出") : "编辑费用")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if isComposing || editing != nil {
                        Button("返回") { closeEditor() }
                    } else {
                        Button("关闭") { dismiss() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !isComposing && editing == nil {
                        Button {
                            startCompose()
                        } label: {
                            Label("记一笔", systemImage: "plus")
                        }
                        .tint(PeaTheme.primaryDark)
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: 列表

    private var listView: some View {
        ScrollView {
            VStack(spacing: 12) {
                if list.isEmpty {
                    Text("暂无费用记录，点右上角「记一笔」开始")
                        .font(.system(size: 13))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                } else {
                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { index, expense in
                                if index > 0 { Divider().padding(.leading, 14) }
                                Button { startEdit(expense) } label: {
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(expense.note.isEmpty ? expense.category : "\(expense.category) · \(expense.note)")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(PeaTheme.ink)
                                                .lineLimit(1)
                                            Text(expense.time.formatted(.dateTime.month().day().hour().minute()))
                                                .font(.system(size: 11))
                                                .foregroundStyle(PeaTheme.muted)
                                        }
                                        Spacer(minLength: 8)
                                        Text(expense.amount.formatted)
                                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                                            .foregroundStyle(PeaTheme.warning)
                                            .monospacedDigit()
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    // MARK: 编辑

    private var editor: some View {
        ScrollView {
            VStack(spacing: 12) {
                PeaCard {
                    VStack(spacing: 14) {
                        HStack {
                            Text("费用类别").font(.system(size: 14, weight: .medium))
                            Spacer()
                            Picker("类别", selection: $category) {
                                ForEach(Expense.defaultCategories, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.menu)
                            .tint(PeaTheme.primaryDark)
                        }

                        Divider()

                        HStack {
                            Text("金额").font(.system(size: 14, weight: .medium))
                            Spacer()
                            HStack(spacing: 4) {
                                Text("¥").foregroundStyle(PeaTheme.muted)
                                TextField("0.00", text: $amountText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 120)
                                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            }
                        }

                        Divider()

                        HStack {
                            Text("备注").font(.system(size: 14, weight: .medium))
                            Spacer()
                            TextField("可选", text: $note)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 200)
                        }
                    }
                }

                Button { save() } label: {
                    Text("保存")
                }
                .buttonStyle(PeaPrimaryButtonStyle())
                .disabled((Money(string: amountText) ?? .zero) <= .zero)

                if let expense = editing {
                    Button(role: .destructive) {
                        store.mutate { ledger -> Bool in
                            ledger.deleteExpense(id: expense.id)
                            return true
                        }
                        store.show("费用已删除", kind: .success)
                        closeEditor()
                    } label: {
                        Text("删除这条费用")
                    }
                    .buttonStyle(PeaSecondaryButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private func startCompose() {
        category = Expense.defaultCategories[0]
        amountText = ""
        note = ""
        editing = nil
        withAnimation(.snappy) { isComposing = true }
    }

    private func startEdit(_ expense: Expense) {
        category = Expense.defaultCategories.contains(expense.category) ? expense.category : Expense.defaultCategories[0]
        amountText = expense.amount.plainString
        note = expense.note
        editing = expense
        isComposing = true
    }

    private func closeEditor() {
        withAnimation(.snappy) {
            isComposing = false
            editing = nil
        }
    }

    private func save() {
        guard let amount = Money(string: amountText), amount > .zero else { return }
        let trimmedNote = note.trimmingCharacters(in: .whitespaces)

        if var existing = editing {
            existing.category = category
            existing.amount = amount
            existing.note = trimmedNote
            store.mutate { ledger in
                try ledger.updateExpense(existing)
            }
            store.show("费用已修改", kind: .success)
        } else {
            store.mutate { ledger in
                try ledger.recordExpense(category: category, amount: amount, note: trimmedNote)
            }
            store.show("费用已记录", kind: .success)
        }
        closeEditor()
    }
}
