import SwiftData
import SwiftUI

struct RootTabView: View {
    private enum AppTab: Hashable {
        case log
        case history
        case insights
    }

    @State private var selectedTab: AppTab = .log

    var body: some View {
        TabView(selection: $selectedTab) {
            LogReturnView()
                .tabItem {
                    Label("Log", systemImage: "plus.circle.fill")
                }
                .tag(AppTab.log)

            HistoryView()
                .tabItem {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }
                .tag(AppTab.history)

            InsightsView()
                .tabItem {
                    Label("Insights", systemImage: "chart.bar.xaxis")
                }
                .tag(AppTab.insights)
        }
    }
}

#if DEBUG
#Preview("Root Tabs") {
    RootTabView()
        .modelContainer(PreviewSampleData.makePreviewContainer())
}
#endif
