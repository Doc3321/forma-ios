import Charts
import SwiftUI

/// Colours and copy shared by the personal coach screens.
enum CoachStyle {
    static let accent = Color(light: 0x5e5ce6, dark: 0x7d7aff)
    static let hrv = Color(light: 0x32ade6, dark: 0x64d2ff)
    static let rhr = Color(light: 0xff2d55, dark: 0xff375f)
    static let sleep = Color(light: 0xaf52de, dark: 0xbf5af2)
    static let load = Color(light: 0xff9500, dark: 0xff9f0a)

    static func band(_ band: String) -> Color {
        switch band {
        case "ready": return Color(light: 0x34c759, dark: 0x30d158)
        case "good": return Color(light: 0x32ade6, dark: 0x64d2ff)
        case "moderate": return Color(light: 0xffcc00, dark: 0xffd60a)
        case "low": return Color(light: 0xff9500, dark: 0xff9f0a)
        case "very_low": return Color(light: 0xff3b30, dark: 0xff453a)
        default: return .secondary
        }
    }

    static func band(score: Int?) -> String {
        guard let s = score else { return "unknown" }
        return s >= 80 ? "ready" : s >= 65 ? "good" : s >= 50 ? "moderate" : s >= 35 ? "low" : "very_low"
    }

    static func bandName(_ band: String) -> String {
        switch band {
        case "ready": return String(localized: "Ready")
        case "good": return String(localized: "Good")
        case "moderate": return String(localized: "Moderate")
        case "low": return String(localized: "Low")
        case "very_low": return String(localized: "Very low")
        default: return String(localized: "No score")
        }
    }

    static func factorName(_ code: String) -> String {
        switch code {
        case "hrv": return "HRV"
        case "sleep": return String(localized: "Sleep")
        case "rhr": return String(localized: "Resting HR")
        case "body_battery": return "Body Battery"
        case "load": return String(localized: "Training load")
        case "intensity": return String(localized: "Recent intensity")
        default: return code
        }
    }

    static func flagName(_ code: String) -> String {
        switch code {
        case "illness_risk": return String(localized: "Possible illness or overreaching")
        case "overreaching": return String(localized: "Overreaching")
        case "load_spike": return String(localized: "Load spike")
        case "detraining": return String(localized: "Training dropped")
        default: return String(localized: "No recent data")
        }
    }

    static func proposalTitle(_ p: CoachProposal) -> String {
        switch p.kind {
        case "rest": return String(localized: "Rest instead")
        case "swap_easy": return String(localized: "Make it easy")
        case "shorten": return String(localized: "Shorten to \(Int(((p.factor ?? 1) * 100).rounded()))%")
        case "move": return String(localized: "Move to \(day(p.toDate ?? ""))")
        case "restore": return String(localized: "Put it back in the plan")
        default: return p.kind
        }
    }

