import SwiftUI
import UIKit

/// Friends: people, their activity feed, challenges and shared records. Port of web /friends.
struct MoreFriendsView: View {
    enum Tab: String, CaseIterable, Identifiable { case friends, feed, challenges, records; var id: String { rawValue } }
    @State private var tab = Tab.friends
    // Owned here (not by the tab sections): modifiers on a Section/Group would repeat for every row.
    @State private var requests = Resource<[MoreFriendRequest]>("/api/friends/requests")
    @State private var friends = Resource<[MoreFriend]>("/api/friends/")
    @State private var invites = Resource<[MoreInvite]>("/api/invites/")
    @State private var feed = Resource<[MoreFeedItem]>("/api/friends/feed")
    @State private var prs = Resource<[MoreSharedPr]>("/api/friends/shared-prs")
    @State private var challenges = Resource<[MoreChallenge]>("/api/challenges/")
    @State private var removing: MoreFriend?

    var body: some View {
        List {
            Section {
                Picker("View", selection: $tab) {
                    Text(requests.value?.isEmpty == false ? "Friends (\(requests.value?.count ?? 0))" : "Friends").tag(Tab.friends)
                    Text("Feed").tag(Tab.feed)
                    Text("Challenges").tag(Tab.challenges)
                    Text("Records").tag(Tab.records)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            } footer: {
                Text("Friends only see what you choose to share in Settings → Sharing with friends.")
            }
            switch tab {
            case .friends: MoreFriendsTab(requests: requests, friends: friends, invites: invites, removing: $removing)
            case .feed: MoreFeedTab(feed: feed)
            case .challenges: MoreChallengesTab(challenges: challenges)
            case .records: MoreRecordsTab(prs: prs)
            }
        }
        .navigationTitle("Friends")
        .live(every: 30) {
            await requests.load()
            switch tab {
            case .friends: await friends.load(); await invites.load()
            case .feed: await feed.load()
            case .challenges: await challenges.load()
            case .records: await prs.load()
            }
        }
        .task(id: tab) {
            switch tab {
            case .friends: await friends.load(); await invites.load()
            case .feed: await feed.load()
            case .challenges: await challenges.load()
            case .records: await prs.load()
            }
        }
        .confirmationDialog("Remove this friend?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                guard let f = removing else { return }
                Task { await Toaster.shared.run("Removed") { try await API.shared.delete("/api/friends/\(f.userId)") } }
            }
        }
    }
}

// MARK: - Friends tab

private struct MoreFriendsTab: View {
    let requests: Resource<[MoreFriendRequest]>
    let friends: Resource<[MoreFriend]>
    let invites: Resource<[MoreInvite]>
    @Binding var removing: MoreFriend?
    @State private var email = ""
    @State private var sending = false
    @State private var sendError: String?
    @State private var resetEmail = ""
    @State private var resetCode: MoreResetCode?
    @State private var resetBusy = false

