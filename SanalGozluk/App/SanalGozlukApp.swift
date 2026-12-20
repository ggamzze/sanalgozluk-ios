import SwiftUI

@main
struct SanalGozlukApp: App {
    @StateObject private var trackingEngine = CameraAndTrackingEngine()
    @StateObject private var dataStore = DataStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(trackingEngine)
                .environmentObject(dataStore)
                .tint(Color("AccentColor", bundle: nil))
        }
    }
}

struct MainTabView: View {
    @State private var selectedTab: Int = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            TryOnView()
                .tabItem {
                    Label("Sanal Deneme", systemImage: "eyeglasses")
                }
                .tag(0)

            BenchmarkView()
                .tabItem {
                    Label("Kıyaslama", systemImage: "chart.bar.xaxis")
                }
                .tag(1)

            UsabilityTestView()
                .tabItem {
                    Label("SUS Testi", systemImage: "checklist")
                }
                .tag(2)

            AboutView()
                .tabItem {
                    Label("Hakkında", systemImage: "info.circle")
                }
                .tag(3)
        }
    }
}
