import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 配置（添加小组件时填课表数据地址）

struct CourseWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "今日课程"
    static var description = IntentDescription("显示今天的课程和下一节课")

    @Parameter(title: "课表数据地址")
    var dataURL: String?
}

// MARK: - 数据模型（与服务器托管的课表 JSON 对应）

struct KBDoc: Decodable {
    let week1_monday: String
    let period_times: [[String]]
    let entries: [KBEntry]
}

struct KBEntry: Decodable {
    let course: String
    let room: String
    let weekday: Int      // 0=周一 … 6=周日
    let units: [Int]      // 节次，0 起
    let weeks: [Int]      // 教学周
}

struct TodayClass: Identifiable {
    let id = UUID()
    let course: String
    let room: String
    let startText: String
    let endText: String
    let startMin: Int
    let endMin: Int
}

enum LoadState {
    case unconfigured
    case failed(String)
    case loaded(week: Int, classes: [TodayClass])
}

struct CourseEntry: TimelineEntry {
    let date: Date
    let state: LoadState
}

// MARK: - 数据获取与计算

enum CourseData {
    static func fetch(urlString: String?) async -> LoadState {
        guard let urlString, !urlString.isEmpty,
              let url = URL(string: urlString) else {
            return .unconfigured
        }
        do {
            var req = URLRequest(url: url)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 15
            let (data, _) = try await URLSession.shared.data(for: req)
            let doc = try JSONDecoder().decode(KBDoc.self, from: data)
            return todayState(doc: doc, now: Date())
        } catch {
            return .failed("课表加载失败")
        }
    }

    static func todayState(doc: KBDoc, now: Date) -> LoadState {
        let cal = Calendar(identifier: .gregorian)
        var tzCal = cal
        tzCal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.timeZone = tzCal.timeZone
        guard let week1 = fmt.date(from: doc.week1_monday) else {
            return .failed("数据格式不对")
        }
        let days = tzCal.dateComponents([.day],
                                        from: tzCal.startOfDay(for: week1),
                                        to: tzCal.startOfDay(for: now)).day ?? -1
        guard days >= 0 else { return .loaded(week: 0, classes: []) }
        let week = days / 7 + 1
        // Calendar weekday: 1=周日 … 7=周六 -> 转成周一=0
        let weekday = (tzCal.component(.weekday, from: now) + 5) % 7

        let classes: [TodayClass] = doc.entries
            .filter { $0.weekday == weekday && $0.weeks.contains(week) }
            .compactMap { e in
                guard let first = e.units.min(), let last = e.units.max(),
                      doc.period_times.indices.contains(first),
                      doc.period_times.indices.contains(last) else { return nil }
                let start = doc.period_times[first][0]
                let end = doc.period_times[last][1]
                return TodayClass(course: e.course, room: e.room,
                                  startText: start, endText: end,
                                  startMin: minutes(start), endMin: minutes(end))
            }
            .sorted { $0.startMin < $1.startMin }
        return .loaded(week: week, classes: classes)
    }

    static func minutes(_ hm: String) -> Int {
        let p = hm.split(separator: ":")
        return (Int(p.first ?? "") ?? 0) * 60 + (Int(p.last ?? "") ?? 0)
    }

    static var sample: LoadState {
        .loaded(week: 15, classes: [
            TodayClass(course: "土壤科学与土地管理", room: "鸿文J7M(东序校区(东))",
                       startText: "08:30", endText: "10:10", startMin: 510, endMin: 610),
            TodayClass(course: "综合英语3", room: "致用B206(文实校区)",
                       startText: "10:30", endText: "12:10", startMin: 630, endMin: 730),
        ])
    }
}

// MARK: - Timeline

struct CourseProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CourseEntry {
        CourseEntry(date: Date(), state: CourseData.sample)
    }

    func snapshot(for configuration: CourseWidgetIntent, in context: Context) async -> CourseEntry {
        if context.isPreview {
            return CourseEntry(date: Date(), state: CourseData.sample)
        }
        return CourseEntry(date: Date(), state: await CourseData.fetch(urlString: configuration.dataURL))
    }

    func timeline(for configuration: CourseWidgetIntent, in context: Context) async -> Timeline<CourseEntry> {
        let now = Date()
        let state = await CourseData.fetch(urlString: configuration.dataURL)
        var entries = [CourseEntry(date: now, state: state)]

        // 在每节课的开始/结束时刻各放一个刷新点，高亮状态跟得上
        if case .loaded(_, let classes) = state {
            let cal = Calendar.current
            let startOfDay = cal.startOfDay(for: now)
            var boundaries = Set<Date>()
            for c in classes {
                for m in [c.startMin, c.endMin] {
                    if let d = cal.date(byAdding: .minute, value: m, to: startOfDay), d > now {
                        boundaries.insert(d)
                    }
                }
            }
            entries += boundaries.sorted().map { CourseEntry(date: $0, state: state) }
        }

        let tomorrow = Calendar.current.date(byAdding: .day, value: 1,
                                             to: Calendar.current.startOfDay(for: now))!
        let reload = Calendar.current.date(byAdding: .minute, value: 5, to: tomorrow)!
        return Timeline(entries: entries, policy: .after(reload))
    }
}

