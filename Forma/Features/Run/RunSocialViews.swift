import SwiftUI

/// Kudos and comments on a run (own or a friend's). Friends only see runs shared with them, never Strava copies.
struct RunSocialSection: View {
    let runId: String
    var initial: RunSocial? = nil
    @State private var social: RunSocial?
    @State private var draft = ""
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Kudos & comments")
            Card {
                if let s = social ?? initial {
                    HStack(spacing: 10) {
                        Button { Task { await toggleKudos(s) } } label: {
                            Label("\(s.kudosCount)", systemImage: s.kudoed ? "hands.clap.fill" : "hands.clap")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(s.kudoed ? Color(light: 0xff9f0a, dark: 0xff9f0a) : .primary)
                        }
                        .buttonStyle(.glass)
                        .accessibilityLabel(s.kudoed ? "Remove kudos" : "Give kudos")
                        if !s.kudos.isEmpty {
                            Text(s.kudos.prefix(3).map(\.displayName).joined(separator: ", ") + (s.kudos.count > 3 ? " +\(s.kudos.count - 3)" : ""))
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                    }
                    if !s.comments.isEmpty { Divider() }
                    ForEach(s.comments) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(c.displayName).font(.subheadline.weight(.semibold))
                                Text(c.createdAt.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                if c.canDelete {
                                    Button(role: .destructive) { Task { await deleteComment(c) } } label: { Image(systemName: "trash").font(.caption) }
                                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Delete comment")
                                }
                            }
                            Text(c.body).font(.subheadline)
                        }
                    }
                    Divider()
                    HStack(spacing: 8) {
                        TextField("Add a comment", text: $draft, axis: .vertical).lineLimit(1...4)
                        Button { Task { await send() } } label: {
                            if sending { ProgressView() } else { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        }
                        .disabled(draft.trimmed.isEmpty || sending)
                        .accessibilityLabel("Send comment")
                    }
                    if let error { ErrorBanner(text: error) }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        if let s = try? await API.shared.get("/api/runs/\(runId)/social", as: RunSocial.self) { social = s }
    }

    private func toggleKudos(_ s: RunSocial) async {
        do {
            if s.kudoed { try await API.shared.delete("/api/runs/\(runId)/kudos") } else { try await API.shared.post("/api/runs/\(runId)/kudos") }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            await load()
        } catch { self.error = error.localizedDescription }
    }

    private func send() async {
        let body = String(draft.trimmed.prefix(500))
        guard !body.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            try await API.shared.post("/api/runs/\(runId)/comments", RunCommentPayload(body: body))
            draft = ""
            error = nil
            await load()
        } catch { self.error = error.localizedDescription }
    }

    private func deleteComment(_ c: RunComment) async {
        do {
            try await API.shared.delete("/api/runs/\(runId)/comments/\(c.id)")
            await load()
        } catch { self.error = error.localizedDescription }
    }
}

/// A friend's run (no GPS track is shared), with kudos and comments.
struct RunFriendRunView: View {
    let runId: String
    @State private var run: Resource<RunFriendRun>

    init(runId: String) {
        self.runId = runId
        _run = State(initialValue: Resource<RunFriendRun>("/api/friends/runs/\(runId)"))
    }

    var body: some View {
        ScrollView {
            if let r = run.value {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            StatusPill(text: RunCopy.typeName(r.type), color: RunColors.type(r.type))
                            Text(r.displayName).font(.subheadline.weight(.semibold))
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(RunFmt.dist(r.distanceKm)).font(.system(size: 56, weight: .bold).monospacedDigit())
                            Text(RunFmt.distUnit).font(.title2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Text(r.startedAt.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).hour().minute()))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Card {
                        HStack {
                            RunMetric(label: "Time", value: Durations.clock(r.durationSeconds))
                            RunMetric(label: "Avg pace", value: RunFmt.pace(r.distanceKm > 0 ? r.durationSeconds / r.distanceKm : nil), unit: RunFmt.paceUnit)
                            if let e = r.elevationGainM { RunMetric(label: "Elevation", value: "\(Int(e.rounded()))", unit: "m") }
                        }
                    }
                    if !r.splits.isEmpty { RunSplitsCard(splits: r.splits) }
                    if let n = r.notes, !n.isEmpty { Card { Text(n) } }
                    RunSocialSection(runId: r.id, initial: r.social)
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            } else if let e = run.error {
                ErrorBanner(text: e).padding(16)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 300)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(run.value?.displayName ?? "Run")
        .navigationBarTitleDisplayMode(.inline)
        .live(run, every: 60)
    }
}
