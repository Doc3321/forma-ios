import SwiftUI
import HealthKit
import UIKit

/// A session by id (web: /hoops/session?id=). The phone's copy wins; the server copy is only fetched when this
/// device doesn't have it, or refreshed in the background when nothing local is pending.
struct HoopsSessionView: View {
    let id: String
    @State private var store = HoopsSessionStore.shared
    @State private var missing = false

    var body: some View {
        Group {
            if let r = store.record(id) {
                if r.doc.status == "InProgress" {
                    HoopsActiveSessionView(record: r)
                } else {
                    HoopsSessionReviewView(record: r)
                }
            } else if missing {
                ContentUnavailableView("This session doesn't exist anymore.", systemImage: "basketball")
            } else {
                ProgressView()
            }
        }
        .task(id: id) { await load() }
    }

    private func load() async {
        if let local = store.record(id) {
            if local.rev == local.syncedRev && local.sync == "synced",
               let doc = try? await API.shared.get("/api/hoops/sessions/\(id)", as: HoopsSessionDoc.self) {
                store.adoptServer(doc)
            } else if local.rev != local.syncedRev {
                store.scheduleSync(id, delay: 0)
            }
            return
        }
        do {
            let doc = try await API.shared.get("/api/hoops/sessions/\(id)", as: HoopsSessionDoc.self)
            store.adoptServer(doc)
        } catch {
            missing = true
        }
    }
}

// MARK: - Live session

struct HoopsActiveSessionView: View {
    let record: HoopsLocalRecord
    @Environment(\.dismiss) private var dismiss
    @State private var store = HoopsSessionStore.shared
    @State private var library = HoopsLibrary.shared
    @AppStorage("hoops.autoRest") private var autoRest = true
    @AppStorage("hoops.autoFinishSet") private var autoFinish = true

    @State private var selectedId: String?
    @State private var tally = HoopsTally()
    @State private var taps: [Bool] = []
    @State private var zone: String?
    @State private var side: String?
    @State private var lastSaved: String?
    @State private var restEnds: Date?
    @State private var restLabel = ""
    @State private var workEnds: Date?
    @State private var banner: String?
    @State private var slots: [String: HoopsSlotHistory] = [:]
    @State private var showFinish = false
    @State private var showAdd = false
    @State private var showSpot = false
    @State private var confirmDiscard = false
    @State private var editingSet: HoopsShootingSet?

