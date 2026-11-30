import SwiftUI
import UIKit
import AVKit
import UniformTypeIdentifiers

/// Demonstration media for the movement library (admins only): coverage, the review queue, and adding, replacing,
/// verifying, rejecting or removing media. Only verified media reaches athletes. Port of web /more/media.
struct MoreMediaView: View {
    enum Tab: String, CaseIterable { case coverage, queue }
    enum Filter: String, CaseIterable { case missing, guides, all }

    @State private var access = Resource<MoreMediaAccess>("/api/admin/movements/access")
    @State private var coverage = Resource<[MoreCoverageRow]>("/api/admin/movements/coverage")
    @State private var queue = Resource<[MoreAdminMedia]>("/api/admin/movements/media?status=Unverified")
    @State private var tab = Tab.coverage
    @State private var filter = Filter.missing
    @State private var query = ""
    @State private var target: MoreCoverageRow?

    var body: some View {
        Group {
            if access.value?.isAdmin == true {
                List {
                    Section {
                        Picker("View", selection: $tab) {
                            Text("Coverage").tag(Tab.coverage)
                            Text(queue.value?.isEmpty == false ? "To review (\(queue.value?.count ?? 0))" : "To review").tag(Tab.queue)
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                    if tab == .coverage { coverageSection } else { queueSection }
                }
                .searchable(text: $query, prompt: "Search movements")
            } else if access.value != nil {
                ContentUnavailableView("Admins only", systemImage: "lock", description: Text("Demonstration media is managed by FORMA admins."))
            } else if let e = access.error {
                ErrorBanner(text: e).padding()
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Demonstration media")
        .live(every: 60) {
            await access.load()
            if access.value?.isAdmin == true {
                await coverage.load()
                await queue.load()
            }
        }
        .sheet(item: $target) { t in
            NavigationStack { MoreTargetMediaView(target: t) }
                .presentationDetents([.large])
        }
    }

    private var rows: [MoreCoverageRow] {
        (coverage.value ?? []).filter { r in
            let f: Bool
            switch filter {
            case .all: f = true
            case .missing: f = r.verified == 0
            case .guides: f = r.guide
            }
            return f && (query.isEmpty || r.name.localizedCaseInsensitiveContains(query))
        }
    }

    private static func subtitle(_ r: MoreCoverageRow) -> String {
        let kind = r.kind == "drill" ? String(localized: "Drill") : String(localized: "Exercise")
        let guide = r.guide ? (r.hebrewGuide ? String(localized: "Guide EN/HE") : String(localized: "Guide EN")) : String(localized: "No guide")
        return kind + " · " + guide
    }

    @ViewBuilder private var coverageSection: some View {
        Section {
            Picker("Show", selection: $filter) {
                Text("Missing").tag(Filter.missing)
                Text("With guide").tag(Filter.guides)
                Text("All").tag(Filter.all)
            }
            .pickerStyle(.segmented)
            ForEach(rows, id: \.rowId) { r in
                Button { target = r } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                            Text(Self.subtitle(r))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text("\(r.verified) verified · \(r.unverified) to review · \(r.rejected) rejected")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Circle().fill(r.verified > 0 ? Theme.accent : r.unverified > 0 ? Theme.waiting : Color.secondary.opacity(0.3))
                            .frame(width: 10, height: 10)
                    }
                }
            }
        } header: {
            if let all = coverage.value {
                Text("\(all.filter { $0.verified == 0 }.count) of \(all.count) movements have no verified demonstration")
            }
        }
    }

    @ViewBuilder private var queueSection: some View {
        if let list = queue.value {
            if list.isEmpty {
                Section { EmptyState(symbol: "checkmark.seal", title: "Nothing to review", detail: "New uploads waiting for a check appear here.") }
            }
            ForEach(list) { item in
                Section(item.targetName) { MoreMediaCard(item: item) }
            }
        } else if let e = queue.error {
            Section { ErrorBanner(text: e) }
        } else {
            Section { ProgressView() }
        }
    }
}

/// All media for one exercise or drill, plus the add form.
private struct MoreTargetMediaView: View {
    let target: MoreCoverageRow
    @State private var media: Resource<[MoreAdminMedia]>
    @State private var adding = false
    @Environment(\.dismiss) private var dismiss

    init(target: MoreCoverageRow) {
        self.target = target
        let key = target.kind == "exercise" ? "exerciseId" : "drillId"
        _media = State(initialValue: Resource<[MoreAdminMedia]>("/api/admin/movements/media?\(key)=\(target.id)"))
    }

    var body: some View {
        List {
            if let list = media.value {
                if list.isEmpty { Section { Text("No media yet.").foregroundStyle(.secondary) } }
                ForEach(list) { item in Section { MoreMediaCard(item: item) } }
            } else if let e = media.error {
                Section { ErrorBanner(text: e) }
            } else {
                Section { ProgressView() }
            }
            Section {
                if adding {
                    MoreAddMediaForm(kind: target.kind, targetId: target.id) { adding = false }
                } else {
                    Button { adding = true } label: { Label("Add media", systemImage: "photo.badge.plus") }
                }
            }
        }
        .navigationTitle(target.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .live(media, every: 60)
    }
}

/// One demonstration: status, preview, credit and the review actions.
private struct MoreMediaCard: View {
    let item: MoreAdminMedia
    @State private var note = ""
    @State private var busy = false
    @State private var pickReplacement = false
    @State private var confirmRemove = false

    private var m: MoreMedia { item.media }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Self.typeName(m.mediaType)).font(.headline)
                Spacer()
                StatusPill(text: Self.statusName(m.verificationStatus),
                           color: m.verificationStatus == "Verified" ? Theme.accent : m.verificationStatus == "Rejected" ? Theme.urgent : Theme.waiting)
            }
            preview
            Text("\(m.attribution) · \(m.license)").font(.caption).foregroundStyle(.secondary)
            if let s = m.source, !s.isEmpty { Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if let d = m.lastVerifiedAt {
                Text("Checked \(d.formatted(date: .abbreviated, time: .omitted))\(m.reviewNote.map { " · \($0)" } ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Verify only when the demonstration is correct, clearly licensed and credited.").font(.caption2).foregroundStyle(.secondary)
            TextField("Review note (optional)", text: $note)
                .textFieldStyle(.roundedBorder)
                .onChange(of: note) { _, v in if v.count > 500 { note = String(v.prefix(500)) } }
            HStack {
                if m.verificationStatus != "Verified" {
                    Button { review("verify") } label: { Label("Verify", systemImage: "checkmark") }.buttonStyle(.glassProminent)
                }
                if m.verificationStatus != "Rejected" {
                    Button { review("reject") } label: { Label("Reject", systemImage: "xmark") }.buttonStyle(.glass).tint(Theme.urgent)
                }
                Spacer()
                Menu {
                    if m.mediaType != "ExternalLink" {
                        Button("Replace file", systemImage: "arrow.up.doc") { pickReplacement = true }
                    }
                    Button("Remove", systemImage: "trash", role: .destructive) { confirmRemove = true }
                } label: { Image(systemName: "ellipsis.circle").font(.title3) }
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(busy)
        }
        .padding(.vertical, 4)
        .fileImporter(isPresented: $pickReplacement, allowedContentTypes: Self.types(m.mediaType)) { result in
            if case .success(let url) = result { replace(url) }
        }
        .confirmationDialog("Remove this media?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                let id = m.id
                Task { await Toaster.shared.run("Removed") { try await API.shared.delete("/api/admin/movements/media/\(id)") } }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        let url = API.shared.url(m.url)
        switch m.mediaType {
        case "Video":
            MoreVideoPreview(url: url)
                .frame(height: 220)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
        case "Image", "Animation":
            AsyncImage(url: url) { img in img.resizable().scaledToFit() } placeholder: { Color.secondary.opacity(0.1) }
                .frame(maxHeight: 260)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
        case "ExternalLink":
            Link(destination: url) { Label(url.host ?? m.url, systemImage: "safari") }
        default:
            if let p = m.posterUrl ?? m.thumbnailUrl {
                AsyncImage(url: API.shared.url(p)) { img in img.resizable().scaledToFit() } placeholder: { Color.secondary.opacity(0.1) }
                    .frame(maxHeight: 220)
            } else {
                Link(destination: url) { Label("Open file", systemImage: "doc") }
            }
        }
    }

    static func typeName(_ t: String) -> String {
        switch t {
        case "Video": String(localized: "Video")
        case "Animation": String(localized: "Animation")
        case "Lottie": String(localized: "Lottie animation")
        case "Image": String(localized: "Image")
        case "ExternalLink": String(localized: "External link")
        default: t
        }
    }

    static func statusName(_ s: String) -> String {
        switch s {
        case "Verified": String(localized: "Verified")
        case "Rejected": String(localized: "Rejected")
        default: String(localized: "To review")
        }
    }

    static func types(_ mediaType: String) -> [UTType] {
        switch mediaType {
        case "Video": [.mpeg4Movie, UTType(filenameExtension: "webm") ?? .movie]
        case "Animation": [.gif, .webP]
        case "Lottie": [.json]
        default: [.jpeg, .png, .webP]
        }
    }

    private struct Review: Encodable {
        let note: String?
        func encode(to encoder: Encoder) throws { var c = encoder.container(keyedBy: CodingKeys.self); try c.encode(note, forKey: .note) }
        enum CodingKeys: String, CodingKey { case note }
    }

    private func review(_ verdict: String) {
        busy = true
        let body = Review(note: note.trimmed.isEmpty ? nil : note.trimmed)
        let id = m.id
        Task {
            await Toaster.shared.run(verdict == "verify" ? "Verified" : "Rejected") {
                _ = try await API.shared.post("/api/admin/movements/media/\(id)/\(verdict)", body, as: MoreAdminMedia.self)
            }
            busy = false
        }
    }

    private func replace(_ url: URL) {
        busy = true
        let id = m.id
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            await Toaster.shared.run("File replaced") {
                let data = try Data(contentsOf: url)
                try await MoreMultipart.post("/api/admin/movements/media/\(id)/file", fields: [:],
                                             files: [.init(field: "file", name: url.lastPathComponent, mime: MoreMime.of(url), data: data)])
            }
            busy = false
        }
    }
}

/// Keeps one player per preview (not one per re-render).
private struct MoreVideoPreview: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            Color.black
            if let player { VideoPlayer(player: player) }
        }
        .onAppear { if player == nil { player = AVPlayer(url: url) } }
        .onDisappear { player?.pause() }
    }
}

