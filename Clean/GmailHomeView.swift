import SwiftUI
import UIKit
import AuthenticationServices

struct GmailHomeView: View {
    @EnvironmentObject private var auth: GoogleAuth
    @EnvironmentObject private var log: AppLog
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    @State private var profile: GmailProfile?
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                if !GoogleConfig.isConfigured {
                    notConfiguredSection
                } else if auth.isSignedIn {
                    signedInSections
                } else {
                    Section {
                        Button {
                            Task { await signIn() }
                        } label: {
                            Label("Sign in with Google", systemImage: "person.crop.circle.badge.plus")
                        }
                    } footer: {
                        Text("Clean asks for full Gmail access so it can trash, archive and delete mail you choose. Nothing changes without your approval.")
                    }
                }

                if let errorText {
                    Section("Error") {
                        Text(errorText)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    }
                }
            }
            .disabled(busy)
            .overlay {
                if busy { ProgressView() }
            }
            .navigationTitle("Gmail")
            .task {
                if auth.isSignedIn && profile == nil {
                    await loadProfile()
                }
            }
        }
    }

    private var notConfiguredSection: some View {
        Section {
            Text("Google sign-in isn't set up in this build yet. Use this bundle ID when you create the iOS sign-in client in Google Cloud.")
            BundleIDRow()
        }
    }

    @ViewBuilder
    private var signedInSections: some View {
        Section("Account") {
            LabeledContent("Email", value: profile?.emailAddress ?? auth.tokens?.email ?? "Loading…")
            if let profile {
                LabeledContent("Messages", value: profile.messagesTotal.formatted())
                LabeledContent("Threads", value: profile.threadsTotal.formatted())
            }
        }
        Section {
            Button("Test Gmail connection") {
                Task { await loadProfile() }
            }
            Button("Sign out", role: .destructive) {
                Task {
                    await auth.signOut()
                    profile = nil
                }
            }
        }
    }

    private func signIn() async {
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            let request = try auth.makeAuthRequest()
            log.add("Google sign-in started (bundle \(Bundle.main.bundleIdentifier ?? "?"))")
            let callbackURL = try await webAuthenticationSession.authenticate(
                using: request.url,
                callbackURLScheme: GoogleConfig.scheme
            )
            try await auth.handleCallback(callbackURL, request: request)
            log.add("Google sign-in succeeded")
            await loadProfile()
        } catch {
            if let sessionError = error as? ASWebAuthenticationSessionError,
               sessionError.code == .canceledLogin {
                log.add("Google sign-in cancelled")
                return
            }
            errorText = error.localizedDescription
            log.add("Google sign-in failed: \(error.localizedDescription)")
        }
    }

    private func loadProfile() async {
        busy = true
        defer { busy = false }
        do {
            let result = try await auth.fetchProfile()
            profile = result
            errorText = nil
            log.add("Gmail profile loaded: \(result.messagesTotal) messages")
        } catch {
            errorText = error.localizedDescription
            log.add("Gmail profile failed: \(error.localizedDescription)")
        }
    }
}

/// Shows the bundle ID this install actually has (ESign may change it), with a copy button.
struct BundleIDRow: View {
    @State private var copied = false

    var body: some View {
        let bundleID = Bundle.main.bundleIdentifier ?? "unknown"
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Bundle ID")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(bundleID)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
            }
            Spacer()
            Button(copied ? "Copied" : "Copy") {
                UIPasteboard.general.string = bundleID
                copied = true
            }
            .buttonStyle(.borderless)
        }
    }
}
