import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            GmailHomeView()
                .tabItem { Label("Gmail", systemImage: "envelope") }

            PhotosHomeView()
                .tabItem { Label("Photos", systemImage: "photo.on.rectangle") }

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}

struct PhotosHomeView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Photo tools",
                systemImage: "photo.stack",
                description: Text("Duplicates, video compression, Live Photos and screenshots are coming.")
            )
            .navigationTitle("Photos")
        }
    }
}

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("App") {
                    LabeledContent("Version", value: AppInfo.versionString)
                    BundleIDRow()
                }
                Section("Google") {
                    LabeledContent("Client ID set", value: GoogleConfig.isConfigured ? "Yes" : "No")
                }
                Section("Diagnostics") {
                    NavigationLink("Log") { LogView() }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

struct LogView: View {
    @EnvironmentObject private var log: AppLog

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(Array(log.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Clear", role: .destructive) { log.clear() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: log.fileURL)
            }
        }
    }
}
