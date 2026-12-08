import Foundation

@MainActor
final class Store: ObservableObject {
    @Published var doc: KBDoc?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var dataURL: String {
        didSet { UserDefaults.standard.set(dataURL, forKey: "dataURL") }
    }

    init() {
        dataURL = UserDefaults.standard.string(forKey: "dataURL") ?? ""
        loadCache()
    }

    private var cacheURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("kb-cache.json")
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL) else { return }
        doc = try? JSONDecoder().decode(KBDoc.self, from: data)
    }

    func refresh() async {
        let trimmed = dataURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            errorMessage = "还没填数据地址，去「设置」里填一下"
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            var req = URLRequest(url: url)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                errorMessage = "服务器返回 \(http.statusCode)，检查数据地址对不对"
                return
            }
            doc = try JSONDecoder().decode(KBDoc.self, from: data)
            try? data.write(to: cacheURL)
            errorMessage = nil
        } catch {
            errorMessage = doc == nil
                ? "课表加载失败：\(error.localizedDescription)"
                : "刷新失败，显示的是上次缓存"
        }
    }
}
