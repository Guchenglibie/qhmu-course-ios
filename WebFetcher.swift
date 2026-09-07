import Foundation
import SwiftUI
import WebKit

/// 用真实浏览器内核（WKWebView）加载教务页面。
/// 开学后学校给 jwxt.qhmu.edu.cn 上了瑞数(RiverSecurity)反爬防火墙：
/// 普通网络请求一律 412 + JS 挑战页，只有会执行 JS 的浏览器内核能通过挑战。
/// CAS 登录服务器不受影响，仍可用 URLSession。
/// 类本身不做全局 @MainActor（UIViewRepresentable 需要从非隔离上下文拿 webView），
/// WebView 操作全部发生在主线程，所以操作方法逐个标 @MainActor
final class WebFetcher: NSObject, WKNavigationDelegate {
    static let shared = WebFetcher()

    let webView: WKWebView
    private var finishWaiters: [CheckedContinuation<Void, Never>] = []

    private override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()   // 会话持久化：登录态跨启动保留
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844),
                            configuration: config)
        super.init()
        webView.navigationDelegate = self
        // 伪装成普通 Safari：用设备真实 UA（系统版本与真实环境一致，防火墙查不出破绽），
        // 只在末尾补上 Safari 标记（WKWebView 默认 UA 不带，而 iPhone Safari 一定带）
        let raw = webView.value(forKey: "userAgent") as? String ?? ""
        webView.customUserAgent = raw.contains("Safari/") ? raw : raw + " Safari/604.1"
    }

    // MARK: - 导航回调（每次加载完成唤醒所有等待者）

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in self.signalFinish() }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.signalFinish() }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.signalFinish() }
    }

    @MainActor private func signalFinish() {
        let waiters = finishWaiters
        finishWaiters.removeAll()
        for w in waiters { w.resume() }
    }

    @MainActor private func waitForFinish() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            finishWaiters.append(c)
        }
    }

    // MARK: - 页面加载

    /// 加载页面并返回完整 HTML。
    /// 瑞数挑战页（特征是 "$_ts"）会在内核解出 Cookie 后自动刷新，
    /// 这里轮询等待真实页面出现；一直卡住就手动刷新；超时抛错。
    @MainActor func loadHTML(_ url: URL, timeout: TimeInterval = 30) async throws -> String {
        webView.stopLoading()
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        let start = Date()
        var reloads = 0
        webView.load(request)
        while true {
            await waitForFinish()
            try await Task.sleep(nanoseconds: 1_200_000_000)   // 给 JS 解题时间
            let html = (try? await webView.evaluateJavaScript("document.documentElement.outerHTML")) as? String ?? ""
            let challenge = html.contains("$_ts")
            if !html.isEmpty && !challenge { return html }
            // 挑战页解完通常自动跳转；一直没动静就手动刷新（Cookie 已种下，刷新即过）
            if challenge && reloads < 2 && Date().timeIntervalSince(start) > 3 {
                reloads += 1
                webView.reload()
            }
            if Date().timeIntervalSince(start) > timeout {
                throw EduAPIError.server("学校防火墙验证超时，请重试")
            }
        }
    }

    /// 在当前页面里发起同源 POST（如 dataQuery.action），返回响应文本
    @MainActor func postForm(url: URL, form: [(String, String)]) async throws -> String {
        func enc(_ s: String) -> String {
            s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s
        }
        let body = form.map { enc($0.0) + "=" + enc($0.1) }.joined(separator: "&")
        let js = """
        const r = await fetch('\(url.absoluteString)', {
            method: 'POST',
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: '\(body)',
        });
        return await r.text();
        """
        guard let result = try? await webView.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page),
              let text = result as? String else {
            throw EduAPIError.server("请求教务数据失败，请重试")
        }
        return text
    }
}

/// 把 WebFetcher 的 WebView 挂进视图树（JS 定时器需要视图在层级里才稳定运转）
struct WebSessionView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let v = WebFetcher.shared.webView
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
