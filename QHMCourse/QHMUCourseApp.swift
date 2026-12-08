import SwiftUI

@main
struct QHMUCourseApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .task { await store.refresh() }
        }
    }
}
