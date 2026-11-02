import SwiftUI
import PeaCore

struct CategorySheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var deleting: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(store.ledger.categories.enumerated()), id: \.element) { index, name in
                                if index > 0 { Divider().padding(.leading, 14) }
                                HStack {
                                    Text(name)
                                        .font(.system(size: 15))
                                        .foregroundStyle(PeaTheme.ink)
                                    Spacer()
                                    Text("\(count(of: name)) 个商品")
                                        .font(.system(size: 11))
                                        .foregroundStyle(PeaTheme.muted)
                                    Button {
                                        deleting = name
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 13))
                                            .foregroundStyle(PeaTheme.danger)
                                            .padding(6)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }
                    }

                    PeaCard {
                        HStack(spacing: 10) {
                            TextField("新增分类，如：外套", text: $newName)
                                .autocorrectionDisabled()
                            Button {
                                add()
                            } label: {
                                Text("添加")
                            }
                            .buttonStyle(PeaButtonCompactStyle())
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }

                    Text("分类下还有商品时不能删除，先把商品移到别的分类。")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("分类管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .confirmationDialog(
                "删除分类「\(deleting ?? "")」？",
                isPresented: Binding(
                    get: { deleting != nil },
                    set: { if !$0 { deleting = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let name = deleting { remove(name) }
                }
                Button("取消", role: .cancel) { deleting = nil }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func count(of category: String) -> Int {
        store.ledger.products.filter { $0.category == category }.count
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        let ok = store.mutate { ledger -> Bool in
            try ledger.addCategory(name)
            return true
        }
        if ok == true {
            newName = ""
            store.show("分类已添加", kind: .success)
        }
    }

    private func remove(_ name: String) {
        let ok = store.mutate { ledger -> Bool in
            try ledger.deleteCategory(name)
            return true
        }
        if ok == true {
            store.show("分类已删除", kind: .success)
        } else {
            store.show("该分类下还有商品，先移走再删", kind: .failure)
        }
        deleting = nil
    }
}
