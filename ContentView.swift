import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: ScheduleStore

    var body: some View {
        ZStack {
            // 隐藏的浏览器内核（1×1 不可见）：教务系统上了瑞数反爬防火墙，
            // 只有它会执行 JS 过挑战。必须挂在视图树里，JS 定时器才稳定运转
            WebSessionView()
                .frame(width: 1, height: 1)
                .opacity(0.001)
                .allowsHitTesting(false)
            switch store.phase {
            case .loading:
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在检查登录状态…")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            case .needsLogin:
                LoginView()
            case .ready:
                mainView
            }
        }
    }

    private var mainView: some View {
        VStack(spacing: 10) {
            topBar
            if let err = store.errorMessage {
                errorBanner(err)
            }
            if store.schedule?.courses.isEmpty ?? true {
                emptyState
            } else {
                ScheduleGridView()
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Picker("学期", selection: $store.selectedSemester) {
                    ForEach(store.semesters) { s in
                        Text(s.label).tag(s.id)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 210, alignment: .leading)
                .onChange(of: store.selectedSemester) { newValue in
                    Task { await store.selectSemester(newValue) }
                }

                Spacer()

                Button {
                    Task { await store.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.accent)
                        .frame(width: 34, height: 34)
                        .background(Theme.accent.opacity(0.12))
                        .clipShape(Circle())
                }
                .accessibilityLabel("刷新课表")
            }
            HStack(spacing: 6) {
                if let w = store.currentWeek {
                    Label("\(todayText()) · 第\(w)周", systemImage: "calendar")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if let sem = store.schedule?.semester, !sem.isEmpty {
                    Text(shortSemester(sem))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    /// 今天（如 "8月29日 周六"）
    private func todayText() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f.string(from: Date())
    }

    /// "2026-2027学年第1学期" -> "2026-2027-1"
    private func shortSemester(_ label: String) -> String {
        label
            .replacingOccurrences(of: "学年", with: "-")
            .replacingOccurrences(of: "第", with: "")
            .replacingOccurrences(of: "学期", with: "")
    }

    private func errorBanner(_ msg: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundColor(.orange)
            Text(msg)
                .font(.footnote)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(10)
        .padding(.horizontal, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text("这个学期还没有课程安排")
                .font(.subheadline)
                .foregroundColor(.secondary)
            Button("刷新试试") {
                Task { await store.refresh() }
            }
            .font(.subheadline)
            .foregroundColor(Theme.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