    var body: some View {
        Group {
            if let reqs = requests.value, !reqs.isEmpty {
                Section("Requests") {
                    ForEach(reqs) { r in
                        HStack(spacing: 10) {
                            MoreAvatar(name: r.displayName)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.displayName).font(.body.weight(.medium))
                                if let d = r.requestedAt { Text(d.ago).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Button { respond(r, accept: true) } label: { Label("Accept", systemImage: "checkmark") }
                                .buttonStyle(.glassProminent).controlSize(.small)
                            Button { respond(r, accept: false) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.glass).controlSize(.small)
                                .accessibilityLabel("Decline")
                        }
                    }
                }
            }

            Section("Friends") {
                if let list = friends.value {
                    if list.isEmpty {
                        Text("No friends yet. Add someone by email below.").foregroundStyle(.secondary)
                    }
                    ForEach(list) { f in
                        HStack(spacing: 10) {
                            MoreAvatar(name: f.displayName)
                            Text(f.displayName).font(.body.weight(.medium))
                        }
                        .swipeActions { Button("Remove", role: .destructive) { removing = f } }
                        .contextMenu { Button("Remove friend", systemImage: "person.fill.xmark", role: .destructive) { removing = f } }
                    }
                } else if let e = friends.error {
                    Text(e).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }

            Section {
                TextField("Friend's email", text: $email)
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit(send)
                if let sendError { Text(sendError).font(.footnote).foregroundStyle(Theme.urgent) }
                Button { send() } label: { if sending { ProgressView() } else { Text("Send request") } }
                    .disabled(sending || !email.contains("@"))
            } header: {
                Text("Add a friend")
            }

            Section {
                ForEach(openInvites) { i in
                    HStack {
                        Text(verbatim: i.code).font(.body.monospaced()).tracking(1.5)
                        Spacer()
                        if let e = i.expiresAt { Text("Expires \(e.formatted(.dateTime.day().month(.abbreviated)))").font(.caption).foregroundStyle(.secondary) }
                        Button { copy(i.code) } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless).accessibilityLabel("Copy")
                        ShareLink(item: i.code) { Image(systemName: "square.and.arrow.up") }
                            .buttonStyle(.borderless)
                    }
                }
                Button {
                    Task { await Toaster.shared.run("Invite created") { _ = try await API.shared.post("/api/invites/", EmptyBody(), as: MoreInvite.self) } }
                } label: { Label("Generate invite code", systemImage: "plus") }
            } header: {
                Text("Invite to FORMA")
            } footer: {
                Text("FORMA is invite-only. Share a code so a friend can create an account.")
            }

            Section {
                if let r = resetCode {
                    HStack {
                        Text(verbatim: r.code).font(.body.monospaced()).tracking(1.5)
                        Spacer()
                        if let e = r.expiresAt { Text("Until \(e.clock)").font(.caption).foregroundStyle(.secondary) }
                        Button { copy(r.code) } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless).accessibilityLabel("Copy")
                    }
                }
                TextField("Friend's email", text: $resetEmail)
                    .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button { makeResetCode() } label: { if resetBusy { ProgressView() } else { Text("Create reset code") } }
                    .disabled(resetBusy || !resetEmail.contains("@"))
            } header: {
                Text("Help a friend reset their password")
            } footer: {
                Text("FORMA sends no email. Create a one-time code and give it to your friend directly. They get notified in the app.")
            }
        }
    }

    private var openInvites: [MoreInvite] {
        (invites.value ?? []).filter { !$0.used && ($0.expiresAt ?? .distantFuture) > Date() }
    }

    private func copy(_ s: String) {
        UIPasteboard.general.string = s
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Toaster.shared.show("Copied")
    }

    private func respond(_ r: MoreFriendRequest, accept: Bool) {
        Task { await Toaster.shared.run(accept ? "Friend added" : nil) { try await API.shared.post("/api/friends/requests/\(r.friendshipId)/\(accept ? "accept" : "decline")") } }
    }

    private func send() {
        let e = email.trimmed
        guard e.contains("@"), !sending else { return }
        sending = true
        sendError = nil
        Task {
            do {
                try await API.shared.post("/api/friends/requests", ["email": e])
                email = ""
                Toaster.shared.show("Request sent")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
            } catch let err as APIError {
                sendError = err.fields.values.first?.first ?? err.message
            } catch {
                sendError = error.localizedDescription
            }
            sending = false
        }
    }

    private func makeResetCode() {
        let e = resetEmail.trimmed
        resetBusy = true
        Task {
            do {
                resetCode = try await API.shared.post("/api/auth/reset-codes", ["email": e], as: MoreResetCode.self)
                resetEmail = ""
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            resetBusy = false
        }
    }
}

// MARK: - Feed

private struct MoreFeedTab: View {
    let feed: Resource<[MoreFeedItem]>