enum MoreMime {
    static func of(_ url: URL) -> String {
        UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }
}

/// Add a demonstration (file upload or https address) with its licence and credit.
private struct MoreAddMediaForm: View {
    let kind: String
    let targetId: String
    let onDone: () -> Void

    @State private var type = "Video"
    @State private var file: URL?
    @State private var poster: URL?
    @State private var url = ""
    @State private var attribution = ""
    @State private var license = ""
    @State private var source = ""
    @State private var language = ""
    @State private var side = ""
    @State private var busy = false
    @State private var picking: Pick?

    enum Pick: Identifiable { case file, poster; var id: Int { self == .file ? 0 : 1 } }

    private var external: Bool { type == "ExternalLink" }
    private var ready: Bool {
        !attribution.trimmed.isEmpty && !license.trimmed.isEmpty && (url.hasPrefix("https://") || (!external && file != nil))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Only add media you're allowed to use: your own, openly licensed, or with permission. Credit the creator.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Type", selection: $type) {
                ForEach(["Video", "Animation", "Lottie", "Image", "ExternalLink"], id: \.self) { t in Text(MoreMediaCardNames.typeName(t)).tag(t) }
            }
            .onChange(of: type) { _, _ in file = nil }
            if !external {
                Button { picking = .file } label: { Label(file?.lastPathComponent ?? String(localized: "Choose file"), systemImage: "doc.badge.plus") }
            }
            TextField("https:// address (optional with a file)", text: $url)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            if type == "Video" || type == "Animation" {
                Button { picking = .poster } label: { Label(poster?.lastPathComponent ?? String(localized: "Poster image (optional)"), systemImage: "photo") }
            }
            TextField("Credit (creator)", text: $attribution)
            TextField("Licence", text: $license)
            TextField("Source (optional)", text: $source, axis: .vertical)
            Picker("Language", selection: $language) {
                Text("None").tag("")
                Text("English").tag("en")
                Text(verbatim: "עברית").tag("he")
            }
            Picker("Side", selection: $side) {
                Text("Any").tag("")
                Text("Left").tag("left")
                Text("Right").tag("right")
            }
            HStack {
                Button { save() } label: { if busy { ProgressView() } else { Text("Save") } }
                    .buttonStyle(.glassProminent).disabled(!ready || busy)
                Button("Cancel", action: onDone).buttonStyle(.glass)
            }
        }
        .textFieldStyle(.roundedBorder)
        .buttonStyle(.borderless)
        .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
                      allowedContentTypes: picking == .poster ? [.jpeg, .png, .webP] : MoreMediaCardNames.types(type)) { result in
            if case .success(let u) = result {
                if picking == .poster { poster = u } else { file = u }
            }
            picking = nil
        }
    }

    private func read(_ u: URL) throws -> Data {
        let scoped = u.startAccessingSecurityScopedResource()
        defer { if scoped { u.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: u)
    }

    private func save() {
        var fields: [String: String] = [
            "kind": kind, "targetId": targetId, "mediaType": type,
            "attribution": String(attribution.trimmed.prefix(300)), "license": String(license.trimmed.prefix(200)),
        ]
        if !source.trimmed.isEmpty { fields["source"] = String(source.trimmed.prefix(1000)) }
        if !language.isEmpty { fields["language"] = language }
        if !side.isEmpty { fields["side"] = side }
        if !url.trimmed.isEmpty { fields["mediaUrl"] = url.trimmed }
        busy = true
        Task {
            do {
                var files: [MoreMultipart.File] = []
                if !external, let f = file { files.append(.init(field: "file", name: f.lastPathComponent, mime: MoreMime.of(f), data: try read(f))) }
                if !external, let p = poster { files.append(.init(field: "poster", name: p.lastPathComponent, mime: MoreMime.of(p), data: try read(p))) }
                try await MoreMultipart.post("/api/admin/movements/media", fields: fields, files: files)
                Toaster.shared.show("Media added")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
                onDone()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            busy = false
        }
    }
}

/// Names shared by the card and the form (the card type is private to this file).
private enum MoreMediaCardNames {
    static func typeName(_ t: String) -> String { MoreMediaCard.typeName(t) }
    static func types(_ t: String) -> [UTType] { MoreMediaCard.types(t) }
}
