import SwiftUI
import UIKit
import AuthenticationServices
import UniformTypeIdentifiers

/// More → Connections: Strava (and Garmin through Strava), plus Garmin .FIT file import. Port of web /more/connections.
struct MoreConnectionsView: View {
    @State private var status = Resource<MoreIntegrations>("/api/integrations/")
    @State private var garmin = Resource<GarminStatus>("/api/garmin/status")
    @State private var confirmDisconnect = false
    @State private var connecting = false
    @State private var syncRequested = false
    @State private var importing = false
    @State private var pickFit = false
    @Environment(\.webAuthenticationSession) private var webAuth

    private static let strava = Color(red: 0.99, green: 0.30, blue: 0.01)

    var body: some View {
        List {
            Section {
                stravaHeader
                if let s = status.value?.strava {
                    if !s.configured {
                        Text("Strava sync isn't switched on on this server yet.").foregroundStyle(.secondary)
                    } else if s.connected {
                        LabeledContent("Account", value: s.athleteName ?? "Strava")
                        LabeledContent("Last synced", value: s.syncing ? String(localized: "Syncing…") : (s.lastSyncAt.map { $0.formatted(.dateTime.day().month(.abbreviated).hour().minute()) } ?? "–"))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(s.importedCount) activities imported").font(.subheadline).foregroundStyle(.secondary)
                            if let err = s.lastError {
                                Text(Self.errorText(err)).font(.subheadline).foregroundStyle(Theme.urgent)
                            }
                        }
                        Button {
                            sync()
                        } label: {
                            HStack {
                                Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                                Spacer()
                                if s.syncing || syncRequested { ProgressView() }
                            }
                        }
                        .disabled(s.syncing || syncRequested)
                        if s.lastError == "reauthorize" {
                            Button { connect() } label: { Label("Reconnect Strava", systemImage: "arrow.clockwise") }
                                .tint(Self.strava)
                                .disabled(connecting)
                        }
                        Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Self.bullets, id: \.self) { b in
                                Label { Text(b).font(.subheadline) } icon: { Image(systemName: "checkmark").foregroundStyle(Theme.ok) }
                            }
                        }
                        .padding(.vertical, 4)
                        Button { connect() } label: {
                            Group { if connecting { ProgressView().tint(.white) } else { Text("Connect with Strava").font(.headline) } }
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Self.strava)
                        .disabled(connecting)
                        .listRowSeparator(.hidden)
                    }
                } else if let e = status.error {
                    ErrorBanner(text: e)
                } else {
                    ProgressView()
                }
            } footer: {
                HStack(spacing: 3) {
                    Spacer()
                    Text(verbatim: "POWERED BY")
                    Text(verbatim: "STRAVA").foregroundStyle(Self.strava)
                }
                .font(.caption2.weight(.semibold))
            }

            Section {
                HStack(spacing: 12) {
                    Image(systemName: "applewatch")
                        .font(.title3).foregroundStyle(Color(.systemBackground))
                        .frame(width: 44, height: 44)
                        .background(Color.primary, in: .rect(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Garmin").font(.headline)
                        Text("Your watch syncs to FORMA through Strava.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(Self.garminSteps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)").font(.caption.bold())
                            .frame(width: 24, height: 24)
                            .background(Color.secondary.opacity(0.15), in: .circle)
                        Text(step).font(.subheadline)
                    }
                }
                if garmin.value?.available == true {
                    NavigationLink { GarminConnectView() } label: {
                        LabeledContent("Garmin Connect Personal API", value: garmin.value?.state ?? String(localized: "Connect"))
                    }
                    NavigationLink { WatchSettingsView() } label: {
                        Label("Garmin watch app", systemImage: "applewatch.radiowaves.left.and.right")
                    }
                }
            } footer: {
                if garmin.value?.available != true {
                    Text("A direct Garmin connection is on the way once Garmin approves FORMA's developer access.")
                }
            }

            Section {
                Button { pickFit = true } label: {
                    HStack {
                        Label("Choose .fit file", systemImage: "doc.badge.plus")
                        Spacer()
                        if importing { ProgressView() }
                    }
                }
                .disabled(importing)
            } header: {
                Text("Import a Garmin file")
            } footer: {
                Text("In Garmin Connect, open an activity → ⋯ → Export Original, then import the .fit file here. Runs, rides and basketball.")
            }

            Section {
                Label("Apple Health is set up in More → Preferences.", systemImage: "heart.fill")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Connections")
        // Poll quickly while a sync runs so the count and "last synced" update.
        .live(status, every: 30)
        .live(garmin, every: 120)
        .task(id: status.value?.strava.syncing ?? false) {
            guard status.value?.strava.syncing == true else { return }
            while !Task.isCancelled && status.value?.strava.syncing == true {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { break }
                await status.load()
            }
        }
        .onChange(of: status.value?.strava.syncing ?? false) { _, now in if !now { syncRequested = false } }
        .confirmationDialog("Disconnect Strava?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                Task { await Toaster.shared.run("Strava disconnected. Imported activities stay in FORMA.") { try await API.shared.delete("/api/integrations/strava") } }
            }
        } message: {
            Text("Everything already imported stays in FORMA.")
        }
        .fileImporter(isPresented: $pickFit, allowedContentTypes: [UTType(filenameExtension: "fit") ?? .data, .data]) { result in
            if case .success(let url) = result { importFit(url) }
        }
    }

    private var stravaHeader: some View {
        HStack(spacing: 12) {
            Text(verbatim: "S").font(.headline.weight(.black)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Self.strava, in: .rect(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Strava").font(.headline)
                Text("Runs, rides and basketball, synced automatically.").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if status.value?.strava.connected == true { StatusPill(text: String(localized: "Connected"), color: Theme.ok) }
        }
    }

    private static let bullets: [String] = [
        String(localized: "New activities arrive within minutes of finishing."),
        String(localized: "The last 60 days are imported when you connect."),
        String(localized: "Garmin, Apple Watch, Polar, Coros: anything that syncs to Strava."),
    ]

    private static let garminSteps: [String] = [
        String(localized: "Open the Garmin Connect app → More → Settings → Connected Apps."),
        String(localized: "Choose Strava and allow activity sharing."),
        String(localized: "Connect Strava above. New Garmin activities then show up in FORMA automatically."),
    ]

    static func errorText(_ code: String) -> String {
        switch code {
        case "rate_limited": String(localized: "Strava is busy; FORMA will retry shortly.")
        case "reauthorize": String(localized: "Strava access expired. Reconnect to keep syncing.")
        default: String(localized: "Couldn't reach Strava; FORMA will retry.")
        }
    }

    static func resultText(_ code: String) -> String {
        switch code {
        case "connected": String(localized: "Strava connected. Importing your last 60 days…")
        case "denied": String(localized: "Strava wasn't connected.")
        case "expired": String(localized: "That link expired. Try connecting again.")
        case "scope": String(localized: "Allow FORMA to view your activities to sync them.")
        case "in_use": String(localized: "This Strava account is already linked to another FORMA account.")
        case "not_configured": String(localized: "Strava sync isn't switched on on this server yet.")
        default: String(localized: "Couldn't connect to Strava. Try again.")
        }
    }

    private func sync() {
        syncRequested = true
        Task {
            await Toaster.shared.run(String(localized: "Syncing…")) { try await API.shared.post("/api/integrations/strava/sync") }
            await status.load()
            if status.value?.strava.syncing != true { syncRequested = false }
        }
    }

    /// The API answers /strava/connect with a redirect to Strava's consent page. We read that address without following
    /// it, run the consent in ASWebAuthenticationSession, catch Strava's redirect back to FORMA's callback, then replay the
    /// callback with the app's session cookie so FORMA stores the tokens. The callback redirects to the web page with
    /// `?strava=<result>`, which we turn into a toast.
    private func connect() {
        guard !Config.demo, let host = Config.baseURL.host else { return }
        connecting = true
        Task {
            defer { connecting = false }
            do {
                let first = try await MoreRedirectReader.location(of: "/api/integrations/strava/connect")
                guard let authorize = URL(string: first, relativeTo: Config.baseURL)?.absoluteURL else { throw URLError(.badURL) }
                // The server short-circuits when Strava isn't configured: the redirect lands on our own page.
                if authorize.host == host, let r = Self.resultCode(first) {
                    Toaster.shared.show(Self.resultText(r), error: r != "connected")
                    return
                }
                let callback = try await webAuth.authenticate(
                    using: authorize,
                    callback: .https(host: host, path: "/api/integrations/strava/callback"),
                    preferredBrowserSession: .shared,
                    additionalHeaderFields: [:])
                var path = "/api/integrations/strava/callback"
                if let q = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.percentEncodedQuery, !q.isEmpty { path += "?" + q }
                let result = try await MoreRedirectReader.location(of: path)
                let code = Self.resultCode(result) ?? "failed"
                Toaster.shared.show(Self.resultText(code), error: code != "connected")
                if code == "connected" { UINotificationFeedbackGenerator().notificationOccurred(.success) }
                Refresh.shared.bump()
            } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
                // Closed by the user (or finished in the browser): just refresh the status.
                Refresh.shared.bump()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    private static func resultCode(_ location: String) -> String? {
        URLComponents(string: location)?.queryItems?.first { $0.name == "strava" }?.value
    }

    private func importFit(_ url: URL) {
        importing = true
        Task {
            defer { importing = false }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let res = try await API.shared.upload("/api/integrations/fit", fileName: url.lastPathComponent, mimeType: "application/octet-stream", data: data, as: MoreFitResult.self)
                let msg: String
                switch res.kind {
                case "Ride": msg = String(localized: "Ride imported")
                case "Basketball": msg = String(localized: "Basketball session imported")
                default: msg = String(localized: "Run imported")
                }
                Toaster.shared.show(msg)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}

/// GETs an API path with the app's cookies and returns the redirect target instead of following it.
enum MoreRedirectReader {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func location(of path: String) async throws -> String {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = .shared
        config.httpShouldSetCookies = true
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var req = API.shared.request("GET", path)
        req.setValue("text/html", forHTTPHeaderField: "Accept")
        let (data, res) = try await session.data(for: req)
        guard let http = res as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 401 { throw APIError(status: 401, code: "unauthorized", message: String(localized: "Please sign in again.")) }
        guard (300..<400).contains(http.statusCode), let loc = http.value(forHTTPHeaderField: "Location") else {
            throw API.error(status: http.statusCode, data: data)
        }
        return loc
    }
}