    static func day(_ iso: String) -> String {
        guard let d = API.parseDate(iso) else { return iso }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func hm(_ minutes: Double?) -> String {
        guard let m = minutes, m.isFinite else { return "–" }
        let t = Int(m.rounded())
        return String(format: "%d:%02d", t / 60, t % 60)
    }

    static func signed(_ v: Double?, _ digits: Int = 1) -> String {
        guard let v, v.isFinite else { return "–" }
        let s = String(format: "%.\(digits)f", abs(v))
        if Double(s) == 0 { return "0" }
        return (v > 0 ? "+" : "−") + s
    }
}

/// The personal coach (web: /coach): today's readiness and brief, trends, goals, insights and the weekly review.
struct CoachView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case today, trends, goals, insights, week
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .today: "Today"
            case .trends: "Trends"
            case .goals: "Goals"
            case .insights: "Insights"
            case .week: "Week"
            }
        }
    }

    @State private var status = Resource<GarminStatus>("/api/garmin/status")
    @State private var tab: Tab = .today
    @State private var chatOpen = false
    @State private var onboarding = false
    /// "Skip for now" on this screen's card (the account-wide skip is the setup's own "Skip setup").
    @State private var onboardingSkipped = false
    @State private var notOnboarded = false
    @State private var redo = false
    @State private var nextGame: CoachGame?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let s = status.value {
                    if s.available {
                        Button { chatOpen = true } label: {
                            Label("Ask coach", systemImage: "bubble.left.and.text.bubble.right.fill").font(.headline)
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(CoachStyle.accent)
                        .accessibilityIdentifier("coach.ask")
                        if notOnboarded && !onboardingSkipped { onboardingPrompt }
                        if let g = nextGame { nextGameRow(g) }
                    }
                    if !s.available {
                        Text("The personal coach is available to this server's owner only.").foregroundStyle(.secondary)
                    } else if !s.connected && s.nightsStored == 0 {
                        connectCta
                    } else {
                        Picker("Section", selection: $tab) {
                            ForEach(Tab.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        syncBanner(s)
                        switch tab {
                        case .today: CoachTodaySection()
                        case .trends: CoachTrendsSection()
                        case .goals: CoachGoalsSection()
                        case .insights: CoachInsightsSection()
                        case .week: CoachWeekSection()
                        }
                    }
                } else if let e = status.error {
                    ErrorBanner(text: e)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .navigationTitle("Coach")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { GarminConnectView() } label: { Image(systemName: "applewatch") }
                    .accessibilityLabel("Garmin")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if notOnboarded {
                        Button { redo = false; onboarding = true } label: { Label("Setup questions", systemImage: "sparkles") }
                    } else {
                        // Starts from the saved answers (web: /coach/onboarding?redo=1).
                        Button { redo = true; onboarding = true } label: {
                            Label(CoachL10n.pick("Redo coach setup", "להגדיר מחדש את המאמן"), systemImage: "arrow.counterclockwise")
                        }
                    }
                    NavigationLink { CoachGamesView() } label: { Label(CoachL10n.pick("Games", "משחקים"), systemImage: "basketball.fill") }
                    NavigationLink { CoachSettingsView() } label: { Label("Coach settings", systemImage: "gearshape") }
                    NavigationLink { CustomWorkoutsView() } label: { Label("Workout builder", systemImage: "square.stack.3d.up") }
                } label: { Image(systemName: "slider.horizontal.3") }
                .accessibilityLabel(Text("Coach options"))
                .accessibilityIdentifier("coach.options")
            }
        }
        .sheet(isPresented: $chatOpen) { CoachChatView() }
        .fullScreenCover(isPresented: $onboarding, onDismiss: { Task { await checkOnboarded() } }) { CoachOnboardingView(redo: redo) { notOnboarded = false } }
        // Until the coach is set up: a "Set up your coach" card (web: OnboardingPrompt); "Skip for now" hides it on this device.
        .task { await checkOnboarded() }
        // "Next game" card; re-read on every appear so changes made on the games screen show when navigating back.
        .onAppear { Task { await loadNextGame() } }
        .onChange(of: Refresh.shared.tick) { _, _ in Task { await loadNextGame() } }
        .live(status, every: (status.value?.backfilling ?? false) || (status.value?.syncRequested ?? false) ? 5 : 60)
    }

    private func checkOnboarded() async {
        if let s = try? await CoachAPI.settings() {
            notOnboarded = !s.onboarded
            if s.onboardingSkipped == true { onboardingSkipped = true }
        }
    }

    private func loadNextGame() async {
        if let list = try? await CoachAPI.games() { nextGame = list.next }
    }

    /// "Next game: Thu 15 Dec · 20:00 vs Hapoel" → the games screen.
    private func nextGameRow(_ g: CoachGame) -> some View {
        NavigationLink { CoachGamesView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "basketball.fill").font(.title3).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(Theme.hoops, in: .rect(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                Text(g.nextText).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("coach.nextGame")
    }

    private var onboardingPrompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles").font(.title3).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(CoachStyle.accent, in: .rect(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CoachL10n.pick("Set up your coach", "הגדרת המאמן")).font(.headline)
                    Text(CoachL10n.pick("About 4 minutes: your goals, days and games, then a preview of your first week before anything is saved.",
                                        "בערך 4 דקות: מטרות, ימים ומשחקים, ואז תצוגה של השבוע הראשון לפני שמשהו נשמר.")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                Button(CoachL10n.pick("Start", "להתחיל")) { redo = false; onboarding = true }
                    .buttonStyle(.glassProminent).tint(CoachStyle.accent)
                    .accessibilityIdentifier("coach.onboarding.start")
                Button(CoachL10n.pick("Skip for now", "דילוג בינתיים")) { onboardingSkipped = true; Task { try? await CoachAPI.skipOnboarding() } }
                    .buttonStyle(.glass)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
    }

    private var connectCta: some View {

        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "applewatch").font(.title2).foregroundStyle(Color(.systemBackground))
                .frame(width: 44, height: 44).background(Color.primary, in: .rect(cornerRadius: 12, style: .continuous))
            Text("Connect Garmin").font(.headline)
            Text("Paste your Garmin Personal API key to start.").font(.subheadline).foregroundStyle(.secondary)
            NavigationLink { GarminConnectView() } label: {
                Text("Connect Garmin").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(CoachStyle.accent)
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder private func syncBanner(_ s: GarminStatus) -> some View {
        if s.needsNewKey || !s.connected || s.expiringSoon || s.state == "Error" {
            NavigationLink { GarminConnectView() } label: {
                Label {
                    Text(s.needsNewKey || !s.connected
                         ? String(localized: "The Garmin key needs replacing. Tap to paste a new one.")
                         : s.expiringSoon ? String(localized: "Garmin key expires in \(s.expiresInDays ?? 0) days. Create a new one in Garmin Connect.")
                         : String(localized: "Garmin hasn't answered for a while. FORMA keeps retrying."))
                        .font(.subheadline).multilineTextAlignment(.leading)
                } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(CoachStyle.load) }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CoachStyle.load.opacity(0.12), in: .rect(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 6) {
                if s.backfilling { ProgressView().controlSize(.mini) }
                let last = s.lastWellnessSyncAt ?? s.lastActivitySyncAt
                Text(s.backfilling ? String(localized: "Importing your Garmin history…")
                     : String(localized: "Last sync \(last?.formatted(.dateTime.weekday(.abbreviated).hour().minute()) ?? "–")"))
                Spacer()
                Button {
                    Task { await Toaster.shared.run(String(localized: "Sync started")) { try await API.shared.post("/api/garmin/sync") } }
                } label: { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
                .disabled(s.syncRequested)
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Today

struct CoachTodaySection: View {
    @State private var today = Resource<CoachToday>("/api/coach/me/today")

    var body: some View {
        Group {
            if let d = today.value { content(d) } else if let e = today.error { ErrorBanner(text: e) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
        }
        .live(today, every: 120)
    }

    @ViewBuilder private func content(_ d: CoachToday) -> some View {
        let r = d.readiness
        let tint = CoachStyle.band(r.band)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(tint.opacity(0.18), lineWidth: 11)
                    Circle().trim(from: 0, to: CGFloat(r.score ?? 0) / 100).stroke(tint, style: StrokeStyle(lineWidth: 11, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text(r.score.map(String.init) ?? "–").font(.system(size: 34, weight: .bold).monospacedDigit())
                        Text(CoachStyle.bandName(r.band)).font(.caption.weight(.semibold)).foregroundStyle(tint)
                    }
                }
                .frame(width: 112, height: 112)
                .accessibilityElement(children: .combine)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Readiness").font(.footnote).foregroundStyle(.secondary)
                    Text(d.narration ?? d.headlineText).font(.headline)
                    Text(confidence(r)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))

            ForEach(r.flags.filter { $0.severity != "info" || $0.code == "no_recent_data" }) { f in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CoachStyle.flagName(f.code)).font(.subheadline.weight(.semibold))
                        Text(f.evidence).font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(f.severity == "alert" ? Theme.urgent : CoachStyle.load) }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((f.severity == "alert" ? Theme.urgent : CoachStyle.load).opacity(0.1), in: .rect(cornerRadius: 14, style: .continuous))
            }

            if let s = d.safety { CoachSafetyCardView(card: s) }
            if let g = d.hrvGate, g.state != "in_band", let m = g.message, !m.isEmpty {
                Text(m).font(.subheadline).foregroundStyle(.secondary)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
            }
            if let sessions = d.coachSessions, !sessions.isEmpty {
                SectionHeader(title: CoachL10n.pick("Today's session", "האימון של היום"))
                ForEach(sessions) { cs in CoachSessionCardView(session: cs) }
            }

            if !d.proposals.isEmpty {
                SectionHeader(title: String(localized: "Suggested change"))
                ForEach(d.proposals) { p in CoachProposalCard(p: p) }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Today's session").font(.footnote).foregroundStyle(.secondary)
                if let s = d.session {
                    Text(s.title).font(.headline)
                    Text("\(s.targetKm.clean) km · \(s.status)").font(.footnote).foregroundStyle(.secondary)
                    CoachAskButton(context: CoachChatContext(sessionId: s.id, label: "\(CoachStyle.day(s.date)) · \(s.title)"), style: .wide)
                        .padding(.top, 6)

                } else {
                    Text("No run planned today")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))

            if !r.factors.isEmpty {
                SectionHeader(title: String(localized: "Why"))
                VStack(spacing: 0) {
                    ForEach(Array(r.factors.enumerated()), id: \.element.id) { i, f in
                        if i > 0 { Divider().padding(.leading, 52) }
                        factorRow(f)
                    }
                }
                .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                StatTile(value: CoachStyle.hm(d.sleep.map { Double($0.minutes) }), label: d.sleep?.score.map { String(localized: "Sleep · score \($0)") } ?? String(localized: "Sleep"), tint: CoachStyle.sleep)
                StatTile(value: d.hrv?.lastNight.map { "\($0) ms" } ?? "–", label: d.hrv?.baseline.map { String(localized: "HRV · usual \(Int($0.rounded()))") } ?? "HRV", tint: CoachStyle.hrv)
                StatTile(value: d.restingHr.map { "\($0) bpm" } ?? "–", label: d.restingHrBaseline.map { String(localized: "Resting HR · usual \(Int($0.rounded()))") } ?? String(localized: "Resting HR"), tint: CoachStyle.rhr)
                StatTile(value: d.bodyBattery.map(String.init) ?? "–", label: "Body Battery", tint: Theme.ok)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Training load").font(.headline)
                    Spacer()
                    Text(acwrBand(d.load.acwrBand)).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
                HStack {
                    metric(String(localized: "Acute:chronic"), d.load.acwr.map { String(format: "%.2f", $0) } ?? "–")
                    metric(String(localized: "Fitness"), "\(Int(d.load.fitness.rounded()))")
                    metric(String(localized: "Fatigue"), "\(Int(d.load.fatigue.rounded()))")
                    metric(String(localized: "Form"), CoachStyle.signed(d.load.form, 0))
                }
            }
            .padding(14)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
        }
    }

    private func confidence(_ r: CoachReadiness) -> String {
        if let m = r.missingReason {
            return m == "no_wellness_today" ? String(localized: "No overnight data yet. Wear your watch to sleep and sync.")
                : String(localized: "Not enough signals for a score today.")
        }
        switch r.confidence {
        case "high": return String(localized: "High confidence")
        case "medium": return String(localized: "Medium confidence")
        default: return String(localized: "Low confidence: still learning your baselines")
        }
    }

    private func acwrBand(_ b: String) -> String {
        switch b {
        case "low": return String(localized: "Below usual")
        case "optimal": return String(localized: "Sweet spot")
        case "caution": return String(localized: "Ramping")
        case "high": return String(localized: "Spike")
        default: return String(localized: "Needs 3 weeks")
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.title3.weight(.bold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func factorRow(_ f: CoachFactor) -> some View {
        let up = f.contribution >= 1, down = f.contribution <= -1
        let tint: Color = up ? Theme.ok : down ? Theme.urgent : .secondary
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: up ? "arrow.up.right" : down ? "arrow.down.right" : "minus")
                .font(.footnote.weight(.bold)).foregroundStyle(tint)
                .frame(width: 28, height: 28).background(tint.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(CoachStyle.factorName(f.code)).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(CoachStyle.signed(f.contribution)).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(tint)
                }
                Text(f.evidence).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}

struct CoachProposalCard: View {
    let p: CoachProposal
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(p.sessionTitle ?? p.sessionType) · \(CoachStyle.day(p.sessionDate))").font(.footnote).foregroundStyle(.secondary)
            Text(CoachStyle.proposalTitle(p)).font(.headline)
            Text(p.evidence).font(.footnote).foregroundStyle(.secondary)
            HStack {
                Button { decide(true) } label: { Label("Accept", systemImage: "checkmark") }
                    .buttonStyle(.glassProminent).tint(CoachStyle.accent)
                Button { decide(false) } label: { Label("Keep plan", systemImage: "xmark") }
                    .buttonStyle(.glass)
            }
            .disabled(busy)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
    }

    private func decide(_ accept: Bool) {
        busy = true
        Task {
            await Toaster.shared.run(accept ? String(localized: "Plan updated") : String(localized: "Kept as planned")) {
                try await API.shared.post("/api/coach/me/proposals/\(p.id)/\(accept ? "accept" : "decline")")
            }
            busy = false
        }
    }
}

// MARK: - Trends

struct CoachTrendsSection: View {
    @State private var days = 60
    @State private var trends = Resource<CoachTrends>("/api/coach/me/trends?days=60")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Range", selection: $days) {
                Text("30 days").tag(30)
                Text("60 days").tag(60)
                Text("90 days").tag(90)
            }
            .pickerStyle(.segmented)
            if let d = trends.value { charts(d) } else if let e = trends.error { ErrorBanner(text: e) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
        }
        .live(trends, every: 300)
        .onChange(of: days) { _, n in
            trends.path = "/api/coach/me/trends?days=\(n)"
            Task { await trends.load() }
        }
    }

    private func card<C: View>(_ title: LocalizedStringKey, @ViewBuilder _ chart: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            chart().frame(height: 150)
        }
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder private func charts(_ d: CoachTrends) -> some View {
        card("Readiness") {
            Chart(d.series.filter { $0.readiness != nil }) { x in
                BarMark(x: .value("Day", x.day, unit: .day), y: .value("Readiness", x.readiness ?? 0))
                    .foregroundStyle(CoachStyle.band(CoachStyle.band(score: x.readiness)))
            }
            .chartYScale(domain: 0...100)
        }
        card("HRV and its normal range") {
            Chart {
                ForEach(d.series.filter { $0.hrvLow != nil && $0.hrvHigh != nil }) { x in
                    AreaMark(x: .value("Day", x.day, unit: .day), yStart: .value("Low", x.hrvLow ?? 0), yEnd: .value("High", x.hrvHigh ?? 0))
                        .foregroundStyle(CoachStyle.hrv.opacity(0.15))
                }
                ForEach(d.series.filter { $0.hrv != nil }) { x in
                    LineMark(x: .value("Day", x.day, unit: .day), y: .value("HRV", x.hrv ?? 0))
                        .foregroundStyle(CoachStyle.hrv)
                        .symbol(.circle).symbolSize(12)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
        }
        card("Resting heart rate") {
            Chart(d.series.filter { $0.restingHr != nil }) { x in
                LineMark(x: .value("Day", x.day, unit: .day), y: .value("bpm", x.restingHr ?? 0))
                    .foregroundStyle(CoachStyle.rhr)
            }
            .chartYScale(domain: .automatic(includesZero: false))
        }
        card("Sleep") {
            Chart(d.series.filter { $0.sleepMinutes != nil }) { x in
                BarMark(x: .value("Day", x.day, unit: .day), y: .value("Hours", Double(x.sleepMinutes ?? 0) / 60))
                    .foregroundStyle(CoachStyle.sleep)
            }
        }
        card("Daily load and acute:chronic") {
            Chart {
                ForEach(d.series) { x in
                    BarMark(x: .value("Day", x.day, unit: .day), y: .value("Load", x.load))
                        .foregroundStyle(CoachStyle.load.opacity(0.6))
                }
                RuleMark(y: .value("Spike", 1.5 * maxLoad(d) / 2)).foregroundStyle(Theme.urgent.opacity(0.4)).lineStyle(StrokeStyle(dash: [3, 3]))
                ForEach(d.series.filter { $0.acwr != nil }) { x in
                    // ACWR drawn on the load scale (2.0 = top) so one chart carries both.
                    LineMark(x: .value("Day", x.day, unit: .day), y: .value("ACWR", (x.acwr ?? 0) * maxLoad(d) / 2), series: .value("Series", "acwr"))
                        .foregroundStyle(Color.primary)
                }
            }
        }
        card("Weekly load") {
            Chart(d.weekly) { w in
                BarMark(x: .value("Week", w.day, unit: .weekOfYear), y: .value("Load", w.load))
                    .foregroundStyle(CoachStyle.accent)
            }
        }
    }

    private func maxLoad(_ d: CoachTrends) -> Double { max(1, d.series.map(\.load).max() ?? 1) }
}

// MARK: - Goals

struct CoachGoalsSection: View {
    @State private var goals = Resource<CoachGoals>("/api/coach/me/goals")
    @State private var editing = false

    var body: some View {
        Group {
            if let d = goals.value { content(d) } else if let e = goals.error { ErrorBanner(text: e) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
        }
        .live(goals, every: 300)
        .sheet(isPresented: $editing) {
            if let t = goals.value?.targets { CoachTargetsSheet(targets: t) }
        }
    }

    private func distance(_ km: Double) -> String {
        abs(km - 21.0975) < 0.01 ? "21.1 km" : abs(km - 42.195) < 0.01 ? "42.2 km" : "\(km.clean) km"
    }

    @ViewBuilder private func content(_ d: CoachGoals) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let race = d.race {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Race goal").font(.footnote).foregroundStyle(.secondary)
                    Text(race.name).font(.title3.bold())
                    if let days = race.daysToGo { Text("in \(days) days").font(.footnote).foregroundStyle(.secondary) }
                    HStack {
                        StatTile(value: Durations.clock(race.prediction.blendedSeconds.map(Double.init)), label: String(localized: "Predicted"), tint: CoachStyle.accent)
                        if let t = race.targetSeconds { StatTile(value: Durations.clock(Double(t)), label: String(localized: "Target")) }
                    }
                    if let gap = race.gapToTargetSeconds {
                        Text(gap <= 0 ? String(localized: "\(Durations.clock(Double(-gap))) faster than target") : String(localized: "\(Durations.clock(Double(gap))) slower than target"))
                            .font(.footnote.weight(.semibold)).foregroundStyle(gap <= 0 ? Theme.ok : CoachStyle.load)
                    }
                }
                .padding(14)
                .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Race predictions").font(.headline)
                ForEach(d.predictions) { p in
                    HStack {
                        Text(distance(p.distanceKm))
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(Durations.clock(p.blendedSeconds.map(Double.init))).font(.body.weight(.semibold).monospacedDigit())
                            Text(basis(p.basis)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                if let note = d.predictions.dropFirst().first?.note, (d.predictions.dropFirst().first?.gapPercent).map({ abs($0) > 4 }) ?? false {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                goalTile(String(localized: "VO2max"), d.vo2Max.current.map { $0.clean } ?? "–",
                         d.vo2Max.change90.map { String(localized: "\(CoachStyle.signed($0)) in 90 days") }, d.vo2Max.target.map { (d.vo2Max.current ?? 0, $0) }, CoachStyle.accent)
                goalTile(String(localized: "This week"), "\(d.volume.thisWeekKm.clean) km",
                         d.volume.targetKm.map { String(localized: "of \($0.clean) km") } ?? String(localized: "4-wk avg \(d.volume.last4WeeksAvgKm.clean) km"),
                         d.volume.targetKm.map { (d.volume.thisWeekKm, $0) }, Theme.run)
                goalTile(String(localized: "Sleep (7 nights)"), CoachStyle.hm(d.sleep.avg7Minutes),
                         String(localized: "\(d.sleep.nightsMet) of \(d.sleep.nightsMeasured) on target"),
                         (Double(d.sleep.nightsMet), Double(max(1, d.sleep.nightsMeasured))), CoachStyle.sleep)
                goalTile(String(localized: "Weight"), d.weight.currentKg.map { "\($0.clean) kg" } ?? "–",
                         d.weight.kgToGo.map { String(localized: "\(CoachStyle.signed($0)) kg to goal") }, nil, Theme.ok)
            }

            HStack {
                Text("HRV trend").font(.headline)
                Spacer()
                Text(direction(d.hrv.direction)).font(.footnote.weight(.semibold))
                    .foregroundStyle(d.hrv.direction == "down" ? Theme.urgent : d.hrv.direction == "up" ? Theme.ok : .secondary)
            }
            .padding(14)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))

            Button { editing = true } label: { Label("Edit targets", systemImage: "target").frame(maxWidth: .infinity) }
                .buttonStyle(.glass)
        }
    }

    private func goalTile(_ title: String, _ value: String, _ caption: String?, _ progress: (Double, Double)?, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
            if let progress { ProgressBar(value: progress.0, total: progress.1, tint: tint) }
            if let caption { Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
    }

    private func basis(_ b: String) -> String {
        switch b {
        case "blended": return String(localized: "VO2max + recent runs")
        case "vo2max": return String(localized: "From VO2max")
        case "runs": return String(localized: "From recent runs")
        default: return String(localized: "Not enough data")
        }
    }

    private func direction(_ d: String) -> String {
        switch d {
        case "up": return String(localized: "Rising")
        case "down": return String(localized: "Falling")
        case "stable": return String(localized: "Stable")
        default: return String(localized: "Not enough data")
        }
    }
}

struct CoachTargetsSheet: View {
    let targets: CoachTargets
    @Environment(\.dismiss) private var dismiss
    @State private var vo2 = ""
    @State private var km = ""
    @State private var sleepHours = ""
    @State private var push = true

    var body: some View {
        NavigationStack {
            Form {
                TextField("VO2max target", text: $vo2).keyboardType(.decimalPad)
                TextField("Weekly km target", text: $km).keyboardType(.decimalPad)
                TextField("Sleep target (hours)", text: $sleepHours).keyboardType(.decimalPad)
                Toggle("Morning brief notification", isOn: $push)
            }
            .navigationTitle("Your targets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear {
                vo2 = targets.vo2MaxTarget.map { $0.clean } ?? ""
                km = targets.weeklyKmTarget.map { $0.clean } ?? ""
                sleepHours = targets.sleepTargetMinutes.map { (Double($0) / 60).clean } ?? ""
                push = targets.morningBriefPush
            }
        }
    }

    private func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }

    private func save() {
        let body = CoachTargets(vo2MaxTarget: number(vo2), weeklyKmTarget: number(km),
                                sleepTargetMinutes: number(sleepHours).map { Int(($0 * 60).rounded()) }, morningBriefPush: push)
        Task {
            await Toaster.shared.run(String(localized: "Targets saved")) { try await API.shared.put("/api/coach/me/goals", body) }
            dismiss()
        }
    }
}

// MARK: - Insights

struct CoachInsightsSection: View {
    @State private var insights = Resource<CoachInsights>("/api/coach/me/insights")

    var body: some View {
        Group {
            if let d = insights.value { content(d) } else if let e = insights.error { ErrorBanner(text: e) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
        }
        .live(insights, every: 600)
    }

    @ViewBuilder private func content(_ d: CoachInsights) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Based on \(d.daysAnalysed) days").font(.footnote).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                Text("What moves your recovery").font(.headline)
                ForEach(d.correlations) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.evidence).font(.subheadline).foregroundStyle(c.enough ? .primary : .secondary)
                        if c.enough, let rho = c.rho { Text(verbatim: "ρ \(String(format: "%.2f", rho)) · n \(c.n)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                }
                Text("Correlations, not proof of cause. Needs 21+ paired days.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text("Late workouts (after 20:00)").font(.headline)
                ForEach(d.lateWorkouts) { g in Text(g.evidence).font(.subheadline).foregroundStyle(g.enough ? .primary : .secondary) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))

            intensity(d.intensity)

            if !d.decoupling.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Aerobic decoupling").font(.headline)
                        Spacer()
                        if let m = d.decouplingMedian { Text("Median \(m.clean)%").font(.footnote.weight(.semibold)) }
                    }
                    Text("Under 5% on long easy runs = solid aerobic base.").font(.caption).foregroundStyle(.secondary)
                    Chart(d.decoupling) { x in
                        BarMark(x: .value("Day", x.day, unit: .day), y: .value("%", x.decouplingPercent))
                            .foregroundStyle(x.decouplingPercent <= 5 ? Theme.ok : CoachStyle.load)
                        RuleMark(y: .value("5%", 5)).foregroundStyle(CoachStyle.load.opacity(0.5)).lineStyle(StrokeStyle(dash: [3, 3]))
                    }
                    .frame(height: 130)
                }
                .padding(14)
                .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
            }

            if d.efficiency.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Efficiency factor (easy runs)").font(.headline)
                        Spacer()
                        if let c = d.efficiencyChangePercent { Text("\(CoachStyle.signed(c))%").font(.footnote.weight(.semibold).monospacedDigit()) }
                    }
                    Chart(d.efficiency) { x in
                        LineMark(x: .value("Week", x.day, unit: .weekOfYear), y: .value("EF", x.efficiencyFactor)).foregroundStyle(Theme.run).symbol(.circle)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 130)
                }
                .padding(14)
                .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func intensity(_ i: CoachIntensity) -> some View {
        let total = Double(max(1, i.lowSeconds + i.moderateSeconds + i.highSeconds))
        let verdict: String = switch i.verdict {
        case "polarized": String(localized: "Well balanced: most time easy, a little hard.")
        case "threshold_heavy": String(localized: "A lot of time in the middle zone. Make easy days easier.")
        case "too_hard": String(localized: "Too much hard running. Add easy volume.")
        default: String(localized: "Not enough heart-rate data yet.")
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Intensity distribution (28 days)").font(.headline)
            GeometryReader { g in
                HStack(spacing: 0) {
                    Rectangle().fill(Theme.ok).frame(width: g.size.width * Double(i.lowSeconds) / total)
                    Rectangle().fill(Color(light: 0xffcc00, dark: 0xffd60a)).frame(width: g.size.width * Double(i.moderateSeconds) / total)
                    Rectangle().fill(Theme.urgent).frame(width: g.size.width * Double(i.highSeconds) / total)
                }
            }
            .frame(height: 12)
            .clipShape(.capsule)
            HStack {
                Text("Easy \(Int((Double(i.lowSeconds) / total * 100).rounded()))%")
                Spacer()
                Text("Moderate \(Int((Double(i.moderateSeconds) / total * 100).rounded()))%")
                Spacer()
                Text("Hard \(Int((Double(i.highSeconds) / total * 100).rounded()))%")
            }
            .font(.caption).foregroundStyle(.secondary)
            Text(verdict).font(.subheadline)
        }
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Week

struct CoachWeekSection: View {
    @State private var start: String?
    @State private var week = Resource<CoachWeek>("/api/coach/me/week")

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { shift(-7) } label: { Image(systemName: "chevron.backward") }.buttonStyle(.glass).disabled(week.value == nil)
                Spacer()
                VStack(spacing: 0) {
                    Text(week.value.map { String(localized: "Week of \(CoachStyle.day($0.weekStart))") } ?? "…").font(.headline)
                    if week.value?.complete == false { Text("In progress").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { shift(7) } label: { Image(systemName: "chevron.forward") }.buttonStyle(.glass).disabled(week.value?.complete != true)
            }
            if let w = week.value { content(w) } else if let e = week.error { ErrorBanner(text: e) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
        }
        .live(week, every: 600)
    }

    private func shift(_ days: Int) {
        guard let w = week.value, let d = API.parseDate(w.weekStart), let next = Calendar(identifier: .gregorian).date(byAdding: .day, value: days, to: d) else { return }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        start = f.string(from: next)
        week.path = "/api/coach/me/week?start=\(start ?? "")"
        Task { await week.load() }
    }

    @ViewBuilder private func content(_ w: CoachWeek) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            StatTile(value: "\(w.runs)", label: String(localized: "Runs"))
            StatTile(value: "\(w.runKm.clean)", label: String(localized: "km"), tint: Theme.run)
            StatTile(value: "\(Int(w.load.rounded()))", label: String(localized: "Load"), tint: CoachStyle.load)
            StatTile(value: w.avgReadiness.map { "\(Int($0.rounded()))" } ?? "–", label: String(localized: "Readiness"),
                     tint: CoachStyle.band(CoachStyle.band(score: w.avgReadiness.map { Int($0.rounded()) })))
            StatTile(value: CoachStyle.hm(w.sleepAvgMinutes), label: String(localized: "Sleep"), tint: CoachStyle.sleep)
            StatTile(value: w.hrvAvg.map { $0.clean } ?? "–", label: "HRV", tint: CoachStyle.hrv)
        }
        if !w.highlights.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Highlights").font(.headline)
                ForEach(w.highlights) { h in Label(h.text, systemImage: "circle.fill").labelStyle(BulletLabelStyle()) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.background.secondary, in: .rect(cornerRadius: 18, style: .continuous))
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("Focus for next week").font(.footnote).foregroundStyle(.secondary)
            Text(w.focusText).font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(CoachStyle.accent.opacity(0.1), in: .rect(cornerRadius: 18, style: .continuous))
    }
}

private struct BulletLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.system(size: 5)).foregroundStyle(.secondary)
            configuration.title.font(.subheadline)
        }
    }
}
