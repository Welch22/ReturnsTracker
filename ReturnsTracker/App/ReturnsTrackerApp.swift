import SwiftData
import SwiftUI

@main
struct ReturnsTrackerApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
        .modelContainer(for: [ReturnItem.self, ReturnEntry.self])
    }
}
