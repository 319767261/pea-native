import SwiftUI
import PeaCore

/// 表单行：左标签右输入，会员几个弹窗共用
private struct MemberFormRow<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .medium))
            Spacer()
            content
        }
    }
}

/// 金额输入（¥ 前缀 + 右对齐数字键盘）
private struct MemberMoneyField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 4) {
            Text("¥").foregroundStyle(PeaTheme.muted)
            TextField("0.00", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 120)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }
}

// MARK: - 新增 / 编辑会员

struct MemberEditSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// nil 表示新增
    var member: Member?
    /// 保存成功后回调（开单快速新建时用它直接选中新会员）
    var onSaved: ((Member) -> Void)?

    @State private var name: String
    @State private var phone: String
    @State private var level: MemberLevel
    @State private var note: String

    init(member: Member?, onSaved: ((Member) -> Void)? = nil) {
        self.member = member
        self.onSaved = onSaved
        _name = State(initialValue: member?.name ?? "")
        _phone = State(initialValue: member?.phone ?? "")
        _level = State(initialValue: member?.level ?? .regular)
        _note = State(initialValue: member?.note ?? "")
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    PeaCard {
                        VStack(spacing: 14) {
                            if let member {
                                MemberFormRow(title: "会员号") {
                                    Text(member.memberNo)
                                        .font(.system(size: 14, weight: .medium, design: .rounded))
                                        .foregroundStyle(PeaTheme.muted)
                                }
                                Divider()
                            }
                            MemberFormRow(title: "姓名") {
                                TextField("必填", text: $name)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 200)
                            }
                            Divider()
                            MemberFormRow(title: "手机号") {
                                TextField("可选，全店唯一", text: $phone)
                                    .keyboardType(.phonePad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 200)
                            }
                            Divider()
                            MemberFormRow(title: "等级") {
                                Picker("等级", selection: $level) {
                                    ForEach(MemberLevel.allCases) { level in
                                        Text("\(level.displayName) \(level.discountText)")
                                            .tag(level)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(PeaTheme.primaryDark)
                            }
                            Divider()
                            MemberFormRow(title: "备注") {
                                TextField("可选", text: $note)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 200)
                            }
                        }
                    }

                    Text("等级折扣：普通会员 9.8 折、银卡 9.5 折、金卡 9 折、钻石 8.5 折，开单选中会员后自动按会员价报价。")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button { save() } label: {
                        Text(member == nil ? "保存会员" : "保存修改")
                    }
                    .buttonStyle(PeaPrimaryButtonStyle())
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.5)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle(member == nil ? "新增会员" : "编辑会员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        let result: Member?
        if var existing = member {
            existing.name = name
            existing.phone = phone
            existing.level = level
            existing.note = note
            result = store.mutate { ledger in
                try ledger.updateMember(existing)
            }
        } else {
            let savedName = name
            let savedPhone = phone
            let savedLevel = level
            let savedNote = note
            result = store.mutate { ledger in
                try ledger.addMember(
                    name: savedName, phone: savedPhone,
                    level: savedLevel, note: savedNote
                )
            }
        }
        guard let saved = result else { return }
        store.show(member == nil ? "会员 \(saved.name)（\(saved.memberNo)）已建档" : "会员档案已保存", kind: .success)
        onSaved?(saved)
        dismiss()
    }
}

// MARK: - 储值充值

