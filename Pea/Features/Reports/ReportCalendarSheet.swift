import SwiftUI
import PeaCore

/// 自绘日历：先点开始、再点结束；只点一天就是看当天。
/// 与网页版同一套交互，不调用系统日期选择器。
struct ReportCalendarSheet: View {
    @Environment(\.dismiss) private var dismiss

    var initialFrom: Date
    var initialTo: Date
    var onApply: (Date, Date) -> Void

    @State private var from: Date?
    @State private var to: Date?
    @State private var month: Date = .now

    private let calendar = Calendar.current
    private let weekNames = ["日", "一", "二", "三", "四", "五", "六"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    monthHeader
                    weekdayHeader
                    grid
                    quickActions
                    selectionSummary

                    HStack(spacing: 10) {
                        Button("取消") { dismiss() }
                            .buttonStyle(PeaSecondaryButtonStyle())
                        Button("查看") {
                            guard let start = from else { return }
                            onApply(start, to ?? start)
                            dismiss()
                        }
                        .buttonStyle(PeaPrimaryButtonStyle())
                        .disabled(from == nil)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("选择日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            from = calendar.startOfDay(for: initialFrom)
            to = calendar.startOfDay(for: initialTo)
            month = calendar.startOfDay(for: initialTo)
        }
    }

    private var monthHeader: some View {
        HStack {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 36, height: 36)
                    .background(PeaTheme.primarySoft, in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(PeaTheme.primaryDark)

            Spacer()
            Text(month.formatted(.dateTime.year().month()))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PeaTheme.ink)
            Spacer()

            Button { shift(1) } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 36, height: 36)
                    .background(PeaTheme.primarySoft, in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(PeaTheme.primaryDark)
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(weekNames, id: \.self) { name in
                Text(name)
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, value in
                if let day = value {
                    dayCell(day)
                } else {
                    Color.clear.frame(height: 38)
                }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let isStart = from.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        let isEnd = to.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        let inRange = isInRange(day)
        let isToday = calendar.isDateInToday(day)

        return Button {
            pick(day)
        } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.system(size: 14, weight: isStart || isEnd ? .semibold : .regular))
                .foregroundStyle(isStart || isEnd ? .white : PeaTheme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background {
                    if isStart || isEnd {
                        Circle().fill(PeaTheme.primaryGradient)
                    } else if inRange {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(PeaTheme.primarySoft)
                    } else {
                        Color.clear
                    }
                }
                .overlay(alignment: .bottom) {
                    if isToday && !(isStart || isEnd) {
                        Circle().fill(PeaTheme.primaryDark).frame(width: 4, height: 4).offset(y: -4)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private var quickActions: some View {
        HStack(spacing: 8) {
            quick("今天") { applyPreset(.today) }
            quick("近 7 天") { setRange(daysBack: 6) }
            quick("近 30 天") { setRange(daysBack: 29) }
            quick("本月") { applyPreset(.thisMonth) }
        }
    }

    private func quick(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PeaTheme.primaryDark)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(PeaTheme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var selectionSummary: some View {
        HStack {
            Image(systemName: "calendar")
                .foregroundStyle(PeaTheme.primaryDark)
            Text(summaryText)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PeaTheme.ink)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(PeaTheme.line, lineWidth: 0.8)
        )
    }

    private var summaryText: String {
        guard let start = from else { return "点一天开始" }
        let end = to ?? start
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M 月 d 日"
        if calendar.isDate(start, inSameDayAs: end) {
            return formatter.string(from: start)
        }
        return "\(formatter.string(from: start)) ~ \(formatter.string(from: end))"
    }

    // MARK: 计算

    private var days: [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month),
              let first = calendar.date(from: calendar.dateComponents([.year, .month], from: month))
        else { return [] }

        let firstWeekday = calendar.component(.weekday, from: first) - 1  // 周日 = 0
        var cells: [Date?] = Array(repeating: nil, count: firstWeekday)
        for offset in 0..<range.count {
            cells.append(calendar.date(byAdding: .day, value: offset, to: first))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    private func isInRange(_ day: Date) -> Bool {
        guard let start = from, let end = to, start < end else { return false }
        return day > start && day < end
    }

    private func pick(_ day: Date) {
        let value = calendar.startOfDay(for: day)
        if from == nil || (from != nil && to != nil) {
            from = value
            to = nil
        } else if let start = from {
            if value < start {
                from = value
                to = start
            } else {
                to = value
            }
        }
    }

    private func shift(_ months: Int) {
        if let next = calendar.date(byAdding: .month, value: months, to: month) {
            month = next
        }
    }

    private func applyPreset(_ preset: DateRangePreset) {
        let interval = DayMath.interval(for: preset)
        from = calendar.startOfDay(for: interval.start)
        to = calendar.date(byAdding: .day, value: -1, to: interval.endExclusive)
        month = from ?? .now
    }

    private func setRange(daysBack: Int) {
        let today = calendar.startOfDay(for: .now)
        from = calendar.date(byAdding: .day, value: -daysBack, to: today)
        to = today
        month = today
    }
}
