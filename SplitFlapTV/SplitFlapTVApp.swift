import SwiftUI

@main
struct SplitFlapTVApp: App {
    private var isBenchmarkMode: Bool {
        CommandLine.arguments.contains("-benchmark")
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if isBenchmarkMode {
                    BenchmarkView()
                } else {
                    ScreensaverView()
                }
            }
            .ignoresSafeArea()
            .persistentSystemOverlays(.hidden)
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
    }
}
