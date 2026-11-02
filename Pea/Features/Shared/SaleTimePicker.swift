import SwiftUI

/// 改成交时间的弹窗。
///
/// 主要场景是「昨天卖掉了但忘记开单」：默认就是此刻，点一下「昨天」或直接在日历上
/// 选哪一天，确认后这条流水就记到那一天。也支持改具体几点几分——有人是晚上一起补单，
/// 想把时间填成白天实际卖出的时刻。
struct SaleTimePicker: View {
    @Binding var time: Date

    @Environment(\.dismiss) private var dismiss
    @State private var draft: Date

    init(time: Binding<Date>) {
        _time = time
        _draft = State(initialValue: time.wrappedValue)
    }

    /// 最多往回补三年，再早就不合常理了，也免得日历翻不到头
    private var lowerBound: Date {
        Calendar.current.date(byAdding: .year, value: -3, to: .now) ?? .distantPast
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    quickRow
                    calendarCard
                    Text("补记只影响这一单记在哪天，库存是现在就扣的。")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("成交时间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("确定") {
                        time = draft
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .tint(PeaTheme.primaryDark)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: 快捷日期

    private var quickRow: some View {
        HStack(spacing: 8) {
            quickChip("今天", daysAgo: 0)
            quickChip("昨天", daysAgo: 1)
            quickChip("前天", daysAgo: 2)
            Spacer(minLength: 0)
            Button {
                draft = (lowerBound...Date.now).clamp(Date.now)
            } label: {
                Text("此刻")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PeaTheme.muted)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(PeaTheme.line.opacity(0.5), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func quickChip(_ title: String, daysAgo: Int) -> some View {
        let target = day(daysAgo)
        let selected = Calendar.current.isDate(draft, inSameDayAs: target)
        return Button {
            // 保留当前钟点，只挪日期：晚上 8 点补昨天的单，多半就是昨晚 8 点卖的
            draft = (lowerBound...Date.now).clamp(target)
        } label: {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? .white : PeaTheme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(selected ? PeaTheme.primaryDark : Color(.secondarySystemGroupedBackground), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(selected ? .clear : PeaTheme.line, lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
    }

    /// 同一天的同一个钟点
    private func day(_ daysAgo: Int) -> Date {
        let calendar = Calendar.current
        let base = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
        let parts = calendar.dateComponents([.hour, .minute], from: draft)
        var target = calendar.dateComponents([.year, .month, .day], from: base)
        target.hour = parts.hour
        target.minute = parts.minute
        return calendar.date(from: target) ?? base
    }

    private var calendarCard: some View {
        PeaCard(padding: 10) {
            DatePicker(
                "",
                selection: $draft,
                in: lowerBound...Date.now,
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}

private extension ClosedRange where Bound == Date {
    /// 把候选值夹回合法区间，避免选到未来或太早
    func clamp(_ value: Date) -> Date {
        min(max(value, lowerBound), upperBound)
    }
}
