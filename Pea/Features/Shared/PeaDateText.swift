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
}