// MARK: - 视图

struct CourseWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: CourseEntry

    private var nowMin: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: entry.date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var body: some View {
        Group {
            switch entry.state {
            case .unconfigured:
                messageView("长按小组件 → 编辑小组件，填课表数据地址")
            case .failed(let msg):
                messageView(msg)
            case .loaded(let week, let classes):
                loadedView(week: week, classes: classes)
            }
        }
        .containerBackground(.background, for: .widget)
    }

    @ViewBuilder
    private func messageView(_ text: String) -> some View {
        if family == .accessoryInline {
            Text("民大课表未配置")
        } else {
            VStack(spacing: 6) {
                Image(systemName: "graduationcap.fill").foregroundColor(.blue)
                Text(text)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
            }
            .padding(8)
        }
    }

    @ViewBuilder
    private func loadedView(week: Int, classes: [TodayClass]) -> some View {
        let current = classes.first { $0.startMin <= nowMin && nowMin < $0.endMin }
        let next = classes.first { $0.startMin > nowMin }
        let focus = current ?? next

        switch family {
        case .accessoryInline:
            if let f = focus {
                Text("\(current != nil ? "正在上" : "下一节") \(f.course) \(f.startText)")
            } else {
                Text(classes.isEmpty ? "今日无课" : "今日课程已结束")
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("第\(week)周 · 今日\(classes.count)节").font(.caption2)
                if let f = focus {
                    Text(f.course).font(.headline).lineLimit(1)
                    Text("\(f.startText)-\(f.endText) · \(f.room)")
                        .font(.caption).lineLimit(1)
                } else {
                    Text(classes.isEmpty ? "今日无课" : "今日课程已结束").font(.headline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 4) {
                Text("第\(week)周 · 今日\(classes.count)节")
                    .font(.caption2).foregroundColor(.secondary)
                if let f = focus {
                    Text(current != nil ? "正在上课" : "下一节")
                        .font(.caption).foregroundColor(.blue)
                    Text(f.course).font(.headline).lineLimit(2)
                    Text("\(f.startText)-\(f.endText)").font(.subheadline)
                    Text(f.room).font(.caption).foregroundColor(.secondary).lineLimit(2)
                } else {
                    Text(classes.isEmpty ? "今日无课" : "今日课程已结束")
                        .font(.headline)
                    Spacer()
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(4)
        default: // systemMedium / systemLarge
            VStack(alignment: .leading, spacing: 6) {
                Text("第\(week)周 · 今日课程")
                    .font(.caption).foregroundColor(.secondary)
                if classes.isEmpty {
                    Text("今日无课").font(.headline)
                    Spacer()
                } else {
                    ForEach(Array(classes.prefix(family == .systemLarge ? 8 : 4))) { c in
                        HStack(spacing: 8) {
                            Text("\(c.startText)-\(c.endText)")
                                .font(.caption.monospacedDigit())
                                .frame(width: 86, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.course).font(.subheadline).lineLimit(1)
                                Text(c.room).font(.caption2)
                                    .foregroundColor(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .opacity(c.endMin <= nowMin ? 0.4 : 1)
                        .fontWeight(focus?.id == c.id ? .semibold : .regular)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(4)
        }
    }
}

// MARK: - Widget 定义

struct CourseWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "QHMCourseWidget",
                               intent: CourseWidgetIntent.self,
                               provider: CourseProvider()) { entry in
            CourseWidgetView(entry: entry)
        }
        .configurationDisplayName("今日课程")
        .description("显示今天的课程和下一节课")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryRectangular, .accessoryInline])
    }
}

@main
struct QHMCourseWidgetBundle: WidgetBundle {
    var body: some Widget {
        CourseWidget()
    }
}
