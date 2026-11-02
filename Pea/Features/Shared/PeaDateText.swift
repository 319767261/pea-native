import Foundation

/// 全站统一的日期文案。
///
/// 之前直接用 `.formatted(.dateTime...)`，它会跟随手机的系统语言：
/// 系统是英文（或区域设为美国）时首页就会冒出「Tue, Nov 3」「2:30 PM」，
/// 和整屏中文格格不入。这里固定按中文、24 小时制输出，不受系统语言影响。
enum PeaDate {

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = format
        return f
    }

    /// 11月3日 周二
    static func dayLabel(_ date: Date) -> String {
        formatter("M月d日 EEE").string(from: date)
    }

    /// 14:30
    static func timeLabel(_ date: Date) -> String {
        formatter("HH:mm").string(from: date)
    }

    /// 11月3日 14:30
    static func dayTimeLabel(_ date: Date) -> String {
        formatter("M月d日 HH:mm").string(from: date)
    }

    /// 11.3 14:30 —— 列表行里省宽度用
    static func compactDayTimeLabel(_ date: Date) -> String {
        formatter("M.d HH:mm").string(from: date)
    }

    /// 2026年11月
    static func yearMonthLabel(_ date: Date) -> String {
        formatter("yyyy年M月").string(from: date)
    }

    /// 今天 14:30 / 昨天 14:30 / 11月1日 14:30 / 2025年11月1日 14:30
    /// 补记的流水要一眼看出记到哪天了，所以近期用「今天 / 昨天」，再往前写具体日期。
    static func friendlyDayTimeLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = timeLabel(date)
        if calendar.isDateInToday(date) { return "今天 \(time)" }
        if calendar.isDateInYesterday(date) { return "昨天 \(time)" }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return "\(formatter("M月d日").string(from: date)) \(time)"
        }
        return "\(formatter("yyyy年M月d日").string(from: date)) \(time)"
    }

    /// 相对今天的说法：今天 / 昨天 / 前天 / 11月1日，只有日期没有时刻
    static func friendlyDayLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "今天" }
        if calendar.isDateInYesterday(date) { return "昨天" }
        if let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: .now),
           calendar.isDate(date, inSameDayAs: twoDaysAgo) {
            return "前天"
        }
        return formatter("M月d日").string(from: date)
    }
}
