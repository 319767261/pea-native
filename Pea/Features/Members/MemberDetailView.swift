import SwiftUI
import PeaCore

/// 会员详情：档案、余额/积分/累计消费、充值与调整、账务流水、消费记录
struct MemberDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var memberID: UUID

    @State private var showingEdit = false
    @State private var showingRecharge = false
    @State private var showingAdjust = false
    @State private var showingDeleteConfirm = false
    @State private var showingDeactivateConfirm = false

    private var member: Member? {
        store.ledger.member(id: memberID)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let member {
                    header(member)
                    statsCard(member)
                    actionButtons(member)
                    salesCard(member)
                    transactionsCard(member)
                    dangerZone(member)
                } else {
                    Text("这个会员已被删除")
                        .font(.system(size: 13))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(PeaTheme.background)
        .navigationTitle(member?.name ?? "会员详情")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingEdit) {
            if let member {
                MemberEditSheet(member: member)
            }
        }
        .sheet(isPresented: $showingRecharge) {
            if let member {
                RechargeSheet(member: member)
            }
        }
        .sheet(isPresented: $showingAdjust) {
            if let member {
                AdjustSheet(member: member)
            }
        }
    }

    // MARK: 头部与统计

    private func header(_ member: Member) -> some View {
        PeaCard {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(PeaTheme.primaryGradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(member.name).font(.system(size: 18, weight: .bold))
                        MemberLevelBadge(level: member.level, isActive: member.isActive)
                    }
                    Text(member.phone.isEmpty
                         ? "\(member.memberNo) · \(PeaDate.dayLabel(member.createdAt)) 建档"
                         : "\(member.memberNo) · \(member.phone)")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.muted)
                    if !member.note.isEmpty {
                        Text(member.note)
                            .font(.system(size: 12))
                            .foregroundStyle(PeaTheme.muted)
                    }
                }
                Spacer()
            }
        }
    }

    private func statsCard(_ member: Member) -> some View {
        PeaCard {
            HStack(spacing: 0) {
                statItem("储值余额", member.balance.formatted)
                Divider().frame(height: 28)
                statItem("积分", "\(member.points) 分")
                Divider().frame(height: 28)
                statItem("累计消费", member.totalSpent.formatted)
            }
        }
    }

    private func statItem(_ title: String, _ value: String) -> some View {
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

    // MARK: 操作

    private func actionButtons(_ member: Member) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    showingRecharge = true
                } label: {
                    Label("充值", systemImage: "plus.circle")
                }
                .buttonStyle(PeaPrimaryButtonStyle())
                .disabled(!member.isActive)
                .opacity(member.isActive ? 1 : 0.5)

                Button {
                    showingAdjust = true
                } label: {
                    Label("调整", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
            }
            Button {
                showingEdit = true
            } label: {
                Label("编辑档案", systemImage: "pencil")
            }
            .buttonStyle(PeaSecondaryButtonStyle())

            if !member.isActive {
                Text("会员已停用，不能开单或充值；启用后恢复。")
                    .font(.system(size: 12))
                    .foregroundStyle(PeaTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func dangerZone(_ member: Member) -> some View {
        VStack(spacing: 10) {
            if member.isActive {
                Button(role: .destructive) {
                    showingDeactivateConfirm = true
                } label: {
                    Text("停用会员")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
                .confirmationDialog(
                    "停用会员「\(member.name)」？",
                    isPresented: $showingDeactivateConfirm,
                    titleVisibility: .visible
                ) {
                    Button("停用", role: .destructive) { setActive(member, false) }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("停用后不能开单或充值，余额、积分和历史流水都保留，可随时启用。")
                }
            } else {
                Button {
                    setActive(member, true)
                } label: {
                    Text("启用会员")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
            }

            // 只有无余额、无积分、无历史流水的误建会员能删，其余只能停用
            if store.ledger.canDeleteMember(id: member.id) {
                Button(role: .destructive) {
                    showingDeleteConfirm = true
                } label: {
                    Text("删除会员")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
                .confirmationDialog(
                    "删除会员「\(member.name)」？",
                    isPresented: $showingDeleteConfirm,
                    titleVisibility: .visible
                ) {
                    Button("删除", role: .destructive) { delete(member) }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("该会员没有任何账务记录，删除后不可恢复。")
                }
            }
        }
    }

    private func setActive(_ member: Member, _ active: Bool) {
        var edited = member
        edited.isActive = active
        let result: Member? = store.mutate { ledger in
            try ledger.updateMember(edited)
        }
        guard result != nil else { return }
        store.show(active ? "会员已启用" : "会员已停用", kind: .success)
    }

    private func delete(_ member: Member) {
        let memberID = member.id
        let result: Bool? = store.mutate { ledger -> Bool in
            try ledger.deleteMember(id: memberID)
            return true
        }
        guard result != nil else { return }
        store.show("会员已删除", kind: .success)
        dismiss()
    }

    // MARK: 消费记录

    private func salesCard(_ member: Member) -> some View {
        let sales = store.ledger.memberSales(for: member.id)
        return VStack(alignment: .leading, spacing: 8) {
            Text("消费记录")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(PeaTheme.ink)
            if sales.isEmpty {
                Text("还没有消费记录，开单时选择该会员即可挂单")
                    .font(.system(size: 12))
                    .foregroundStyle(PeaTheme.muted)
            } else {
                PeaCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(sales.enumerated()), id: \.element.id) { index, sale in
                            if index > 0 { Divider().padding(.leading, 14) }
                            saleRow(sale)
                        }
                    }
                }
            }
        }
    }

    private func saleRow(_ sale: Sale) -> some View {
        let net = store.ledger.netAmount(of: sale)
        let returned = store.ledger.returnedQuantity(saleID: sale.id)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(sale.name) ×\(sale.quantity)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PeaTheme.ink)
                    .lineLimit(1)
                Text(saleDetailText(sale, returned: returned))
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(net.formatted)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(PeaTheme.ink)
                    .monospacedDigit()
                Text(PeaDate.dayTimeLabel(sale.time))
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func saleDetailText(_ sale: Sale, returned: Int) -> String {
        var parts: [String] = []
        if sale.balancePaid > .zero { parts.append("储值 \(sale.balancePaid.formatted)") }
        if sale.pointsRedeemed > 0 { parts.append("抵扣 \(sale.pointsRedeemed) 分") }
        if sale.pointsEarned > 0 { parts.append("得 \(sale.pointsEarned) 分") }
        if returned > 0 { parts.append("已退 \(returned) 件") }
        return parts.isEmpty ? "现金支付" : parts.joined(separator: " · ")
    }

    // MARK: 账务流水

    private func transactionsCard(_ member: Member) -> some View {
        let transactions = store.ledger.memberTransactions(for: member.id)
        return VStack(alignment: .leading, spacing: 8) {
            Text("账务流水")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(PeaTheme.ink)
            if transactions.isEmpty {
                Text("还没有充值或消费流水")
                    .font(.system(size: 12))
                    .foregroundStyle(PeaTheme.muted)
            } else {
                PeaCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(transactions.enumerated()), id: \.element.id) { index, transaction in
                            if index > 0 { Divider().padding(.leading, 14) }
                            transactionRow(transaction)
                        }
                    }
                }
            }
        }
    }

    private func transactionRow(_ transaction: MemberTransaction) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(transaction.type.displayName)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(PeaTheme.ink)
                    Text(PeaDate.dayTimeLabel(transaction.time))
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                }
                if !transaction.note.isEmpty {
                    Text(transaction.note)
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .lineLimit(2)
                }
                Text("余额 \(transaction.balanceAfter.formatted) · \(transaction.pointsAfter) 积分")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if !transaction.balanceDelta.isZero {
                    Text(signedMoney(transaction.balanceDelta))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(transaction.balanceDelta > .zero ? PeaTheme.success : PeaTheme.warning)
                        .monospacedDigit()
                }
                if transaction.pointsDelta != 0 {
                    Text(transaction.pointsDelta > 0
                         ? "+\(transaction.pointsDelta) 分"
                         : "\(transaction.pointsDelta) 分")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(transaction.pointsDelta > 0 ? PeaTheme.success : PeaTheme.warning)
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func signedMoney(_ money: Money) -> String {
        money > .zero ? "+\(money.formatted)" : money.formatted
    }
}
