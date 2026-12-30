import SwiftUI
import PeaCore

/// 开单选会员：搜索 + 列表 + 快速新建。停用会员不能选（开单会被账本拒绝）。
struct MemberPickerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var onPick: (Member) -> Void

    @State private var keyword = ""
    @State private var showingAdd = false

    private var members: [Member] {
        store.ledger.searchMembers(keyword: keyword)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    MemberSearchField(keyword: $keyword)

                    Button {
                        showingAdd = true
                    } label: {
                        Label("快速新建会员", systemImage: "person.badge.plus")
                    }
                    .buttonStyle(PeaSecondaryButtonStyle())

                    if members.isEmpty {
                        Text(keyword.isEmpty
                             ? "还没有会员，点上方「快速新建会员」建档后直接挂单"
                             : "没有匹配的会员，可以快速新建")
                            .font(.system(size: 13))
                            .foregroundStyle(PeaTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    } else {
                        PeaCard(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
                                    if index > 0 { Divider().padding(.leading, 14) }
                                    Button {
                                        onPick(member)
                                        dismiss()
                                    } label: {
                                        MemberRow(member: member)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(!member.isActive)
                                    .opacity(member.isActive ? 1 : 0.5)
                                }
                            }
                        }
                        if members.contains(where: { !$0.isActive }) {
                            Text("已停用的会员不能开单，需先在会员管理里启用。")
                                .font(.system(size: 12))
                                .foregroundStyle(PeaTheme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("选择会员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .sheet(isPresented: $showingAdd) {
                MemberEditSheet(member: nil) { newMember in
                    // 新建成功直接选中并关掉选择器，回到开单确认
                    onPick(newMember)
                    dismiss()
                }
            }
        }
        .presentationDetents([.large])
    }
}
