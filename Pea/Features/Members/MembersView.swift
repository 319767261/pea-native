import SwiftUI
import PeaCore

/// 会员等级徽标，列表、详情、开单选会员共用
struct MemberLevelBadge: View {
    var level: MemberLevel
    var isActive: Bool = true

    private var tint: Color {
        if !isActive { return PeaTheme.muted }
        switch level {
        case .regular: return PeaTheme.primaryDark
        case .silver: return PeaTheme.muted
        case .gold: return PeaTheme.warning
        case .diamond: return PeaTheme.violet
        }
    }

    var body: some View {
        Text(isActive ? "\(level.displayName) \(level.discountText)" : "已停用")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

/// 会员列表行：姓名 + 等级徽标 + 手机号/会员号，右侧余额与积分
struct MemberRow: View {
    var member: Member
    var showsChevron: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(member.name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(member.isActive ? PeaTheme.ink : PeaTheme.muted)
                        .lineLimit(1)
                    MemberLevelBadge(level: member.level, isActive: member.isActive)
                }
                Text(member.phone.isEmpty ? member.memberNo : "\(member.memberNo) · \(member.phone)")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                Text("余额 \(member.balance.formatted)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(PeaTheme.ink)
                    .monospacedDigit()
                Text("\(member.points) 积分")
                    .font(.system(size: 11))
                    .foregroundStyle(member.points < 0 ? PeaTheme.danger : PeaTheme.muted)
                    .monospacedDigit()
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PeaTheme.muted.opacity(0.6))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// 会员搜索框，列表页与开单选择器共用
struct MemberSearchField: View {
    @Binding var keyword: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(PeaTheme.muted)
            TextField("搜索姓名 / 手机号 / 会员号", text: $keyword)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !keyword.isEmpty {
                Button {
                    keyword = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(PeaTheme.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(PeaTheme.line, lineWidth: 0.8)
        )
    }
}

/// 会员管理：汇总 + 搜索 + 列表，从「我的」页进入
struct MembersView: View {
    @Environment(AppStore.self) private var store
    @State private var keyword = ""
    @State private var showingAdd = false

    private var members: [Member] {
        store.ledger.searchMembers(keyword: keyword)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                summaryCard
                MemberSearchField(keyword: $keyword)

                if members.isEmpty {
                    Text(keyword.isEmpty
                         ? "还没有会员，点右上角「新增」建第一个会员档案"
                         : "没有匹配的会员，换个姓名或手机号再试")
                        .font(.system(size: 13))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                } else {
                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
                                if index > 0 { Divider().padding(.leading, 14) }
                                NavigationLink {
                                    MemberDetailView(memberID: member.id)
                                } label: {
                                    MemberRow(member: member, showsChevron: true)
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
        .background(PeaTheme.background)
        .navigationTitle("会员管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAdd = true
                } label: {
                    Label("新增", systemImage: "plus")
                }
                .tint(PeaTheme.primaryDark)
            }
        }
        .sheet(isPresented: $showingAdd) {
            MemberEditSheet(member: nil)
        }
    }

    private var summaryCard: some View {
        PeaCard {
            HStack(spacing: 0) {
                summaryItem("会员", "\(store.ledger.members.count) 人")
                Divider().frame(height: 28)
                summaryItem("储值余额合计", store.ledger.totalMemberBalance.formatted)
                Divider().frame(height: 28)
                summaryItem("积分合计", "\(store.ledger.totalMemberPoints) 分")
            }
        }
    }

    private func summaryItem(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(PeaTheme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title).font(.system(size: 10)).foregroundStyle(PeaTheme.muted)
        }
        .frame(maxWidth: .infinity)
    }
}