    private var doc: HoopsSessionDoc { record.doc }
    private var items: [HoopsSessionItem] { doc.sortedItems }
    private var item: HoopsSessionItem? {
        if let s = selectedId, let i = items.first(where: { $0.id == s }) { return i }
        return items.isEmpty ? nil : items[min(doc.currentIndex, items.count - 1)]
    }
    private var itemSets: [HoopsShootingSet] { item.map { doc.setsOf($0.id) } ?? [] }
    private var nextSet: Int { itemSets.count + 1 }
    private var planned: Int { max(1, item?.target ?? 10) }
    private var tallyKey: String { HoopsTally.key(doc.id, item?.id ?? "-", nextSet) }
    private var paused: Bool { doc.pausedAt != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let banner {
                    Label(banner, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ok)
                        .transition(.opacity)
                }
                if record.sync == "error", let e = record.error {
                    ErrorBanner(text: HoopsText.fmt(String(localized: "The server didn't accept the last change: {error}. Everything is still saved on this phone."), ["error": e]))
                }
                if items.isEmpty {
                    EmptyState(symbol: "basketball", title: String(localized: "No exercises yet."), detail: String(localized: "Add a drill or free shooting to start logging."))
                    Button { showAdd = true } label: { Label("Add exercise", systemImage: "plus") }
                        .buttonStyle(.glassProminent).tint(Theme.hoops).frame(maxWidth: .infinity)
                } else {
                    drillStrip
                    if let item { drillCard(item) }
                    if let item, !itemSets.isEmpty || (!item.isShots && doc.progress(item).done + doc.progress(item).extra > 0) {
                        loggedSets(item)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .background(Color(.systemGroupedBackground))
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) { bottomControls }
        .navigationTitle(doc.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(isPresented: $showFinish) {
            HoopsFinishSheet(doc: doc, elapsed: doc.elapsedSeconds(), submitLabel: String(localized: "Save session"),
                             onAddAnother: { showFinish = false; showAdd = true }) { result in finish(result) }
        }
        .sheet(isPresented: $showAdd) { HoopsAddExerciseSheet(onDrill: addDrill, onShooting: addShooting) }
        .sheet(isPresented: $showSpot) {
            HoopsSpotPicker(selected: zone) { zone = $0 }
                .presentationDetents([.medium])
        }
        .sheet(item: $editingSet) { set in
            HoopsSetEditor(set: set) { attempts, makes, z in
                store.mutate(doc.id) { r in
                    guard let i = r.doc.sets.firstIndex(where: { $0.id == set.id }) else { return }
                    r.doc.sets[i].attempts = max(1, attempts)
                    r.doc.sets[i].makes = min(makes, max(1, attempts))
                    r.doc.sets[i].zone = z
                    r.doc.sets[i].clientUpdatedAt = HoopsStamp.next()
                }
            } onDelete: {
                store.mutate(doc.id) { r in if let t = r.doc.removeSet(set.id) { r.tombSets.append(t) } }
            }
            .presentationDetents([.medium])
        }
        .confirmationDialog("Delete this session and everything recorded in it?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Delete session", role: .destructive) { discard() }
            Button("Keep", role: .cancel) {}
        }
        .onChange(of: tallyKey, initial: true) { resetInputs() }
        .task(id: restEnds) { await waitRest() }
        .task(id: workEnds) { await waitWork() }
        .task(id: doc.id) { await loadSlots() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .animation(.snappy, value: banner)
        .animation(.snappy, value: restEnds)
    }

    // MARK: header

    private var header: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(paused ? "Paused" : "Time").font(.caption.weight(.semibold)).foregroundStyle(paused ? Theme.waiting : Color.secondary)
                    Text(Durations.clock(Double(doc.elapsedSeconds(now: ctx.date))))
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Shots").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text("\(doc.makes)/\(doc.attempts) · \(HoopsText.pct(doc.makes, doc.attempts))")
                        .font(.title3.weight(.bold).monospacedDigit())
                }
            }
            .padding(16)
            .background(.background.secondary, in: .rect(cornerRadius: 22, style: .continuous))
        }
        .padding(.top, 8)
    }

    private var drillStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, i in
                        let p = doc.progress(i)
                        let current = i.id == item?.id
                        Button { selectedId = i.id } label: {
                            HStack(spacing: 6) {
                                Image(systemName: p.skipped ? "forward.fill" : p.complete ? "checkmark.circle.fill" : "\(min(index + 1, 50)).circle")
                                    .foregroundStyle(p.complete ? (p.skipped ? Color.secondary : Theme.ok) : (current ? Color.white : Theme.hoops))
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(i.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text("\(p.done)/\(p.planned)\(p.extra > 0 ? " +\(p.extra)" : "")")
                                        .font(.caption2.monospacedDigit()).opacity(0.8)
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .foregroundStyle(current ? Color.white : Color.primary)
                            .background(current ? Theme.hoops : Color(.secondarySystemGroupedBackground), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .id(i.id)
                    }
                    Button { showAdd = true } label: {
                        Image(systemName: "plus").frame(width: 40, height: 40)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Add exercise")
                }
            }
            .onChange(of: item?.id) { if let id = item?.id { withAnimation { proxy.scrollTo(id, anchor: .center) } } }
        }
    }

    // MARK: current drill

    @ViewBuilder
    private func drillCard(_ item: HoopsSessionItem) -> some View {
        let p = doc.progress(item)
        Card(tint: Theme.hoops) {
            if let section = item.section { Text(section).font(.caption.weight(.bold)).foregroundStyle(Theme.hoops).textCase(.uppercase) }
            HStack(alignment: .firstTextBaseline) {
                Text(item.name).font(.title2.weight(.bold))
                Spacer()
                if p.skipped { StatusPill(text: String(localized: "Skipped")) }
                else if p.complete { StatusPill(text: String(localized: "Done"), color: Theme.ok) }
            }
            Text(setLine(item, p)).font(.headline).foregroundStyle(.secondary)
            if let label = setLabel(item, p.next ?? nextSet) { Text(label).font(.subheadline) }
            prescription(item)
            if let cues = item.cues, !cues.isEmpty { Text(cues).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.hoops) }
            if let notes = item.notes, !notes.isEmpty { Text(notes).font(.subheadline).italic() }
            if HoopsConst.fullRecovery(item.intent) {
                Label("Full recovery — quality over fatigue", systemImage: "bolt.fill").font(.footnote.weight(.semibold)).foregroundStyle(Theme.hoops)
            }
            lastTime(item)

            if item.isShots {
                Divider()
                Button { showSpot = true } label: {
                    HStack {
                        Label("Spot", systemImage: "mappin.and.ellipse")
                        Spacer()
                        Text(zone.map { HoopsText.zone($0) } ?? String(localized: "Not set")).foregroundStyle(zone == nil ? Color.secondary : Color.primary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if item.side != nil {
                    Picker("Side", selection: $side) {
                        Text("–").tag(String?.none)
                        Text("Left").tag(String?.some("Left"))
                        Text("Right").tag(String?.some("Right"))
                    }
                    .pickerStyle(.segmented)
                }
                tallyPanel(item, p)
            } else {
                Divider()
                repPanel(item, p)
            }
        }
    }

    private func setLine(_ item: HoopsSessionItem, _ p: HoopsItemProgress) -> String {
        if let n = p.next { return HoopsText.fmt(String(localized: "Set {n} of {total}"), ["n": "\(n)", "total": "\(p.planned)"]) }
        if p.extra > 0 { return HoopsText.fmt(String(localized: "{planned} planned + {extra} extra"), ["planned": "\(p.planned)", "extra": "\(p.extra)"]) }
        return HoopsText.fmt(String(localized: "Plan done: {n} of {n} sets"), ["n": "\(p.planned)"])
    }

    private func setLabel(_ item: HoopsSessionItem, _ n: Int) -> String? {
        guard let labels = item.setLabels, n >= 1, n <= labels.count, !labels[n - 1].isEmpty else { return nil }
        return labels[n - 1]
    }

    @ViewBuilder
    private func prescription(_ item: HoopsSessionItem) -> some View {
        let unit = item.isShots ? String(localized: "shots") : String(localized: "reps")
        let base: String = item.measure == "Time" ? "\(item.plannedSets) × \(item.seconds ?? 60)s" : "\(item.plannedSets) × \(item.target) \(unit)"
        let raw: [String?] = [
            base,
            item.makesTarget.map { HoopsText.fmt(String(localized: "Makes goal: {n}/{t}"), ["n": "\($0)", "t": "\(item.target)"]) },
            item.targetPercent.map { HoopsText.fmt(String(localized: "aim {n}%"), ["n": "\($0)"]) },
            item.distanceMeters.map { "\($0) m" },
            HoopsText.rest(item.repRestSeconds, item.repRestMaxSeconds).map { HoopsText.fmt(String(localized: "{rest} between reps"), ["rest": $0]) },
            HoopsText.rest(item.restSeconds, item.restMaxSeconds).map { HoopsText.fmt(String(localized: "{rest} between sets"), ["rest": $0]) },
        ]
        Text(raw.compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func lastTime(_ item: HoopsSessionItem) -> some View {
        if let key = item.slotKey, let slot = slots[key] {
            if let last = slot.sessions.first {
                Text(item.isShots
                     ? HoopsText.fmt(String(localized: "Last time ({date}): {makes}/{attempts}"), ["date": HoopsDay.dayMonth(last.date), "makes": "\(last.makes)", "attempts": "\(last.attempts)"])
                     : HoopsText.fmt(String(localized: "Last time ({date}): {n} sets"), ["date": HoopsDay.dayMonth(last.date), "n": "\((last.repSets ?? 0) + (last.extraSets ?? 0))"]))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let s = slot.suggestion, let text = suggestionText(s) {
                Label(text, systemImage: "lightbulb").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func suggestionText(_ s: HoopsProgression) -> String? {
        switch s.action {
        case "raise_goal":
            return s.suggestedMakes.map { HoopsText.fmt(String(localized: "Goal met in your last sessions: try {n} makes."), ["n": "\($0)"]) }
                ?? String(localized: "Goal met in your last sessions: raise it a little.")
        case "add_set": return String(localized: "Steady results: try adding a set.")
        case "move_back": return String(localized: "Below the goal lately: step a little closer or keep this one.")
        default:
            return s.code == "need_sessions" ? String(localized: "A suggestion comes after three comparable sessions.") : nil
        }
    }

    // MARK: shooting tally

    @ViewBuilder
    private func tallyPanel(_ item: HoopsSessionItem, _ p: HoopsItemProgress) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(tally.makes)").font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(Theme.ok)
                Text("/").font(.system(size: 36, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                Text("\(tally.attempts)").font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                Text(HoopsText.fmt(String(localized: "of {n} planned"), ["n": "\(planned)"])).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(tally.makes) makes of \(tally.attempts) attempts, \(planned) planned")

            if tally.misses > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Misses by direction").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        missButton("Short", \.short)
                        missButton("Long", \.long)
                        missButton("Left", \.left)
                        missButton("Right", \.right)
                    }
                }
            }

            HStack(spacing: 10) {
                Stepper(value: Binding(get: { tally.makes }, set: { setCounts(makes: $0, attempts: tally.attempts) }), in: 0...max(0, tally.attempts)) {
                    Text("Makes").font(.subheadline)
                }
                Stepper(value: Binding(get: { tally.attempts }, set: { setCounts(makes: tally.makes, attempts: $0) }), in: 0...200) {
                    Text("Attempts").font(.subheadline)
                }
            }
            .font(.subheadline)

            HStack(spacing: 10) {
                Button { undoTap() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.glass)
                    .disabled(tally.attempts == 0)
                Spacer()
                if p.next == nil {
                    Button { saveSet(extra: true) } label: { Label("Log extra set", systemImage: "plus") }
                        .buttonStyle(.glass)
                        .disabled(tally.attempts == 0)
                } else {
                    Menu {
                        Button { saveSet(extra: true) } label: { Label("Save as extra set", systemImage: "plus") }
                    } label: {
                        Text("Save set")
                    } primaryAction: {
                        saveSet(extra: false)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.hoops)
                    .disabled(tally.attempts == 0)
                }
            }
            if lastSaved != nil || !doc.sets.isEmpty {
                Button { undoLastSet() } label: { Label("Undo last set", systemImage: "arrow.uturn.backward.circle") }
                    .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func missButton(_ title: LocalizedStringKey, _ path: WritableKeyPath<HoopsTally, Int>) -> some View {
        Button {
            guard tally.classified < tally.misses else { return }
            tally[keyPath: path] += 1
            tally.save(tallyKey)
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            VStack(spacing: 0) {
                Text(title).font(.caption.weight(.semibold))
                Text("\(tally[keyPath: path])").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Clear") { tally[keyPath: path] = 0; tally.save(tallyKey) }
        }
    }

    // MARK: reps / time

    @ViewBuilder
    private func repPanel(_ item: HoopsSessionItem, _ p: HoopsItemProgress) -> some View {
        VStack(spacing: 12) {
            Text(HoopsText.fmt(String(localized: "{done} of {total} sets done"), ["done": "\(p.done)", "total": "\(p.planned)"])
                 + (p.extra > 0 ? " · +\(p.extra)" : ""))
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
            if item.measure == "Time" {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    let left = workEnds.map { max(0, $0.timeIntervalSince(ctx.date)) }
                    Button {
                        workEnds = workEnds == nil ? Date().addingTimeInterval(Double(item.seconds ?? 60)) : nil
                    } label: {
                        Label(left.map { Durations.clock($0) } ?? HoopsText.fmt(String(localized: "Start timer ({n}s)"), ["n": "\(item.seconds ?? 60)"]),
                              systemImage: workEnds == nil ? "timer" : "stop.fill")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
            }
            HStack {
                Button { repSet(extra: true) } label: { Label("Extra set", systemImage: "plus") }.buttonStyle(.glass)
                Spacer()
                Button { repUndo() } label: { Label("Undo set", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.glass)
                    .disabled(p.done + p.extra == 0)
            }
        }
    }

    // MARK: logged sets

    private func loggedSets(_ item: HoopsSessionItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: String(localized: "Logged"), count: itemSets.count)
            if item.isShots {
                ForEach(itemSets) { s in
                    Button { editingSet = s } label: {
                        HStack {
                            Text(s.extra ? String(localized: "Extra") : HoopsText.fmt(String(localized: "Set {n}"), ["n": "\(s.setNumber)"]))
                                .font(.subheadline).foregroundStyle(s.extra ? Theme.hoops : Color.secondary).frame(width: 64, alignment: .leading)
                            Text([s.zone.map { HoopsText.zone($0) }, s.side.map { HoopsText.side($0) }, Self.missText(s)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Text("\(s.makes)/\(s.attempts)").font(.body.weight(.semibold).monospacedDigit())
                            Image(systemName: "pencil").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(.background.secondary, in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    static func missText(_ s: HoopsShootingSet) -> String {
        [(s.missShort, String(localized: "short")), (s.missLong, String(localized: "long")), (s.missLeft, String(localized: "left")), (s.missRight, String(localized: "right"))]
            .compactMap { n, w in (n ?? 0) > 0 ? "\(n ?? 0) \(w)" : nil }
            .joined(separator: " · ")
    }

    // MARK: bottom (thumb reach)

    @ViewBuilder
    private var bottomControls: some View {
        VStack(spacing: 10) {
            if let restEnds { restPanel(restEnds) }
            if let item, !items.isEmpty {
                if item.isShots {
                    HStack(spacing: 12) {
                        bigButton(String(localized: "Miss"), symbol: "xmark", color: Theme.urgent) { tap(make: false) }
                        bigButton(String(localized: "Make"), symbol: "checkmark", color: Theme.ok) { tap(make: true) }
                    }
                } else {
                    let p = doc.progress(item)
                    if p.next != nil {
                        bigButton(String(localized: "Set done"), symbol: "checkmark", color: Theme.hoops) { repSet(extra: false) }
                    } else {
                        Button { goNext() } label: {
                            Label("Next drill", systemImage: "arrow.right").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                        }
                        .buttonStyle(.glassProminent).tint(Theme.hoops)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(.bar)
        .disabled(paused)
        .opacity(paused ? 0.5 : 1)
    }

    private func bigButton(_ title: String, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 30, weight: .heavy))
                Text(title).font(.title3.weight(.bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 104)
            .background(color.gradient, in: .rect(cornerRadius: 24, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func restPanel(_ end: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Rest").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(Durations.clock(max(0, end.timeIntervalSince(ctx.date)))).font(.title.weight(.bold).monospacedDigit())
                    if !restLabel.isEmpty { Text(restLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                GlassEffectContainer {
                    HStack(spacing: 8) {
                        Button("+30 s") { restEnds = end.addingTimeInterval(30) }.buttonStyle(.glass)
                        Button("Skip") { restEnds = nil }.buttonStyle(.glass)
                    }
                }
            }
            .padding(12)
            .background(.background.secondary, in: .rect(cornerRadius: 18))
        }
    }

    // MARK: toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { togglePause() } label: { Image(systemName: paused ? "play.fill" : "pause.fill") }
                .accessibilityLabel(paused ? "Resume" : "Pause")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if let item {
                    let p = doc.progress(item)
                    if p.complete {
                        Button { store.mutate(doc.id) { $0.doc.reopenItem(item.id) } } label: { Label("Reopen", systemImage: "arrow.uturn.backward") }
                    } else {
                        Button { store.mutate(doc.id) { $0.doc.finishItem(item.id) }; goNext() } label: { Label("Finish drill", systemImage: "checkmark") }
                        Button { store.mutate(doc.id) { $0.doc.skipItem(item.id) }; goNext() } label: { Label("Skip drill", systemImage: "forward") }
                    }
                    Button { goNext() } label: { Label("Next drill", systemImage: "arrow.right") }
                }
                Button { showAdd = true } label: { Label("Add exercise", systemImage: "plus") }
                Divider()
                Toggle(isOn: $autoRest) { Label("Start rest after each set", systemImage: "timer") }
                Toggle(isOn: $autoFinish) { Label("Finish sets automatically", systemImage: "checkmark.circle") }
                Divider()
                Button(role: .destructive) { confirmDiscard = true } label: { Label("Delete session", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("Session options")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Finish") { showFinish = true }
                .buttonStyle(.glassProminent)
                .tint(Theme.hoops)
        }
        ToolbarItem(placement: .topBarLeading) { HoopsSyncPill(record: record) }
    }

    // MARK: actions

    private func resetInputs() {
        tally = HoopsTally.load(tallyKey)
        taps = []
        guard let item else { return }
        let previous = itemSets.last
        // A new set keeps the last spot unless the plan says otherwise; a new drill starts from its own.
        zone = doc.zone(for: item, set: nextSet) ?? previous?.zone
        if previous == nil { side = item.side == "Left" || item.side == "Right" ? item.side : nil }
    }

    private func setCounts(makes: Int, attempts: Int) {
        let a = max(0, min(200, attempts))
        tally.attempts = a
        tally.makes = max(0, min(makes, a))
        if tally.classified > tally.misses { tally.short = 0; tally.long = 0; tally.left = 0; tally.right = 0 }
        taps = []
        tally.save(tallyKey)
    }

    private func tap(make: Bool) {
        guard let item, item.isShots, tally.attempts < 200 else { return }
        tally.attempts += 1
        if make { tally.makes += 1 }
        taps.append(make)
        tally.save(tallyKey)
        UIImpactFeedbackGenerator(style: make ? .medium : .rigid).impactOccurred()
        if autoFinish && tally.attempts >= planned { saveSet(extra: false) }
    }

    private func undoTap() {
        guard tally.attempts > 0 else { return }
        let wasMake = taps.popLast() ?? (tally.makes >= tally.attempts)
        tally.attempts -= 1
        if wasMake && tally.makes > 0 { tally.makes -= 1 }
        tally.makes = min(tally.makes, tally.attempts)
        if tally.classified > tally.misses { tally.short = 0; tally.long = 0; tally.left = 0; tally.right = 0 }
        tally.save(tallyKey)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func saveSet(extra: Bool) {
        guard let item, item.isShots else { return }
        let attempts = tally.attempts
        guard attempts >= 1 else {
            Toaster.shared.show(String(localized: "Set at least one attempt first."), error: true)
            return
        }
        let p = doc.progress(item)
        let isExtra = extra || p.next == nil
        let counted = tally
        let key = tallyKey
        let z = zone
        let sd = side
        var savedId: String?
        store.mutate(doc.id) { r in
            savedId = r.doc.recordShots(item.id, attempts: attempts, makes: counted.makes, zone: z, side: sd, extra: isExtra, misses: counted)?.id
        }
        guard let saved = savedId else { return }
        HoopsTally().save(key)
        tally = HoopsTally()
        taps = []
        lastSaved = saved
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        afterSet(item, planDone: !isExtra && p.next == p.planned)
    }

    private func undoLastSet() {
        let candidate = lastSaved ?? doc.sets.max { $0.recordedAt < $1.recordedAt }?.id
        guard let target = candidate, let removed = doc.sets.first(where: { $0.id == target }) else { return }
        if !removed.extra {
            HoopsTally(makes: removed.makes, attempts: removed.attempts, short: removed.missShort ?? 0, long: removed.missLong ?? 0,
                       left: removed.missLeft ?? 0, right: removed.missRight ?? 0)
                .save(HoopsTally.key(doc.id, removed.itemId, removed.setNumber))
        }
        store.mutate(doc.id) { r in if let t = r.doc.removeSet(target) { r.tombSets.append(t) } }
        selectedId = removed.itemId
        lastSaved = nil
        banner = nil
        restEnds = nil
        Toaster.shared.show(String(localized: "Last set removed"))
    }

    private func repSet(extra: Bool) {
        guard let item, !item.isShots else { return }
        let p = doc.progress(item)
        var ok = false
        store.mutate(doc.id) { r in ok = extra ? r.doc.addExtraRepSet(item.id) : r.doc.completeRepSet(item.id) }
        guard ok else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        workEnds = nil
        afterSet(item, planDone: !extra && p.next == p.planned)
    }

    private func repUndo() {
        guard let item else { return }
        store.mutate(doc.id) { r in r.doc.undoRepSet(item.id) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func restSeconds(_ item: HoopsSessionItem) -> Int? {
        guard let s = item.restSeconds, s > 0 else { return nil }
        return HoopsConst.fullRecovery(item.intent) ? (item.restMaxSeconds ?? s) : s
    }

    private func afterSet(_ item: HoopsSessionItem, planDone: Bool) {
        if planDone {
            let list = items
            let after = list.drop(while: { $0.id != item.id }).dropFirst()
            // Read from the latest copy: the set just saved is in the store already.
            let latest = store.record(doc.id)?.doc ?? doc
            let next = (Array(after) + list).first { $0.id != item.id && !latest.isComplete($0) }
            banner = next == nil ? String(localized: "All exercises done. Finish when you're ready.")
                : HoopsText.fmt(String(localized: "{name} done"), ["name": item.name])
            if let next { selectedId = next.id }
            Task { try? await Task.sleep(for: .seconds(2.6)); banner = nil }
            if autoRest, let s = restSeconds(item) {
                restLabel = next.map { HoopsText.fmt(String(localized: "Next: {name}"), ["name": $0.name]) } ?? ""
                restEnds = Date().addingTimeInterval(Double(s))
            }
        } else if autoRest, let s = restSeconds(item) {
            restLabel = item.name
            restEnds = Date().addingTimeInterval(Double(s))
        }
    }

    private func goNext() {
        let latest = store.record(doc.id)?.doc ?? doc
        let list = latest.sortedItems
        guard let current = item, let at = list.firstIndex(where: { $0.id == current.id }) else { return }
        let next = list[(at + 1)...].first { !latest.isComplete($0) } ?? list.first { $0.id != current.id && !latest.isComplete($0) }
        if let next { selectedId = next.id } else { showFinish = true }
    }

    private func togglePause() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        store.mutate(doc.id) { r in
            if let p = r.doc.pausedAt.flatMap(API.parseDate) {
                r.doc.pausedSeconds += Int(Date().timeIntervalSince(p).rounded())
                r.doc.pausedAt = nil
            } else {
                r.doc.pausedAt = HoopsStamp.iso()
            }
        }
    }

    private func addDrill(_ d: HoopsDrill) {
        let added = HoopsSessionDoc.item(from: d, position: items.count)
        store.mutate(doc.id) { $0.doc.append(added) }
        selectedId = added.id
    }

    private func addShooting() {
        let added = HoopsSessionDoc.freeShooting(String(localized: "Extra shooting"), position: items.count, zone: zone)
        store.mutate(doc.id) { $0.doc.append(added) }
        selectedId = added.id
    }

    private func finish(_ result: HoopsFinishResult) {
        let start = doc.startedAt.flatMap(API.parseDate)
        store.mutate(doc.id) { r in
            r.doc.finish(status: result.status)
            result.apply(to: &r.doc)
        }
        HoopsTally.clearAll(session: doc.id)
        restEnds = nil
        showFinish = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if let start {
            let end = Date()
            Task { await HealthSync.shared.saveWorkout(.basketball, start: start, end: end) }
        }
        store.scheduleSync(doc.id, delay: 0)
    }

    private func discard() {
        let id = doc.id
        Task {
            do {
                try await store.deleteEverywhere(id)
                HoopsTally.clearAll(session: id)
                dismiss()
            } catch {
                Toaster.shared.show(String(localized: "Couldn't delete while offline. Try again when you're connected."), error: true)
            }
        }
    }

    private func waitRest() async {
        guard let end = restEnds else { return }
        let d = end.timeIntervalSinceNow
        if d > 0 { try? await Task.sleep(for: .seconds(d)) }
        if Task.isCancelled || restEnds != end { return }
        restEnds = nil
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func waitWork() async {
        guard let end = workEnds else { return }
        let d = end.timeIntervalSinceNow
        if d > 0 { try? await Task.sleep(for: .seconds(d)) }
        if Task.isCancelled || workEnds != end { return }
        workEnds = nil
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        Toaster.shared.show(String(localized: "Time!"))
    }

    private func loadSlots() async {
        let keys = Array(Set(items.compactMap(\.slotKey))).sorted()
        guard !keys.isEmpty else { return }
        if let s = try? await API.shared.get("/api/hoops/slots?keys=\(keys.joined(separator: ","))&exclude=\(doc.id)", as: [String: HoopsSlotHistory].self) {
            slots = s
        }
    }
}

// MARK: - Finish / edit details

struct HoopsFinishResult {
    var status: String
    var rpe: Int?
    var fatigue: Int?
    var legFatigue: Int?
    var context: String?
    var contextNote: String
    var notes: String

    func apply(to d: inout HoopsSessionDoc) {
        d.rpe = rpe
        d.fatigue = fatigue
        d.legFatigue = legFatigue
        d.context = context
        d.contextNote = context == nil ? nil : (contextNote.trimmed.isEmpty ? nil : contextNote.trimmed)
        d.notes = notes.trimmed.isEmpty ? nil : notes.trimmed
    }
}

/// The end of a session: planned against done, the shots, how it started and how it felt. Nothing is forced:
/// an unfinished session is saved as partial.
struct HoopsFinishSheet: View {
    let doc: HoopsSessionDoc
    let elapsed: Int
    var submitLabel: String
    var onAddAnother: (() -> Void)? = nil
    var onFinish: (HoopsFinishResult) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var status = "Completed"
    @State private var rpe: Int?
    @State private var fatigue: Int?
    @State private var legFatigue: Int?
    @State private var context: String?
    @State private var contextNote = ""
    @State private var notes = ""
    @State private var prefilled = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        StatTile(value: Durations.clock(Double(elapsed)), label: String(localized: "Time"))
                        StatTile(value: "\(doc.makes)/\(doc.attempts)", label: String(localized: "Shots"))
                        StatTile(value: HoopsText.pct(doc.makes, doc.attempts), label: String(localized: "Accuracy"), tint: Theme.hoops)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                let drills = doc.items.count
                if drills > 0 {
                    Section {
                        let done = doc.items.filter { doc.isComplete($0) && !$0.isSkipped }.count
                        let skipped = doc.items.filter(\.isSkipped).count
                        let extra = doc.items.reduce(0) { $0 + doc.progress($1).extra }
                        Text(HoopsText.fmt(String(localized: "{done} of {total} drills done"), ["done": "\(done)", "total": "\(drills)"])).font(.headline)
                        if skipped > 0 || extra > 0 {
                            Text([skipped > 0 ? HoopsText.fmt(String(localized: "{n} skipped"), ["n": "\(skipped)"]) : nil,
                                  extra > 0 ? HoopsText.fmt(String(localized: "{n} extra sets"), ["n": "\(extra)"]) : nil].compactMap { $0 }.joined(separator: " · "))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(doc.sortedItems.filter(\.isShots)) { i in
                            let s = doc.setsOf(i.id)
                            let m = s.reduce(0) { $0 + $1.makes }
                            let a = s.reduce(0) { $0 + $1.attempts }
                            LabeledContent {
                                Text("\(m)/\(a) · \(HoopsText.pct(m, a))").monospacedDigit()
                            } label: {
                                Text(i.name).strikethrough(i.isSkipped)
                            }
                        }
                        if let onAddAnother {
                            Button { onAddAnother() } label: { Label("Add another drill", systemImage: "plus") }
                        }
                    }
                }
                if doc.items.contains(where: { HoopsConst.fullRecovery($0.intent) && doc.progress($0).extra > 0 }) {
                    Section { Text("You did more speed work than planned. Speed comes from fresh reps; extra volume mostly adds fatigue. Fine now and then.").font(.footnote) }
                }
                if doc.attempts > 0 && (["Fatigued", "PostAthletic", "PostStrength"].contains(context ?? "") || (legFatigue ?? 0) >= 4) {
                    Section { Text("These shots came after training or on tired legs. Compare them with other sessions like it, not with fresh ones.").font(.footnote) }
                }
                Section("Status") {
                    Picker("Status", selection: $status) {
                        Text("Completed").tag("Completed")
                        Text("Partially completed").tag("Partial")
                    }
                    .pickerStyle(.segmented)
                }
                Section("How did you start?") {
                    HoopsFlow(spacing: 6) {
                        ForEach(HoopsConst.contexts, id: \.self) { c in
                            HoopsChip(title: HoopsText.context(c), isOn: context == c) { context = context == c ? nil : c }
                        }
                    }
                    .padding(.vertical, 4)
                    if context == "Custom" {
                        TextField("Describe it", text: $contextNote).onChange(of: contextNote) { if contextNote.count > 200 { contextNote = String(contextNote.prefix(200)) } }
                    }
                }
                Section {
                    HoopsTapScale(label: "How hard was it? (session RPE)", count: 10, value: $rpe, hint: "1 = very easy · 10 = maximal effort")
                    HoopsTapScale(label: "Fatigue", count: 5, value: $fatigue, hint: "1 = fresh · 5 = exhausted")
                    HoopsTapScale(label: "Leg fatigue", count: 5, value: $legFatigue, hint: "1 = fresh legs · 5 = very heavy")
                }
                Section("Notes") {
                    TextField("How did it feel? What worked?", text: $notes, axis: .vertical).lineLimit(3...8)
                }
            }
            .navigationTitle("Finish session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(submitLabel) {
                        onFinish(HoopsFinishResult(status: status, rpe: rpe, fatigue: fatigue, legFatigue: legFatigue, context: context,
                                                   contextNote: contextNote, notes: String(notes.prefix(4000))))
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.hoops)
                }
            }
            .onAppear {
                // Prefill once per opening: a background sync replacing the session mustn't wipe what's being typed.
                guard !prefilled else { return }
                prefilled = true
                status = doc.status == "Partial" ? "Partial" : doc.status == "Completed" ? "Completed" : doc.suggestedStatus
                rpe = doc.rpe
                fatigue = doc.fatigue
                legFatigue = doc.legFatigue
                context = doc.context
                contextNote = doc.contextNote ?? ""
                notes = doc.notes ?? ""
            }
        }
    }
}

// MARK: - Sheets used by the session screens

struct HoopsAddExerciseSheet: View {
    var onDrill: (HoopsDrill) -> Void
    var onShooting: (() -> Void)? = nil
    var shotsOnly = false
    var title: LocalizedStringKey = "Add exercise"
    @Environment(\.dismiss) private var dismiss
    @State private var library = HoopsLibrary.shared
    @State private var query = ""

    private var drills: [HoopsDrill] {
        let q = query.trimmed.lowercased()
        return (library.drills ?? []).filter { (q.isEmpty || $0.name.lowercased().contains(q)) && (!shotsOnly || $0.measure == "Shots") }
    }

    var body: some View {
        NavigationStack {
            List {
                if let onShooting {
                    Section {
                        Button { onShooting(); dismiss() } label: { Label("Add shooting work", systemImage: "basketball") }
                    }
                }
                ForEach(HoopsConst.drillKinds, id: \.self) { kind in
                    let list = drills.filter { $0.kind == kind }
                    if !list.isEmpty {
                        Section(kind) {
                            ForEach(list) { d in
                                Button { onDrill(d); dismiss() } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(d.name).foregroundStyle(.primary)
                                        Text([HoopsText.category(d.category), d.measure == "Time" ? "\(d.defaultSets)×\(d.defaultSeconds ?? 60)s" : "\(d.defaultSets)×\(d.defaultTarget)"]
                                                .filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                if library.drills == nil { ProgressView().frame(maxWidth: .infinity) }
            }
            .searchable(text: $query, prompt: "Search drills")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { if library.drills == nil { await library.load() } }
        }
    }
}

struct HoopsSpotPicker: View {
    var selected: String?
    var onPick: (String?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Tap where this set was shot from.").font(.subheadline).foregroundStyle(.secondary)
                HoopsCourtView(selected: selected, picking: true) { z in onPick(z); dismiss() }
                Button("No spot") { onPick(nil); dismiss() }.buttonStyle(.glass)
                Spacer()
            }
            .padding()
            .navigationTitle("Spot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct HoopsSetEditor: View {
    let set: HoopsShootingSet
    var onSave: (Int, Int, String?) -> Void
    var onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var attempts = 10
    @State private var makes = 0
    @State private var zone: String?

    var body: some View {
        NavigationStack {
            Form {
                Stepper(value: $attempts, in: 1...200) { LabeledContent("Attempts", value: "\(attempts)") }
                Stepper(value: $makes, in: 0...max(0, attempts)) { LabeledContent("Makes", value: "\(makes)") }
                Picker("Spot", selection: $zone) {
                    Text("Not set").tag(String?.none)
                    ForEach(HoopsConst.zones, id: \.self) { z in Text(HoopsText.zone(z)).tag(String?.some(z)) }
                }
                Section {
                    Button("Delete set", role: .destructive) { onDelete(); dismiss() }
                }
            }
            .navigationTitle(HoopsText.fmt(String(localized: "Edit set {n}"), ["n": "\(set.setNumber)"]))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(attempts, min(makes, attempts), zone); dismiss() } }
            }
            .onAppear { attempts = set.attempts; makes = set.makes; zone = set.zone }
            .onChange(of: attempts) { if makes > attempts { makes = attempts } }
        }
    }
}

// MARK: - Review

/// A finished session: accuracy (or time), shot map, comparison with last time, every drill and set (editable),
/// notes, and delete.
struct HoopsSessionReviewView: View {
    let record: HoopsLocalRecord
    @Environment(\.dismiss) private var dismiss
    @State private var store = HoopsSessionStore.shared
    @State private var editingSet: HoopsShootingSet?
    @State private var editMeta = false
    @State private var confirmDelete = false
    @State private var comparison: HoopsComparison?

    private var doc: HoopsSessionDoc { record.doc }
    private var minutes: Int? { doc.actualMinutes ?? (doc.startedAt == nil ? nil : doc.elapsedSeconds() / 60) }
    private var byZone: [String: HoopsBucket] {
        var out: [String: HoopsBucket] = [:]
        for s in doc.sets {
            guard let z = s.zone else { continue }
            let b = out[z]
            out[z] = HoopsBucket(key: z, makes: (b?.makes ?? 0) + s.makes, attempts: (b?.attempts ?? 0) + s.attempts)
        }
        return out
    }
    private var isPractice: Bool { doc.kind == "TeamPractice" || doc.kind == "Game" }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    HoopsKindIcon(kind: doc.kind, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(doc.title).font(.title2.weight(.bold))
                        Text("\(HoopsDay.long(doc.localDate)) · \(HoopsText.status(doc.status))").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if doc.attempts > 0 {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading) {
                            Text("Accuracy").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            HoopsPct(makes: doc.makes, attempts: doc.attempts, big: true)
                        }
                        Spacer()
                        if let minutes, minutes > 0 {
                            VStack(alignment: .trailing) {
                                Text("Time").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Text("\(minutes) min").font(.title2.weight(.bold).monospacedDigit())
                            }
                        }
                    }
                } else if let minutes, minutes > 0 {
                    LabeledContent("Time") { Text("\(minutes) min").font(.title2.weight(.bold).monospacedDigit()) }
                }
                if record.sync == "error", let e = record.error {
                    ErrorBanner(text: HoopsText.fmt(String(localized: "The server didn't accept the last change: {error}. Everything is still saved on this phone."), ["error": e]))
                }
            }

            if !byZone.isEmpty {
                Section("Shot map") { HoopsCourtView(data: byZone).padding(.vertical, 4) }
            }

            if let c = comparison, let prevDate = c.previousDate {
                Section {
                    LabeledContent(HoopsText.fmt(String(localized: "vs {date}"), ["date": HoopsDay.dayMonth(prevDate)])) {
                        Text("\(HoopsText.pct(c.previousMakes ?? 0, c.previousAttempts ?? 0)) → \(HoopsText.pct(c.makes, c.attempts))").monospacedDigit()
                    }
                    if c.contextDiffers ?? false {
                        Text("The two sessions started differently (\(HoopsText.context(c.previousContext)) → \(HoopsText.context(c.context))), so compare with care.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(c.items, id: \.itemId) { i in
                        LabeledContent {
                            Text(compareText(i)).monospacedDigit()
                        } label: {
                            HStack(spacing: 4) {
                                Text(i.name)
                                if i.slotBest || (i.overallBest ?? false) { Image(systemName: "trophy.fill").foregroundStyle(.yellow) }
                            }
                        }
                    }
                } header: { Text("Compared with last time") }
            }

            if !doc.items.isEmpty {
                Section("Exercises") {
                    ForEach(doc.sortedItems) { item in
                        let sets = doc.setsOf(item.id)
                        let p = doc.progress(item)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.name).font(.headline).strikethrough(p.skipped)
                                Spacer()
                                Text(item.isShots ? shotsText(sets) : repText(p))
                                    .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                            }
                            ForEach(sets) { s in
                                Button { editingSet = s } label: {
                                    HStack {
                                        Text(s.extra ? String(localized: "Extra") : HoopsText.fmt(String(localized: "Set {n}"), ["n": "\(s.setNumber)"]))
                                            .font(.footnote).foregroundStyle(s.extra ? Theme.hoops : Color.secondary).frame(width: 56, alignment: .leading)
                                        Text([s.zone.map { HoopsText.zone($0) }, HoopsActiveSessionView.missText(s)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                        Spacer()
                                        Text("\(s.makes)/\(s.attempts)").font(.subheadline.weight(.semibold).monospacedDigit())
                                        Image(systemName: "pencil").font(.caption2).foregroundStyle(.tertiary)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if doc.kind == "Game",
               doc.gamePoints != nil || doc.gameRebounds != nil || doc.gameAssists != nil || doc.gameMinutes != nil || doc.gameFgAttempted != nil {
                Section("Game stats") {
                    if let p = doc.gamePoints { LabeledContent("Points", value: "\(p)") }
                    if let r = doc.gameRebounds { LabeledContent("Rebounds", value: "\(r)") }
                    if let a = doc.gameAssists { LabeledContent("Assists", value: "\(a)") }
                    if let m = doc.gameMinutes { LabeledContent("Minutes", value: "\(m)") }
                    if let made = doc.gameFgMade, let att = doc.gameFgAttempted, att > 0 {
                        LabeledContent("Field goals", value: "\(made)/\(att) · \(Int((Double(made) / Double(att) * 100).rounded()))%")
                    } else if let att = doc.gameFgAttempted {
                        LabeledContent("Field goals", value: "0/\(att)")
                    }
                }
            }

            Section {
                LabeledContent("RPE", value: Self.num(doc.rpe))
                LabeledContent("Fatigue", value: Self.num(doc.fatigue))
                if let c = doc.context {
                    LabeledContent("How did you start?", value: c == "Custom" ? (doc.contextNote ?? HoopsText.context(c)) : HoopsText.context(c))
                }
                if let l = doc.legFatigue { LabeledContent("Leg fatigue", value: "\(l)") }
                if let f = doc.focus { LabeledContent(doc.kind == "Game" ? "Development goal" : "Practice focus", value: f) }
                if let g = doc.gameFormat { LabeledContent("Format", value: g) }
                if doc.attended == false { Text("Missed").foregroundStyle(.secondary) }
                if let hr = doc.avgHeartRate { LabeledContent("Average bpm", value: "\(hr)") }
                if let hr = doc.maxHeartRate { LabeledContent("Max bpm", value: "\(hr)") }
                if let n = doc.notes { Text(n) } else { Text("No notes.").foregroundStyle(.secondary) }
                if let c = doc.coachFeedback { VStack(alignment: .leading) { Text("Coach feedback").font(.caption).foregroundStyle(.secondary); Text(c) } }
            } header: {
                HStack {
                    Text("Notes")
                    Spacer()
                    if isPractice {
                        NavigationLink("Edit") { HoopsPracticeView(prefill: HoopsPracticePrefill(kind: doc.kind, session: doc.id)) }
                            .font(.subheadline).textCase(nil)
                    } else {
                        Button("Edit") { editMeta = true }.font(.subheadline).textCase(nil)
                    }
                }
            }

            Section {
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete session", systemImage: "trash") }
            }
        }
        .navigationTitle(doc.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { HoopsSyncPill(record: record) } }
        .sheet(item: $editingSet) { set in
            HoopsSetEditor(set: set) { attempts, makes, z in
                store.mutate(doc.id) { r in
                    guard let i = r.doc.sets.firstIndex(where: { $0.id == set.id }) else { return }
                    r.doc.sets[i].attempts = max(1, attempts)
                    r.doc.sets[i].makes = min(makes, max(1, attempts))
                    r.doc.sets[i].zone = z
                    r.doc.sets[i].clientUpdatedAt = HoopsStamp.next()
                }
            } onDelete: {
                store.mutate(doc.id) { r in if let t = r.doc.removeSet(set.id) { r.tombSets.append(t) } }
                Toaster.shared.show(String(localized: "Set deleted"))
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $editMeta) {
            HoopsFinishSheet(doc: doc, elapsed: (doc.actualMinutes ?? 0) * 60 > 0 ? (doc.actualMinutes ?? 0) * 60 : doc.elapsedSeconds(),
                             submitLabel: String(localized: "Save")) { result in
                store.mutate(doc.id) { r in
                    r.doc.status = result.status
                    result.apply(to: &r.doc)
                }
            }
        }
        .confirmationDialog("This removes the session and its shots from your history.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete session", role: .destructive) {
                Task {
                    do {
                        try await store.deleteEverywhere(doc.id)
                        Refresh.shared.bump()
                        dismiss()
                    } catch {
                        Toaster.shared.show(String(localized: "Couldn't delete while offline. Try again when you're connected."), error: true)
                    }
                }
            }
        }
        .task(id: "\(record.sync)-\(doc.status)") {
            guard doc.templateId != nil, record.sync == "synced", doc.status == "Completed" || doc.status == "Partial", comparison == nil else { return }
            comparison = try? await API.shared.get("/api/hoops/sessions/\(doc.id)/comparison", as: HoopsComparison.self)
        }
    }

    static func num(_ v: Int?) -> String { v.map { String($0) } ?? "–" }

    private func shotsText(_ sets: [HoopsShootingSet]) -> String {
        let m = sets.reduce(0) { $0 + $1.makes }
        let a = sets.reduce(0) { $0 + $1.attempts }
        return "\(m)/\(a) · \(HoopsText.pct(m, a))"
    }

    private func compareText(_ i: HoopsItemComparison) -> String {
        if i.measure == "Shots" {
            let before = i.beforeAttempts.map { "\(i.beforeMakes ?? 0)/\($0)" } ?? "–"
            return "\(before) → \(i.makes)/\(i.attempts)"
        }
        return "\(Self.num(i.beforeSets)) → \(i.sets)"
    }

    private func repText(_ p: HoopsItemProgress) -> String {
        if p.skipped { return String(localized: "Skipped") }
        if p.extra > 0 && p.done >= p.planned { return HoopsText.fmt(String(localized: "{planned} planned + {extra} extra"), ["planned": "\(p.planned)", "extra": "\(p.extra)"]) }
        return HoopsText.fmt(String(localized: "{done} of {total} sets done"), ["done": "\(p.done)", "total": "\(p.planned)"])
    }
}
