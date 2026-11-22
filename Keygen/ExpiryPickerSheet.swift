import SwiftUI
import PeaCore

/// 选到期日：年 / 月 / 日三个滚轮。
///
/// 不用系统 `DatePicker` 的两个原因：
/// 1. 这个 App 没有本地化资源，系统日期控件会按开发语言渲染成英文；
/// 2. 系统日历是「按月翻页」的，要选两年后的日期得点十几次，
///    滚轮直接滚到目标年份，且能精确到某一天。
struct ExpiryPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var expiry: Date
    /// 最早可选：今天
    let floor: Date
    /// 最晚可选：2099-12-31
    let ceiling: Date

    @State private var year: Int
    @State private var month: Int
    @State private var day: Int

    private let calendar = Calendar.current

    init(expiry: Binding<Date>, floor: Date, ceiling: Date) {
        _expiry = expiry
        self.floor = floor
        self.ceiling = ceiling
        let c = Calendar.current.dateComponents([.year, .month, .day], from: expiry.wrappedValue)
        _year = State(initialValue: c.year ?? 2099)
        _month = State(initialValue: c.month ?? 12)
        _day = State(initialValue: c.day ?? 31)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            wheels
            summary
            quickRow
            Spacer(minLength: 0)
            confirmButton
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
        .background(PeaTheme.background)
    }

    // MARK: 顶部

    private var header: some View {
        HStack {
            Text("选择到期日")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PeaTheme.ink)
            Spacer()
            Button("取消") { dismiss() }
                .font(.system(size: 14))
                .foregroundStyle(PeaTheme.muted)
        }
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    // MARK: 滚轮

    private var wheels: some View {
        HStack(spacing: 0) {
            Picker("年", selection: $year) {
                ForEach(years, id: \.self) { value in
                    Text("\(value) 年").tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(width: 112)
            .clipped()

            Picker("月", selection: $month) {
                ForEach(1...12, id: \.self) { value in
                    Text("\(value) 月").tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(width: 76)
            .clipped()

            Picker("日", selection: $day) {
                ForEach(1...dayCount, id: \.self) { value in
                    Text("\(value) 日").tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(width: 76)
            .clipped()
        }
        .frame(height: 168)
        .onChange(of: year) { _, _ in clampDay() }
        .onChange(of: month) { _, _ in clampDay() }
    }

    // MARK: 预览

    private var summary: some View {
        HStack(spacing: 8) {
            Text(previewText)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isValid ? PeaTheme.ink : PeaTheme.danger)
            Spacer()
            Text(remainText)
                .font(.system(size: 12))
                .foregroundStyle(isValid ? PeaTheme.muted : PeaTheme.danger)
        }
        .padding(.top, 2)
        .padding(.bottom, 14)
    }

    private var quickRow: some View {
        HStack(spacing: 8) {
            chip("今天") { setToday() }
            chip("+1 年") { shiftYear(1) }
            chip("+2 年") { shiftYear(2) }
            chip("永久") { setCeiling() }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 16)
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PeaTheme.primaryDark)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(PeaTheme.primarySoft, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var confirmButton: some View {
        Button {
            if let date = draftDate { expiry = date }
            dismiss()
        } label: {
            Label("确定", systemImage: "checkmark")
        }
        .buttonStyle(PeaPrimaryButtonStyle())
        .disabled(!isValid)
        .opacity(isValid ? 1 : 0.5)
    }

    // MARK: 计算

    private var years: [Int] {
        let low = calendar.component(.year, from: floor)
        let high = calendar.component(.year, from: ceiling)
        return Array(low...max(low, high))
    }

    /// 当前年月的天数，闰年二月会自动是 29
    private var dayCount: Int {
        var c = DateComponents()
        c.year = year
        c.month = month
        c.day = 1
        guard let date = calendar.date(from: c),
              let range = calendar.range(of: .day, in: .month, for: date) else { return 31 }
        return range.count
    }

    private var draftDate: Date? {
        var c = DateComponents()
        c.year = year
        c.month = month
        c.day = min(day, dayCount)
        c.hour = 12
        return calendar.date(from: c)
    }

    private var isValid: Bool {
        guard let date = draftDate else { return false }
        return date >= calendar.startOfDay(for: floor)
    }

    private var previewText: String {
        "\(year) 年 \(month) 月 \(min(day, dayCount)) 日"
    }

    private var remainText: String {
        guard isValid, let date = draftDate else { return "早于今天" }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: floor),
            to: date
        ).day ?? 0
        return days == 0 ? "今天到期" : "还有 \(days) 天"
    }

    // MARK: 操作

    private func clampDay() {
        if day > dayCount { day = dayCount }
    }

    private func setToday() {
        let c = calendar.dateComponents([.year, .month, .day], from: floor)
        year = c.year ?? year
        month = c.month ?? month
        day = c.day ?? day
    }

    private func setCeiling() {
        let c = calendar.dateComponents([.year, .month, .day], from: ceiling)
        year = c.year ?? year
        month = c.month ?? month
        day = c.day ?? day
    }

    private func shiftYear(_ count: Int) {
        guard let base = draftDate,
              let shifted = calendar.date(byAdding: .year, value: count, to: base) else { return }
        let target = min(shifted, ceiling)
        let c = calendar.dateComponents([.year, .month, .day], from: target)
        year = c.year ?? year
        month = c.month ?? month
        day = c.day ?? day
    }
}