    var body: some View {
        Section {
            if let items = feed.value {
                if items.isEmpty {
                    EmptyState(symbol: "figure.walk", title: "Nothing yet", detail: "When friends train and share it, it shows up here.")
                }
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    if item.type == "run", let runId = item.itemId {
                        NavigationLink { RunFriendRunView(runId: runId) } label: { row(item) }
                    } else {
                        row(item)
                    }
                }
            } else if let e = feed.error {
                ErrorBanner(text: e)
            } else {
                ProgressView()
            }
        }
    }

    private func row(_ item: MoreFeedItem) -> some View {
                    HStack(spacing: 12) {
                        Image(systemName: item.type == "workout" ? "dumbbell.fill" : item.type == "run" ? "figure.run" : "trophy.fill")
                            .foregroundStyle(tint(item.type))
                            .frame(width: 36, height: 36)
                            .background(tint(item.type).opacity(0.15), in: .rect(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            (Text(item.displayName).bold() + Text(" · \(item.title)").foregroundColor(.secondary))
                                .font(.subheadline).lineLimit(1)
                            Text(item.detail + (item.at.map { " · \($0.formatted(.dateTime.day().month(.abbreviated)))" } ?? ""))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                            if item.type == "run", item.itemId != nil {
                                HStack(spacing: 10) {
                                    Label("\(item.kudos ?? 0)", systemImage: item.kudoed == true ? "hands.clap.fill" : "hands.clap")
                                    Label("\(item.comments ?? 0)", systemImage: "bubble.left")
                                }
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
    }

    private func tint(_ type: String) -> Color { type == "workout" ? Theme.strength : type == "run" ? Theme.run : Theme.waiting }
}

// MARK: - Records

private struct MoreRecordsTab: View {
    let prs: Resource<[MoreSharedPr]>

    var body: some View {
        Section {
            if let list = prs.value {
                if list.isEmpty {
                    EmptyState(symbol: "trophy", title: "No shared records", detail: "Records your friends share appear here.")
                }
                ForEach(Array(list.enumerated()), id: \.offset) { _, pr in
                    HStack(spacing: 12) {
                        Image(systemName: "trophy.fill").foregroundStyle(Theme.waiting)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(pr.displayName).font(.body.weight(.medium))
                            Text("\(pr.exerciseName) · \(MoreFriendsFormat.prKind(pr.kind))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(pr.kind == "MaxReps" ? MoreText.number(pr.value) : Units.weight(pr.value))
                            .font(.body.weight(.semibold).monospacedDigit())
                    }
                }
            } else if let e = prs.error {
                ErrorBanner(text: e)
            } else {
                ProgressView()
            }
        }
    }
}

enum MoreFriendsFormat {
    static func prKind(_ k: String) -> String {
        switch k {
        case "OneRepMaxEstimate": String(localized: "Est. 1RM")
        case "MaxWeight": String(localized: "Heaviest set")
        case "MaxReps": String(localized: "Most reps")
        case "MaxSessionVolume": String(localized: "Session volume")
        case "MaxDuration": String(localized: "Longest hold")
        default: k
        }
    }

    static func metric(_ m: String) -> String {
        switch m {
        case "RunDistanceKm": String(localized: "Running distance")
        case "WorkoutCount": String(localized: "Workouts")
        case "TrainingMinutes": String(localized: "Training minutes")
        default: m
        }
    }

    static func metricSymbol(_ m: String) -> String {
        m == "RunDistanceKm" ? "figure.run" : m == "WorkoutCount" ? "dumbbell.fill" : "timer"
    }

    static func metricTint(_ m: String) -> Color {
        m == "RunDistanceKm" ? Theme.run : m == "WorkoutCount" ? Theme.strength : Theme.accent
    }

    @MainActor static func value(_ v: Double, metric: String) -> String {
        switch metric {
        case "RunDistanceKm": Units.distance(v * 1000, decimals: 1)
        case "TrainingMinutes": "\(Units.trim(v, 1)) min"
        default: Units.trim(v, 1)
        }
    }

    static func status(_ s: String) -> String {
        switch s {
        case "Upcoming": String(localized: "Upcoming")
        case "Active": String(localized: "Active")
        case "Finished": String(localized: "Finished")
        default: s
        }
    }
}

// MARK: - Challenges list

private struct MoreChallengesTab: View {
    let challenges: Resource<[MoreChallenge]>

    var body: some View {
        Group {
            Section {
                NavigationLink { MoreNewChallengeView() } label: { Label("New challenge", systemImage: "plus.circle.fill").font(.body.weight(.semibold)) }
            }
            if let list = challenges.value {
                let invited = list.filter { $0.myStatus == "Invited" }
                if !invited.isEmpty {
                    Section("Invitations") {
                        ForEach(invited) { c in
                            VStack(alignment: .leading, spacing: 8) {
                                MoreChallengeRow(challenge: c)
                                HStack {
                                    Button("Join") { respond(c, accept: true) }.buttonStyle(.glassProminent)
                                    Button("Decline") { respond(c, accept: false) }.buttonStyle(.glass)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
                Section("Challenges") {
                    let mine = list.filter { $0.myStatus != "Invited" }
                    if mine.isEmpty && invited.isEmpty {
                        EmptyState(symbol: "flag.2.crossed", title: "No challenges yet", detail: "Start one and invite friends to race on distance, workouts or minutes.")
                    }
                    ForEach(mine) { c in
                        NavigationLink { MoreChallengeDetailView(id: c.id) } label: { MoreChallengeRow(challenge: c) }
                    }
                }
            } else if let e = challenges.error {
                Section { ErrorBanner(text: e) }
            } else {
                Section { ProgressView() }
            }
        }
    }

    private func respond(_ c: MoreChallenge, accept: Bool) {
        Task { await Toaster.shared.run(accept ? "You're in" : nil) { try await API.shared.post("/api/challenges/\(c.id)/\(accept ? "accept" : "decline")") } }
    }
}

private struct MoreChallengeRow: View {
    let challenge: MoreChallenge

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(challenge.name).font(.body.weight(.semibold)).lineLimit(1)
                Spacer()
                StatusPill(text: MoreFriendsFormat.status(challenge.status), color: challenge.status == "Active" ? Theme.accent : .secondary)
            }
            Text("\(MoreFriendsFormat.metric(challenge.metric)) · \(MoreText.shortDate(challenge.startDate)) – \(MoreText.shortDate(challenge.endDate))")
                .font(.subheadline).foregroundStyle(.secondary)
            if challenge.myStatus == "Accepted", let leader = challenge.leaderboard.first {
                Label("\(leader.displayName) · \(MoreFriendsFormat.value(leader.value, metric: challenge.metric))", systemImage: "medal.fill")
                    .font(.subheadline)
                    .labelStyle(MoreTintedIconLabel(tint: Theme.waiting))
            }
        }
    }
}

struct MoreTintedIconLabel: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.icon.foregroundStyle(tint); configuration.title }
    }
}

// MARK: - Challenge detail

struct MoreChallengeDetailView: View {
    let id: String
    @State private var challenge: Resource<MoreChallenge>

    init(id: String) {
        self.id = id
        _challenge = State(initialValue: Resource<MoreChallenge>("/api/challenges/\(id)"))
    }

    private static let medal: [Color] = [Color(red: 0.96, green: 0.71, blue: 0), Color(red: 0.63, green: 0.63, blue: 0.67), Color(red: 0.75, green: 0.48, blue: 0.23)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let c = challenge.value {
                    content(c)
                } else if let e = challenge.error {
                    ErrorBanner(text: e)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(challenge.value?.name ?? "Challenge")
        .live(challenge, every: 60)
    }

    @ViewBuilder
    private func content(_ c: MoreChallenge) -> some View {
        HStack {
            Text("\(MoreFriendsFormat.metric(c.metric)) · \(MoreText.shortDate(c.startDate)) – \(MoreText.shortDate(c.endDate))")
                .font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            StatusPill(text: MoreFriendsFormat.status(c.status), color: c.status == "Active" ? Theme.accent : .secondary)
        }

        if c.myStatus == "Invited" {
            Card {
                Text("You're invited").font(.headline)
                Text("Join to appear on the leaderboard. Your totals for this challenge are shown to everyone in it.").font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button { respond(c, accept: true) } label: { Text("Join").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent)
                    Button { respond(c, accept: false) } label: { Text("Decline").frame(maxWidth: .infinity) }.buttonStyle(.glass)
                }
            }
        }

        let me = c.leaderboard.first { $0.isMe }
        let t = timeline(c)
        let tint = MoreFriendsFormat.metricTint(c.metric)
        Card {
            HStack(spacing: 14) {
                Image(systemName: MoreFriendsFormat.metricSymbol(c.metric))
                    .font(.title2).foregroundStyle(tint)
                    .frame(width: 52, height: 52)
                    .background(tint.opacity(0.15), in: .rect(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your rank").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(me.map { "#\($0.rank)" } ?? "–").font(.title.bold().monospacedDigit())
                        if me != nil { Text("of \(c.leaderboard.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your total").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Text(me.map { MoreFriendsFormat.value($0.value, metric: c.metric) } ?? "–").font(.title2.bold().monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text(t.label).font(.footnote.weight(.semibold))
                Spacer()
                Text("\(t.elapsed)/\(t.total)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressBar(value: Double(t.elapsed), total: Double(t.total), tint: tint)
        }

        SectionHeader(title: String(localized: "Leaderboard"), count: c.leaderboard.count)
        if c.leaderboard.isEmpty {
            EmptyState(symbol: "trophy", title: "No one has joined yet", detail: "Invited friends appear once they accept.")
        } else {
            let maxV = max(1, c.leaderboard.map(\.value).max() ?? 1)
            VStack(spacing: 0) {
                ForEach(c.leaderboard) { row in
                    HStack(spacing: 12) {
                        Group {
                            if row.rank <= 3 {
                                Image(systemName: "medal.fill").foregroundStyle(Self.medal[row.rank - 1])
                            } else {
                                Text("\(row.rank)").font(.subheadline.bold().monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 24)
                        .accessibilityLabel("Rank \(row.rank)")
                        MoreAvatar(name: row.displayName, highlight: row.isMe)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(row.isMe ? "\(row.displayName) (you)" : row.displayName).font(.body.weight(.medium)).lineLimit(1)
                                Spacer()
                                Text(MoreFriendsFormat.value(row.value, metric: c.metric)).font(.body.bold().monospacedDigit())
                            }
                            ProgressBar(value: row.value, total: maxV, tint: row.isMe ? tint : .secondary)
                                .frame(height: 6)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(row.isMe ? Theme.accent.opacity(0.06) : .clear)
                    if row.id != c.leaderboard.last?.id { Divider().padding(.leading, 16) }
                }
            }
            .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
        }
        Text("Challenge totals are visible to everyone in the challenge, whatever your sharing settings.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func timeline(_ c: MoreChallenge) -> (label: String, elapsed: Int, total: Int) {
        let cal = Calendar.current
        let today = DateOnly.parse(DateOnly.today) ?? Date()
        guard let start = DateOnly.parse(c.startDate), let end = DateOnly.parse(c.endDate) else { return ("", 0, 1) }
        let days = { (a: Date, b: Date) -> Int in cal.dateComponents([.day], from: a, to: b).day ?? 0 }
        let total = max(1, days(start, end) + 1)
        let elapsed = min(total, max(0, days(start, today) + 1))
        let left = days(today, end)
        let label: String
        switch c.status {
        case "Upcoming": label = String(localized: "Starts in \(max(1, days(today, start))) days")
        case "Finished": label = String(localized: "Ended \(MoreText.shortDate(c.endDate))")
        default: label = left <= 0 ? String(localized: "Last day") : String(localized: "\(left) days left")
        }
        return (label, elapsed, total)
    }

    private func respond(_ c: MoreChallenge, accept: Bool) {
        Task { await Toaster.shared.run(accept ? "You're in" : nil) { try await API.shared.post("/api/challenges/\(c.id)/\(accept ? "accept" : "decline")") } }
    }
}

// MARK: - New challenge

struct MoreNewChallengeView: View {
    @State private var friends = Resource<[MoreFriend]>("/api/friends/")
    @State private var name = ""
    @State private var metric = "RunDistanceKm"
    @State private var start = Date()
    @State private var end = Calendar.current.date(byAdding: .day, value: 27, to: Date()) ?? Date()
    @State private var invited: Set<String> = []
    @State private var busy = false
    @State private var error: String?
    @State private var createdId: String?

    private let metrics = ["RunDistanceKm", "WorkoutCount", "TrainingMinutes"]

    var body: some View {
        Form {
            if let list = friends.value, list.isEmpty {
                ContentUnavailableView {
                    Label("No friends yet", systemImage: "person.2")
                } description: {
                    Text("Challenges are with friends. Add a friend first.")
                }
            } else {
                Section {
                    TextField("Challenge name", text: $name).font(.title3.weight(.semibold))
                } footer: {
                    Text("Pick a goal, a period and who to race.")
                }
                Section("Metric") {
                    ForEach(metrics, id: \.self) { m in
                        Button { metric = m } label: {
                            HStack {
                                MoreIconRowPlain(title: MoreFriendsFormat.metric(m), symbol: MoreFriendsFormat.metricSymbol(m), tint: MoreFriendsFormat.metricTint(m))
                                Spacer()
                                if metric == m { Image(systemName: "checkmark").foregroundStyle(Theme.accent).fontWeight(.bold) }
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(metric == m ? .isSelected : [])
                    }
                }
                Section {
                    DatePicker("Starts", selection: $start, displayedComponents: .date)
                    DatePicker("Ends", selection: $end, in: start..., displayedComponents: .date)
                } header: {
                    Text("Details")
                } footer: {
                    Text("\(dayCount) days · up to 3 months")
                }
                Section {
                    if let list = friends.value {
                        ForEach(list) { f in
                            Button {
                                if invited.contains(f.userId) { invited.remove(f.userId) } else { invited.insert(f.userId) }
                                UISelectionFeedbackGenerator().selectionChanged()
                            } label: {
                                HStack(spacing: 10) {
                                    MoreAvatar(name: f.displayName)
                                    Text(f.displayName)
                                    Spacer()
                                    Image(systemName: invited.contains(f.userId) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(invited.contains(f.userId) ? Theme.accent : .secondary)
                                        .font(.title3)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    } else {
                        ProgressView()
                    }
                } header: {
                    Text(invited.isEmpty ? "Invite friends" : "Invite friends · \(invited.count) invited")
                } footer: {
                    Text("Challenge totals are visible to everyone in the challenge, whatever your sharing settings.")
                }
                if let error { Section { Text(error).foregroundStyle(Theme.urgent).font(.footnote) } }
            }
        }
        .navigationTitle("New challenge")
        .navigationBarTitleDisplayMode(.inline)
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) {
            if friends.value?.isEmpty == false {
                Button { create() } label: {
                    Group { if busy { ProgressView() } else { Text(invited.isEmpty ? "Pick friends to invite" : "Create challenge").font(.headline) } }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent).controlSize(.large)
                .disabled(busy || invited.isEmpty || name.trimmed.isEmpty || dayCount > 93)
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .live(friends, every: 120)
        .navigationDestination(item: $createdId) { id in MoreChallengeDetailView(id: id) }
    }

    private var dayCount: Int {
        let cal = Calendar.current
        let d = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: end)).day ?? 0
        return max(1, d + 1)
    }

    private struct Create: Encodable { let name: String; let metric: String; let startDate: String; let endDate: String; let invitedUserIds: [String] }

    private func create() {
        busy = true
        error = nil
        let body = Create(name: name.trimmed, metric: metric, startDate: DateOnly.string(start), endDate: DateOnly.string(max(start, end)), invitedUserIds: Array(invited))
        Task {
            do {
                let c = try await API.shared.post("/api/challenges/", body, as: MoreChallenge.self)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
                createdId = c.id
            } catch let e as APIError {
                error = e.fields.values.first?.first ?? e.message
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

/// Same look as `MoreIconRow` but with a plain (non-localized) title.
struct MoreIconRowPlain: View {
    let title: String
    let symbol: String
    let tint: Color

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(tint.gradient, in: .rect(cornerRadius: 7, style: .continuous))
        }
    }
}
