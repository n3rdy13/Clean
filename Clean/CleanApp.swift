import SwiftUI

@main
struct CleanApp: App {
    @StateObject private var log = AppLog.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(log)
                .onAppear {
                    log.add("App launched, version \(AppInfo.versionString)")
                }
        }
    }
}

enum AppInfo {
    static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