struct RechargeSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var member: Member

    @State private var paidText = ""
    @State private var bonusText = ""
    @State private var note = ""

    private var paid: Money { Money(string: paidText) ?? .zero }
    private var bonus: Money { Money(string: bonusText) ?? .zero }
    private var canSave: Bool { paid > .zero && bonus >= .zero }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    PeaCard {
                        VStack(spacing: 14) {
                            MemberFormRow(title: "会员") {
                                HStack(spacing: 6) {
                                    Text(member.name).font(.system(size: 14, weight: .medium))
                                    MemberLevelBadge(level: member.level, isActive: member.isActive)
                                }
                            }
                            Divider()
                            MemberFormRow(title: "当前余额") {
                                Text(member.balance.formatted)
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(PeaTheme.primaryDark)
                                    .monospacedDigit()
                            }
                            Divider()
                            MemberFormRow(title: "充值金额") {
                                MemberMoneyField(text: $paidText)
                            }
                            Divider()
                            MemberFormRow(title: "赠送金额") {
                                MemberMoneyField(text: $bonusText)
                            }
                            Divider()
                            MemberFormRow(title: "备注") {
                                TextField("可选", text: $note)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 200)
                            }
                        }
                    }

                    PeaCard {
                        HStack {
                            Text("到账合计").font(.system(size: 14, weight: .medium))
                            Spacer()
                            AmountText(money: paid + bonus, size: 22, color: PeaTheme.ink)
                        }
                    }

                    Text("充值不计入销售收入，是店铺欠顾客的储值；之后用余额消费时销售才入账。")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button { save() } label: {
                        Text("确认充值")
                    }
                    .buttonStyle(PeaPrimaryButtonStyle())
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.5)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("储值充值")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        let memberID = member.id
        let paidAmount = paid
        let bonusAmount = bonus
        let savedNote = note
        let result: MemberTransaction? = store.mutate { ledger in
            try ledger.rechargeMember(
                id: memberID, paidAmount: paidAmount,
                bonusAmount: bonusAmount, note: savedNote
            )
        }
        guard let transaction = result else { return }
        store.show("充值成功，\(member.name) 余额 \(transaction.balanceAfter.formatted)", kind: .success)
        dismiss()
    }
}

// MARK: - 手动调整

struct AdjustSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var member: Member

    @State private var balanceIncrease = true
    @State private var balanceText = ""
    @State private var pointsIncrease = true
    @State private var pointsText = ""
    @State private var note = ""

    private var balanceAmount: Money { Money(string: balanceText) ?? .zero }
    private var pointsAmount: Int { Int(pointsText) ?? 0 }
    private var balanceDelta: Money { balanceIncrease ? balanceAmount : -balanceAmount }
    private var pointsDelta: Int { pointsIncrease ? pointsAmount : -pointsAmount }
    private var canSave: Bool {
        (!balanceDelta.isZero || pointsDelta != 0)
            && !note.trimmingCharacters(in: .whitespaces).isEmpty
            && member.balance + balanceDelta >= .zero
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    PeaCard {
                        VStack(spacing: 14) {
                            MemberFormRow(title: "会员") {
                                Text("\(member.name) · 余额 \(member.balance.formatted) · \(member.points) 积分")
                                    .font(.system(size: 13, weight: .medium))
                                    .monospacedDigit()
                            }
                            Divider()
                            MemberFormRow(title: "余额调整") {
                                HStack(spacing: 8) {
                                    Picker("方向", selection: $balanceIncrease) {
                                        Text("增加").tag(true)
                                        Text("减少").tag(false)
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 110)
                                    MemberMoneyField(text: $balanceText)
                                }
                            }
                            Divider()
                            MemberFormRow(title: "积分调整") {
                                HStack(spacing: 8) {
                                    Picker("方向", selection: $pointsIncrease) {
                                        Text("增加").tag(true)
                                        Text("减少").tag(false)
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 110)
                                    TextField("0", text: $pointsText)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 80)
                                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                    Text("分").foregroundStyle(PeaTheme.muted)
                                }
                            }
                            Divider()
                            MemberFormRow(title: "备注") {
                                TextField("必填，如：纠错/活动赠分", text: $note)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 220)
                            }
                        }
                    }

                    Text("手动调整会记入会员流水；余额调整后不能为负，积分允许为负。")
                        .font(.system(size: 12))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button { save() } label: {
                        Text("确认调整")
                    }
                    .buttonStyle(PeaPrimaryButtonStyle())
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.5)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("手动调整")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        let memberID = member.id
        let savedBalanceDelta = balanceDelta
        let savedPointsDelta = pointsDelta
        let savedNote = note
        let result: MemberTransaction? = store.mutate { ledger in
            try ledger.adjustMember(
                id: memberID, balanceDelta: savedBalanceDelta,
                pointsDelta: savedPointsDelta, note: savedNote
            )
        }
        guard let transaction = result else { return }
        store.show("调整成功，余额 \(transaction.balanceAfter.formatted)，积分 \(transaction.pointsAfter) 分", kind: .success)
        dismiss()
    }
}
