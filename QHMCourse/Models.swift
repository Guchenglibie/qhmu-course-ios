import Foundation
import SwiftUI

// MARK: - 服务器课表 JSON

struct KBDoc: Codable {
    let semester: String?
    let week1_monday: String
    let semester_end: String?
    let total_weeks: Int?
    let fetched: String?
    let period_times: [[String]]
    let entries: [KBEntry]
}

struct KBEntry: Codable, Identifiable, Hashable {
    let course: String
    let code: String?
    let teachers: [String]?
    let room: String
    let weekday: Int      // 0=周一 … 6=周日
    let units: [Int]      // 节次，0 起
    let weeks: [Int]      // 教学周

    var id: String { "\(course)|\(weekday)|\(units)|\(room)|\(weeks)" }
    var firstUnit: Int { units.min() ?? 0 }
    var lastUnit: Int { units.max() ?? 0 }
    var campus: String? {
        if room.contains("东序") { return "东序校区" }
        if room.contains("文实") { return "文实校区" }
        return nil
    }
    var roomShort: String {
        room.replacingOccurrences(of: "(东序校区(东))", with: "")
            .replacingOccurrences(of: "(文实校区)", with: "")
    }
    var weeksText: String {
        guard let lo = weeks.min(), let hi = weeks.max() else { return "" }
        if weeks.count == hi - lo + 1 {
            return lo == hi ? "第\(lo)周" : "第\(lo)-\(hi)周"
        }
        return "第" + weeks.map(String.init).joined(separator: "、") + "周"
    }
    var shortName: String {
        switch course {
        case "土壤科学与土地管理": return "土壤学"
        case "毛泽东思想和中国特色社会主义理论体系概论": return "毛概"
        case "职业能力提升规划": return "职业规划"
        default: return course
        }
    }
}

// MARK: - 某天的一节课（算好时间）

struct DayClass: Identifiable {
    let entry: KBEntry
    let startText: String
    let endText: String
    let startMin: Int
    let endMin: Int
    var id: String { entry.id }
}

// MARK: - 日期/周次计算（Asia/Shanghai）

enum Schedule {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        c.firstWeekday = 2
        return c
    }

    static func parseDay(_ s: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = calendar.timeZone
        return f.date(from: s)
    }

    /// 某日期是第几教学周（<1 表示还没开学）
    static func weekNumber(doc: KBDoc, date: Date) -> Int {
        guard let w1 = parseDay(doc.week1_monday) else { return 0 }
        let days = calendar.dateComponents([.day],
                                           from: calendar.startOfDay(for: w1),
                                           to: calendar.startOfDay(for: date)).day ?? -1
        return days >= 0 ? days / 7 + 1 : days / 7
    }

    /// 周一=0 … 周日=6
    static func weekdayIndex(date: Date) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    static func mondayOfWeek(doc: KBDoc, week: Int) -> Date? {
        guard let w1 = parseDay(doc.week1_monday) else { return nil }
        return calendar.date(byAdding: .day, value: (week - 1) * 7, to: w1)
    }

    static func minutes(_ hm: String) -> Int {
        let p = hm.split(separator: ":")
        return (Int(p.first ?? "") ?? 0) * 60 + (Int(p.last ?? "") ?? 0)
    }

    static func classes(doc: KBDoc, weekday: Int, week: Int) -> [DayClass] {
        doc.entries
            .filter { $0.weekday == weekday && $0.weeks.contains(week) }
            .compactMap { e in
                guard doc.period_times.indices.contains(e.firstUnit),
                      doc.period_times.indices.contains(e.lastUnit) else { return nil }
                let s = doc.period_times[e.firstUnit][0]
                let t = doc.period_times[e.lastUnit][1]
                return DayClass(entry: e, startText: s, endText: t,
                                startMin: minutes(s), endMin: minutes(t))
            }
            .sorted { $0.startMin < $1.startMin }
    }

    static func nowMinutes(_ date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

// MARK: - 课程配色（按课程名稳定生成）

func courseColor(_ name: String) -> Color {
    switch name {
    case "土壤科学与土地管理": return Color(red: 0.29, green: 0.87, blue: 0.50)
    case "综合英语3", "英语视听说3": return Color(red: 0.38, green: 0.65, blue: 0.98)
    case "公共政策学": return Color(red: 0.75, green: 0.52, blue: 0.99)
    case "毛泽东思想和中国特色社会主义理论体系概论": return Color(red: 0.98, green: 0.57, blue: 0.24)
    case "职业能力提升规划": return Color(red: 0.18, green: 0.83, blue: 0.75)
    default:
        var hash: UInt64 = 5381
        for b in name.utf8 { hash = hash &* 33 &+ UInt64(b) }
        return Color(hue: Double(hash % 360) / 360.0, saturation: 0.55, brightness: 0.9)
    }
}

let weekdayNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
