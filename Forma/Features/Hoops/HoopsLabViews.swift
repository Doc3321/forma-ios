import SwiftUI
import UIKit

// Shooting Lab (web: /hoops/lab, /hoops/lab/[id], /hoops/lab/[id]/edit, /hoops/lab/new) and the drill library.

private let libraryOrder = ["Shooting", "Skills", "Athletic", "Finishing", "Defense", "Recovery"]

/// The library section a workout belongs in: its category, else what its kind suggests.
private func sectionOf(_ t: HoopsTemplate) -> String {
    switch t.category ?? "" {
    case "Shooting": return "Shooting"
    case "Finishing": return "Finishing"
    case "Athletic": return "Athletic"
    case "Defense": return "Defense"
    case "Recovery": return "Recovery"
    case "Skills", "BallHandling", "Footwork", "Mixed", "Custom": return "Skills"
    default:
        return t.kind == "Shooting" || t.kind == "Assessment" ? "Shooting" : t.kind == "Athletic" ? "Athletic" : t.kind == "Recovery" ? "Recovery" : "Skills"
    }
}

struct HoopsLabView: View {
    var startOnDrills = false
    @State private var tab = "workouts"
    @State private var library = HoopsLibrary.shared
    @State private var route: HoopsSessionRoute?
    @State private var drillSheet: HoopsDrillSheetTarget?
    @State private var historyFor: HoopsDrill?
    @State private var query = ""
    @State private var didSetTab = false

    private var templates: [HoopsTemplate] { library.templates ?? [] }

    var body: some View {
        List {
            Picker("Shooting Lab", selection: $tab) {
                Text("Workouts").tag("workouts")
                Text("Drills").tag("drills")
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            if tab == "workouts" { workouts } else { drills }
        }
        .navigationTitle("Shooting Lab")
        .searchable(text: $query, prompt: Text(tab == "drills" ? "Search drills" : "Search workouts"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if tab == "drills" {
                    Button { drillSheet = HoopsDrillSheetTarget(drill: nil) } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New drill")
                } else {
                    NavigationLink { HoopsWorkoutEditorView(template: nil) } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New workout")
                }
            }
        }
        .hoopsSessionDestination($route)
        .navigationDestination(item: $historyFor) { d in HoopsDrillHistoryView(drillId: d.id, name: d.name) }
        .sheet(item: $drillSheet) { t in HoopsDrillSheet(drill: t.drill) }
        .live(every: 120) { await library.load() }
        .onAppear {
            if !didSetTab { didSetTab = true; if startOnDrills { tab = "drills" } }
        }
    }

    private func matches(_ name: String) -> Bool {
        let q = query.trimmed.lowercased()
        return q.isEmpty || name.lowercased().contains(q)
    }

    @ViewBuilder
    private var workouts: some View {
        if library.templates == nil {
            if let e = library.error { ErrorBanner(text: e) } else { ProgressView().frame(maxWidth: .infinity) }
        } else {
            let visible = templates.filter { matches($0.name) }
            let favs = visible.filter(\.favorite)
            let recent = Array(visible.filter { !$0.favorite && $0.lastDoneOn != nil }.sorted { ($0.lastDoneOn ?? "") > ($1.lastDoneOn ?? "") }.prefix(3))
            if !(favs + recent).isEmpty {
                Section("Quick start") { ForEach(favs + recent) { row($0) } }
            }
            Section("My workouts") {
                let mine = visible.filter(\.isCustom)
                ForEach(mine) { row($0) }
                if mine.isEmpty { Text("Copy a library workout or build your own.").foregroundStyle(.secondary) }
                NavigationLink { HoopsWorkoutEditorView(template: nil) } label: { Label("New workout", systemImage: "plus") }
                NavigationLink { HoopsImportView() } label: { Label("Import", systemImage: "square.and.arrow.down") }
            }
            let levels = visible.filter { $0.level != nil && !$0.isCustom }.sorted { ($0.level ?? 0) < ($1.level ?? 0) }
            if !levels.isEmpty {
                Section {
                    ForEach(levels) { row($0) }
                } header: {
                    Text("Shooting fundamentals")
                } footer: {
                    Text("Four levels from form shooting to threes on the move. Move up when your form holds for whole sessions; the app never moves you up on its own, and one good day isn't a reason to.")
                }
            }
            let lib = visible.filter { !$0.isCustom && $0.level == nil }
            ForEach(libraryOrder, id: \.self) { section in
                let list = lib.filter { sectionOf($0) == section }
                if !list.isEmpty {
                    Section(HoopsText.hoopsCategory(section)) { ForEach(list) { row($0) } }
                }
            }
        }
    }

    private func row(_ t: HoopsTemplate) -> some View {
        HStack(spacing: 12) {
            NavigationLink { HoopsWorkoutPreview(templateId: t.id) } label: {
                HStack(spacing: 12) {
                    if let level = t.level, !t.isCustom {
                        Text("\(level)").font(.headline.monospacedDigit()).foregroundStyle(Theme.hoops)
                            .frame(width: 36, height: 36).background(Theme.hoops.opacity(0.14), in: .circle)
                    } else {
                        HoopsKindIcon(kind: t.kind)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if t.favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.hoops) }
                            Text(t.name).font(.body.weight(.semibold)).lineLimit(1)
                        }
                        Text(meta(t)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            Button { route = HoopsSessionRoute(id: HoopsStarter.start(t)) } label: {
                Image(systemName: "play.fill").foregroundStyle(Theme.hoops).frame(width: 40, height: 40)
                    .background(Theme.hoops.opacity(0.14), in: .circle)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Start \(t.name)")
        }
        .swipeActions(edge: .leading) {
            Button { favorite(t) } label: { Label(t.favorite ? "Unfavorite" : "Favorite", systemImage: t.favorite ? "star.slash" : "star") }
                .tint(Theme.hoops)
        }
    }

    private func meta(_ t: HoopsTemplate) -> String {
        let shots = t.plannedShots
        let parts: [String?] = [
            "\(t.minutes) \(String(localized: "min"))",
            shots > 0 ? HoopsText.fmt(String(localized: "{n} shots"), ["n": "\(shots)"]) : HoopsText.fmt(String(localized: "{n} exercises"), ["n": "\(t.items.count)"]),
            t.lastDoneOn.map { HoopsText.fmt(String(localized: "Last {date}"), ["date": HoopsDay.dayMonth($0)]) },
        ]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private func favorite(_ t: HoopsTemplate) {
        Task {
            await Toaster.shared.run(nil) {
                if t.favorite { try await API.shared.delete("/api/hoops/templates/\(t.id)/favorite") }
                else { try await API.shared.put("/api/hoops/templates/\(t.id)/favorite", EmptyBody()) }
                await library.load()
            }
        }
    }

    @ViewBuilder
    private var drills: some View {
        let list = (library.drills ?? []).filter { matches($0.name) }
        if library.drills == nil {
            ProgressView().frame(maxWidth: .infinity)
        } else if list.isEmpty {
            ContentUnavailableView.search
        }
        ForEach(HoopsConst.drillKinds, id: \.self) { kind in
            let group = list.filter { $0.kind == kind }
            if !group.isEmpty {
                Section(kind) {
                    ForEach(group) { d in
                        Button { drillSheet = HoopsDrillSheetTarget(drill: d) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(d.name).foregroundStyle(.primary)
                                    if d.isCustom { Text("· My drill").foregroundStyle(.secondary) }
                                }
                                Text([HoopsText.category(d.category), d.measure == "Time" ? "\(d.defaultSets)×\(d.defaultSeconds ?? 60)s" : "\(d.defaultSets)×\(d.defaultTarget)"]
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button { historyFor = d } label: { Label("History", systemImage: "clock.arrow.circlepath") }.tint(Theme.run)
                        }
                        .contextMenu {
                            Button { historyFor = d } label: { Label("Drill history", systemImage: "clock.arrow.circlepath") }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Workout preview

/// Everything about a workout before it starts: length, focus, equipment and every drill in order with its
/// prescription. Starting is a separate, explicit tap; editing (or copying a library workout to edit) is one tap away.
struct HoopsWorkoutPreview: View {
    let templateId: String
    @Environment(\.dismiss) private var dismiss
    @State private var library = HoopsLibrary.shared
    @State private var route: HoopsSessionRoute?
    @State private var editTarget: HoopsTemplate?
    @State private var planning = false
    @State private var confirmRemove = false
    @State private var busy = false

    private var template: HoopsTemplate? { library.template(templateId) }

    var body: some View {
        Group {
            if let t = template {
                content(t)
            } else if library.templates != nil {
                ContentUnavailableView("This workout isn't available anymore.", systemImage: "basketball")
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .hoopsSessionDestination($route)
        .navigationDestination(item: $editTarget) { t in HoopsWorkoutEditorView(template: t) }
        .task { if library.template(templateId) == nil { await library.load() } }
    }

    private func content(_ t: HoopsTemplate) -> some View {
        List {
            Section {
                HStack(spacing: 12) {
                    HoopsKindIcon(kind: t.kind, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HoopsText.kind(t.kind)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.hoops)
                        Text(t.name).font(.title2.weight(.bold))
                    }
                }
                HStack {
                    stat("clock", HoopsText.fmt(String(localized: "About {n} min"), ["n": "\(t.minutes)"]), t.plannedMinutes != nil ? String(localized: "Planned minutes") : String(localized: "Estimated"))
                    stat("list.number", HoopsText.fmt(String(localized: "{n} drills"), ["n": "\(t.items.count)"]), String(localized: "Drills in order"))
                    stat("target", t.plannedShots > 0 ? HoopsText.fmt(String(localized: "{n} shots"), ["n": "\(t.plannedShots)"]) : "–", String(localized: "Shots"))
                }
                if let d = t.description, !d.isEmpty { Text(d).foregroundStyle(.secondary) }
                if HoopsConst.fullRecovery(t.intent) {
                    Label {
                        VStack(alignment: .leading) {
                            Text("Full recovery — quality over fatigue").font(.subheadline.weight(.semibold))
                            Text("Speed comes from fresh reps. Rest fully and stop the set when you slow down.").font(.footnote).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "bolt.fill").foregroundStyle(Theme.hoops) }
                }
                let focus = Array(Set(t.items.compactMap(\.category).map { HoopsText.category($0) })).sorted()
                if t.intent != nil || !focus.isEmpty { tags("Focus", (t.intent.map { [$0] } ?? []) + focus) }
                let cat = [t.category.map { HoopsText.hoopsCategory($0) }, t.intensity].compactMap { $0 }
                if !cat.isEmpty { tags("Category", cat) }
                if let eq = t.equipment, !eq.isEmpty, t.isCustom { tags("Equipment", eq) }
            }

            Section {
                ForEach(Array(t.items.enumerated()), id: \.element.id) { index, item in
                    if let s = item.section, index == 0 || t.items[index - 1].section != s {
                        Text(s).font(.footnote.weight(.bold)).foregroundStyle(Theme.hoops)
                    }
                    itemRow(index, item, t)
                }
            } header: { Text("Drills in order") } footer: {
                if t.plannedShots > 0 { Text("Shots are logged per set: attempts and makes, never shot by shot.") }
            }

            if let n = t.notes, !n.isEmpty { Section("Notes") { Text(n) } }

            Section("Workout") {
                if t.isCustom {
                    Button { editTarget = t } label: { Label("Edit", systemImage: "pencil") }
                } else {
                    Button { copy(t, edit: true) } label: { Label("Copy & edit", systemImage: "pencil") }
                }
                Button { planning = true } label: { Label("Plan on a date", systemImage: "calendar.badge.plus") }
                Button { copy(t, edit: false) } label: { Label(t.isCustom ? "Duplicate" : "Save to my workouts", systemImage: "doc.on.doc") }
                Button { export(t) } label: { Label("Export code", systemImage: "doc.on.clipboard") }
                if t.isCustom {
                    Button(role: .destructive) { confirmRemove = true } label: { Label("Delete workout", systemImage: "trash") }
                }
            }
            .disabled(busy)
        }
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) {
            Button { route = HoopsSessionRoute(id: HoopsStarter.start(t)) } label: {
                Label("Start workout", systemImage: "play.fill").font(.title3.weight(.bold)).frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.hoops)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { favorite(t) } label: { Image(systemName: t.favorite ? "star.fill" : "star") }
                    .accessibilityLabel(t.favorite ? "Remove from favorites" : "Add to favorites")
            }
        }
        .sheet(isPresented: $planning) { HoopsScheduleSheet(template: t).presentationDetents([.medium]) }
        .confirmationDialog(HoopsText.fmt(String(localized: "Delete “{name}”? Sessions you logged with it stay in your history."), ["name": t.name]),
                            isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) { remove(t) }
        }
    }

    private func stat(_ symbol: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.footnote).foregroundStyle(Theme.hoops)
            Text(value).font(.subheadline.weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func tags(_ title: LocalizedStringKey, _ items: [String]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).frame(width: 76, alignment: .leading)
            HoopsFlow(spacing: 6) {
                ForEach(items, id: \.self) { x in
                    Text(x).font(.footnote.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color(.tertiarySystemFill), in: .capsule)
                }
            }
        }
    }

    private func itemRow(_ index: Int, _ item: HoopsTemplateItem, _ t: HoopsTemplate) -> some View {
        let parts: [String?] = [
            item.measure == "Time" ? "\(item.sets) × \(item.seconds ?? 60)s"
                : "\(item.sets) × \(item.target) \(item.measure == "Shots" ? String(localized: "shots") : String(localized: "reps"))",
            item.distanceMeters.map { "\($0) m" },
            item.makesTarget.map { HoopsText.fmt(String(localized: "Makes goal: {n}/{t}"), ["n": "\($0)", "t": "\(item.target)"]) },
            item.targetPercent.map { HoopsText.fmt(String(localized: "aim {n}%"), ["n": "\($0)"]) },
            item.side.map { HoopsText.side($0) },
            HoopsText.rest(item.repRestSeconds, item.repRestMaxSeconds).map { HoopsText.fmt(String(localized: "{rest} between reps"), ["rest": $0]) },
            HoopsText.rest(item.restSeconds, item.restMaxSeconds).map { HoopsText.fmt(String(localized: "{rest} between sets"), ["rest": $0]) },
        ]
        let zones = (item.setZones ?? []).isEmpty ? (item.zone.map { [$0] } ?? []) : Array(NSOrderedSet(array: item.setZones ?? []).compactMap { $0 as? String })
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(index + 1)").font(.headline.monospacedDigit()).foregroundStyle(.secondary)
                Text(item.drillName).font(.headline)
            }
            Text(parts.compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.primary.opacity(0.8))
            if let labels = item.setLabels, !labels.isEmpty { Text(labels.filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary) }
            if !zones.isEmpty { Text(zones.map { HoopsText.zone($0) }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary) }
            if let i = item.intent, i != t.intent { StatusPill(text: i) }
            if let c = item.customCues, !c.isEmpty { Text(c).font(.footnote.weight(.semibold)).foregroundStyle(Theme.hoops) }
            if let ins = item.instructions, !ins.isEmpty { Text(ins).font(.footnote).foregroundStyle(.secondary).lineLimit(3) }
            if let n = item.notes, !n.isEmpty { Text(n).font(.footnote).italic() }
        }
        .padding(.vertical, 2)
    }

    private func favorite(_ t: HoopsTemplate) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            await Toaster.shared.run(nil) {
                if t.favorite { try await API.shared.delete("/api/hoops/templates/\(t.id)/favorite") }
                else { try await API.shared.put("/api/hoops/templates/\(t.id)/favorite", EmptyBody()) }
                await library.load()
            }
        }
    }

    private func copy(_ t: HoopsTemplate, edit: Bool) {
        busy = true
        Task {
            defer { busy = false }
            do {
                struct ReqBody: Encodable { let name: String? }
                let created = try await API.shared.post("/api/hoops/templates/\(t.id)/copy", ReqBody(name: nil), as: HoopsTemplate.self)
                await library.load()
                Toaster.shared.show(edit ? String(localized: "Copied to your workouts") : String(localized: "Copy saved to your workouts"))
                if edit { editTarget = created }
                Refresh.shared.bump()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    private func export(_ t: HoopsTemplate) {
        Task {
            do {
                let data = try await API.shared.send(API.shared.request("GET", "/api/training/export?hoopsTemplates=\(t.id)"))
                var text = String(decoding: data, as: UTF8.self)
                if let obj = try? JSONSerialization.jsonObject(with: data),
                   let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
                    text = String(decoding: pretty, as: UTF8.self)
                }
                UIPasteboard.general.string = text
                Toaster.shared.show(String(localized: "Workout code copied"))
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    private func remove(_ t: HoopsTemplate) {
        Task {
            do {
                try await API.shared.delete("/api/hoops/templates/\(t.id)")
                await library.load()
                Toaster.shared.show(String(localized: "Workout deleted"))
                Refresh.shared.bump()
                dismiss()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }
}

// MARK: - Plan a workout on a date

struct HoopsScheduleSheet: View {
    let template: HoopsTemplate
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var weeks = 1
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(template.name).font(.headline)
                    DatePicker("Date", selection: $date, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                    Picker("Repeat", selection: $weeks) {
                        Text("Once").tag(1)
                        Text("4 weeks").tag(4)
                        Text("8 weeks").tag(8)
                        Text("12 weeks").tag(12)
                    }
                } footer: {
                    Text("It goes into your training planner: move, skip or tick it off there like any session.")
                }
            }
            .navigationTitle("Plan this workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Plan") { submit() }.disabled(busy)
                }
            }
        }
    }

    private func submit() {
        busy = true
        Task {
            defer { busy = false }
            struct ReqBody: Encodable { let date: String; let weekly: Bool }
            let day = DateOnly.string(date)
            do {
                try await API.shared.post("/api/hoops/templates/\(template.id)/schedule\(weeks > 1 ? "?weeks=\(weeks)" : "")", ReqBody(date: day, weekly: weeks > 1))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Toaster.shared.show(HoopsText.fmt(String(localized: "Planned for {date}"), ["date": HoopsDay.long(day)]))
                Refresh.shared.bump()
                dismiss()
            } catch let e as APIError where e.status == 409 {
                Toaster.shared.show(String(localized: "Already planned that day. Move that session instead of adding it again."), error: true)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }
}

// MARK: - Workout editor

struct HoopsEditorItem: Identifiable, Hashable {
    var id = clientId()
    var drillId: String
    var name: String
    var measure: String
    var drillKind: String?
    var sets: Int
    var target: Int
    var makesTarget: Int?
    var seconds: Int?
    var restSeconds: Int?
    var zone: String?
    var setZones: [String] = []
    var notes: String?
    var restMaxSeconds: Int?
    var repRestSeconds: Int?
    var repRestMaxSeconds: Int?
    var distanceMeters: Int?
    var side: String?
    var targetPercent: Int?
    var cues: String?
    var intent: String?
    var slotKey: String?
    var section: String?
    var setLabels: [String]?

    init(drill d: HoopsDrill) {
        drillId = d.id; name = d.name; measure = d.measure; drillKind = d.kind; sets = d.defaultSets; target = d.defaultTarget
        seconds = d.defaultSeconds; restSeconds = d.defaultRestSeconds; zone = d.zone
    }

    init(item i: HoopsTemplateItem, workoutIntent: String?) {
        id = i.id; drillId = i.drillId; name = i.drillName; measure = i.measure; drillKind = i.drillKind; sets = i.sets; target = i.target
        makesTarget = i.makesTarget; seconds = i.seconds; restSeconds = i.restSeconds; zone = i.zone; setZones = i.setZones ?? []; notes = i.notes
        restMaxSeconds = i.restMaxSeconds; repRestSeconds = i.repRestSeconds; repRestMaxSeconds = i.repRestMaxSeconds
        distanceMeters = i.distanceMeters; side = i.side; targetPercent = i.targetPercent; cues = i.customCues
        // Only the drill's own intent is kept per drill; the workout's applies to the rest.
        intent = i.intent != nil && i.intent != workoutIntent ? i.intent : nil
        slotKey = i.slotKey; section = i.section; setLabels = i.setLabels
    }

    var input: HoopsTemplateItemInput {
        let shots = measure == "Shots"
        return HoopsTemplateItemInput(
            drillId: drillId, sets: sets, target: target, makesTarget: shots && (makesTarget ?? 0) > 0 ? min(makesTarget ?? 0, target) : nil,
            seconds: seconds, restSeconds: restSeconds, zone: zone, setZones: Array(setZones.prefix(sets)), notes: notes?.trimmed.isEmpty == false ? notes : nil,
            restMaxSeconds: (restMaxSeconds ?? 0) > (restSeconds ?? 0) ? restMaxSeconds : nil,
            repRestSeconds: shots ? nil : repRestSeconds,
            repRestMaxSeconds: !shots && (repRestMaxSeconds ?? 0) > (repRestSeconds ?? 0) ? repRestMaxSeconds : nil,
            distanceMeters: shots ? nil : distanceMeters, side: side, targetPercent: shots ? targetPercent : nil,
            cues: cues?.trimmed.isEmpty == false ? cues : nil, intent: intent, slotKey: slotKey,
            section: section?.trimmed.isEmpty == false ? section?.trimmed : nil,
            setLabels: setLabels.map { Array($0.prefix(sets)) })
    }
}

/// Create or edit an own workout: name, category, intent, and drills (added, replaced, duplicated, removed,
/// reordered) with sets, shots/reps/time, makes goal and rest. Saving returns; nothing starts from here.
struct HoopsWorkoutEditorView: View {
    let template: HoopsTemplate?
    @Environment(\.dismiss) private var dismiss
    @State private var library = HoopsLibrary.shared
    @State private var name = ""
    @State private var category: String?
    @State private var intensity: String?
    @State private var intent: String?
    @State private var equipment = ""
    @State private var notes = ""
    @State private var minutes: Int?
    @State private var description = ""
    @State private var items: [HoopsEditorItem] = []
    @State private var loaded = false
    @State private var dirty = false
    @State private var picking: HoopsPickTarget?
    @State private var editing: HoopsEditorRef?
    @State private var confirmLeave = false
    @State private var saving = false

    var body: some View {
        Form {
            if template == nil {
                Section {
                    NavigationLink { HoopsImportView() } label: { Label("Import a code instead", systemImage: "square.and.arrow.down") }
                }
            }
            Section {
                TextField("Name", text: $name)
                TextField("Description", text: $description, axis: .vertical).lineLimit(2...5)
                HStack {
                    Text("Planned minutes")
                    Spacer()
                    TextField("–", value: $minutes, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 80)
                }
                Picker("Intensity", selection: $intensity) {
                    Text("–").tag(String?.none)
                    ForEach(HoopsConst.intensities, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
            Section("Category") {
                HoopsFlow(spacing: 6) {
                    ForEach(HoopsConst.hoopsCategories, id: \.self) { c in
                        HoopsChip(title: HoopsText.hoopsCategory(c), isOn: category == c) { category = category == c ? nil : c }
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                HoopsFlow(spacing: 6) {
                    ForEach(HoopsConst.intents, id: \.self) { i in
                        HoopsChip(title: i, isOn: intent == i) { intent = intent == i ? nil : i }
                    }
                }
                .padding(.vertical, 4)
            } header: { Text("Training intent") } footer: {
                if HoopsConst.fullRecovery(intent) { Text("Full recovery — quality over fatigue. Speed comes from fresh reps.") }
            }
            Section {
                TextField("Equipment (cones, ball, rebounder)", text: $equipment)
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...6)
            }

            Section {
                ForEach(items) { item in
                    Button { editing = HoopsEditorRef(id: item.id) } label: { itemRow(item) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { picking = HoopsPickTarget(replace: item.id) } label: { Label("Replace drill", systemImage: "arrow.triangle.2.circlepath") }
                            Button { duplicate(item) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) { items.removeAll { $0.id == item.id } } label: { Label("Remove", systemImage: "trash") }
                        }
                }
                .onDelete { items.remove(atOffsets: $0) }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                Button { picking = HoopsPickTarget(replace: nil) } label: { Label("Add drill", systemImage: "plus") }
            } header: {
                HStack { Text("Drills"); Spacer(); EditButton().font(.footnote).textCase(nil) }
            } footer: {
                Text("Tap a drill to set its sets, targets, spots and rest. Long-press to replace or duplicate.")
            }

            if let t = template {
                Section {
                    Button("Delete workout", role: .destructive) { remove(t) }
                }
            }
        }
        .navigationTitle(template == nil ? "New workout" : "Edit workout")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(dirty)
        .toolbar {
            if dirty {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { confirmLeave = true } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .buttonStyle(.glassProminent).tint(Theme.hoops)
                    .disabled(saving || name.trimmed.isEmpty || items.isEmpty)
            }
        }
        .confirmationDialog("You have unsaved changes. Leave without saving?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
        }
        .sheet(item: $picking) { target in
            HoopsAddExerciseSheet(onDrill: { d in pick(d, replace: target.replace) }, title: target.replace == nil ? "Add drill" : "Replace drill")
        }
        .sheet(item: $editing) { ref in
            if let i = items.firstIndex(where: { $0.id == ref.id }) {
                HoopsItemEditorSheet(item: $items[i])
            }
        }
        .onAppear(perform: seed)
        .onChange(of: name) { markDirty() }
        .onChange(of: category) { markDirty() }
        .onChange(of: intensity) { markDirty() }
        .onChange(of: intent) { markDirty() }
        .onChange(of: equipment) { markDirty() }
        .onChange(of: notes) { markDirty() }
        .onChange(of: minutes) { markDirty() }
        .onChange(of: description) { markDirty() }
        .onChange(of: items) { markDirty() }
        .task { if library.drills == nil { await library.load() } }
    }

    private func markDirty() { if loaded { dirty = true } }

    private func seed() {
        guard !loaded else { return }
        if let t = template {
            name = t.name; category = t.category; intensity = t.intensity; intent = t.intent
            equipment = (t.equipment ?? []).joined(separator: ", "); notes = t.notes ?? ""; minutes = t.plannedMinutes
            description = t.description ?? ""
            items = t.items.map { HoopsEditorItem(item: $0, workoutIntent: t.intent) }
        }
        // Let the seeding onChange calls pass before edits count as changes.
        DispatchQueue.main.async { loaded = true }
    }

    private func itemRow(_ item: HoopsEditorItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let s = item.section, !s.isEmpty { Text(s).font(.caption.weight(.bold)).foregroundStyle(Theme.hoops) }
            Text(item.name).font(.headline)
            let parts: [String?] = [
                item.measure == "Time" ? "\(item.sets) × \(item.seconds ?? 60)s" : "\(item.sets) × \(item.target)",
                item.measure == "Shots" ? item.makesTarget.map { HoopsText.fmt(String(localized: "{n} makes"), ["n": "\($0)"]) } : nil,
                item.restSeconds.map { HoopsText.fmt(String(localized: "{n}s rest"), ["n": "\($0)"]) },
                item.setZones.isEmpty ? item.zone.map { HoopsText.zone($0) } : item.setZones.prefix(item.sets).map { HoopsText.zone($0) }.joined(separator: " · "),
            ]
            Text(parts.compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }

    private func pick(_ d: HoopsDrill, replace: String?) {
        if let replace, let i = items.firstIndex(where: { $0.id == replace }) {
            // A replaced drill keeps its slot (and so its history), the new drill's defaults otherwise.
            var next = HoopsEditorItem(drill: d)
            next.id = items[i].id
            next.slotKey = items[i].slotKey
            next.section = items[i].section
            items[i] = next
        } else {
            items.append(HoopsEditorItem(drill: d))
        }
    }

    private func duplicate(_ item: HoopsEditorItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        var copy = item
        copy.id = clientId()
        copy.slotKey = nil
        items.insert(copy, at: i + 1)
    }

    /// How Hoops logs it follows from what it is: mostly shots → shooting, mostly court movement → athletic, else skills.
    private func kindFor() -> String {
        if template?.kind == "Assessment" { return "Assessment" }
        if category == "Athletic" { return "Athletic" }
        if category == "Shooting" || category == "Finishing" { return "Shooting" }
        let shots = items.filter { $0.measure == "Shots" }.count
        let athletic = items.filter { $0.drillKind == "Athletic" || $0.drillKind == "Conditioning" }.count
        if shots > 0 && shots * 2 >= items.count { return "Shooting" }
        if athletic > 0 && athletic * 2 >= items.count { return "Athletic" }
        return "Skills"
    }

    private func save() {
        guard !items.isEmpty else { Toaster.shared.show(String(localized: "Add at least one drill."), error: true); return }
        saving = true
        let body = HoopsTemplateInput(
            name: name.trimmed, kind: kindFor(), description: description.trimmed.isEmpty ? nil : String(description.trimmed.prefix(1000)),
            plannedMinutes: minutes.flatMap { $0 > 0 ? min(600, $0) : nil }, category: category, intensity: intensity, intent: intent,
            equipment: Array(equipment.split(whereSeparator: { $0 == "," || $0 == ";" }).map { String($0).trimmed }.filter { !$0.isEmpty }.prefix(12)),
            notes: notes.trimmed.isEmpty ? nil : String(notes.trimmed.prefix(2000)), context: template?.context, items: items.map(\.input))
        Task {
            defer { saving = false }
            do {
                if let t = template {
                    _ = try await API.shared.put("/api/hoops/templates/\(t.id)", body, as: HoopsTemplate.self)
                } else {
                    _ = try await API.shared.post("/api/hoops/templates", body, as: HoopsTemplate.self)
                }
                await library.load()
                Toaster.shared.show(String(localized: "Workout saved"))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Refresh.shared.bump()
                dirty = false
                dismiss()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    private func remove(_ t: HoopsTemplate) {
        Task {
            await Toaster.shared.run(String(localized: "Workout deleted")) {
                try await API.shared.delete("/api/hoops/templates/\(t.id)")
                await library.load()
            }
            dismiss()
        }
    }
}

struct HoopsPickTarget: Identifiable, Hashable {
    let id = UUID()
    let replace: String?
}

struct HoopsEditorRef: Identifiable, Hashable {
    let id: String
}

/// One drill of a workout: sets, shots/reps/time, makes goal, rest, spots and the finer options.
struct HoopsItemEditorSheet: View {
    @Binding var item: HoopsEditorItem
    @Environment(\.dismiss) private var dismiss
    @State private var perSet = false

    private var shots: Bool { item.measure == "Shots" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $item.sets, in: 1...20) { LabeledContent("Sets", value: "\(item.sets)") }
                    if item.measure == "Time" {
                        Stepper(value: Binding(get: { item.seconds ?? 60 }, set: { item.seconds = $0 }), in: 5...3600, step: 5) {
                            LabeledContent("Seconds per set", value: "\(item.seconds ?? 60)")
                        }
                    } else {
                        Stepper(value: Binding(get: { item.target }, set: { item.target = $0; if let m = item.makesTarget { item.makesTarget = min(m, $0) } }), in: 1...100) {
                            LabeledContent(shots ? "Shots per set" : "Reps per set", value: "\(item.target)")
                        }
                    }
                    if shots {
                        Stepper(value: Binding(get: { item.makesTarget ?? 0 }, set: { item.makesTarget = $0 > 0 ? min($0, item.target) : nil }), in: 0...item.target) {
                            LabeledContent("Makes goal", value: item.makesTarget.map { "\($0)" } ?? "–")
                        }
                    }
                    Stepper(value: Binding(get: { item.restSeconds ?? 0 }, set: { item.restSeconds = $0 > 0 ? $0 : nil }), in: 0...600, step: 15) {
                        LabeledContent("Rest (s)", value: item.restSeconds.map { "\($0)" } ?? "–")
                    }
                } header: { Text(item.name) }

                if shots {
                    Section("Spot") {
                        Toggle("Spots per set", isOn: $perSet)
                        if perSet {
                            ForEach(0..<item.sets, id: \.self) { n in
                                Picker(HoopsText.fmt(String(localized: "Set {n}"), ["n": "\(n + 1)"]), selection: setZone(n)) {
                                    Text("Same spot").tag(String?.none)
                                    ForEach(HoopsConst.zones, id: \.self) { Text(HoopsText.zone($0)).tag(String?.some($0)) }
                                }
                            }
                        } else {
                            Picker("Default spot", selection: $item.zone) {
                                Text("Not set").tag(String?.none)
                                ForEach(HoopsConst.zones, id: \.self) { Text(HoopsText.zone($0)).tag(String?.some($0)) }
                            }
                        }
                    }
                }

                Section {
                    TextField("Notes for this drill", text: text(\.notes), axis: .vertical)
                    TextField("Section (e.g. Mechanics)", text: text(\.section))
                }

                Section("More options") {
                    Stepper(value: Binding(get: { item.restMaxSeconds ?? 0 }, set: { item.restMaxSeconds = $0 > 0 ? $0 : nil }), in: 0...600, step: 15) {
                        LabeledContent("Rest up to (s)", value: item.restMaxSeconds.map { "\($0)" } ?? "–")
                    }
                    if !shots {
                        Stepper(value: Binding(get: { item.repRestSeconds ?? 0 }, set: { item.repRestSeconds = $0 > 0 ? $0 : nil }), in: 0...600, step: 5) {
                            LabeledContent("Rest between reps (s)", value: item.repRestSeconds.map { "\($0)" } ?? "–")
                        }
                        Stepper(value: Binding(get: { item.distanceMeters ?? 0 }, set: { item.distanceMeters = $0 > 0 ? $0 : nil }), in: 0...2000, step: 5) {
                            LabeledContent("Distance (m)", value: item.distanceMeters.map { "\($0)" } ?? "–")
                        }
                    } else {
                        Stepper(value: Binding(get: { item.targetPercent ?? 0 }, set: { item.targetPercent = $0 > 0 ? $0 : nil }), in: 0...100, step: 5) {
                            LabeledContent("Target %", value: item.targetPercent.map { "\($0)%" } ?? "–")
                        }
                    }
                    Picker("Side", selection: $item.side) {
                        Text("–").tag(String?.none)
                        ForEach(HoopsConst.sides, id: \.self) { Text(HoopsText.side($0)).tag(String?.some($0)) }
                    }
                    Picker("Training intent", selection: $item.intent) {
                        Text("Same as workout").tag(String?.none)
                        ForEach(HoopsConst.intents, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    TextField("Technique cues", text: text(\.cues), axis: .vertical)
                }

                Section("What each set is") {
                    ForEach(0..<item.sets, id: \.self) { n in
                        TextField(HoopsText.fmt(String(localized: "Set {n}"), ["n": "\(n + 1)"]), text: setLabel(n))
                    }
                }
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { perSet = !item.setZones.isEmpty }
            .onChange(of: perSet) { if !perSet { item.setZones = [] } }
        }
    }

    private func text(_ path: WritableKeyPath<HoopsEditorItem, String?>) -> Binding<String> {
        Binding(get: { item[keyPath: path] ?? "" }, set: { item[keyPath: path] = $0.isEmpty ? nil : $0 })
    }

    private func setZone(_ n: Int) -> Binding<String?> {
        Binding(get: { n < item.setZones.count ? item.setZones[n] : nil }, set: { v in
            var z = item.setZones
            while z.count <= n { z.append(item.zone ?? "TopKey") }
            z[n] = v ?? (item.zone ?? "TopKey")
            item.setZones = Array(z.prefix(20))
        })
    }

    private func setLabel(_ n: Int) -> Binding<String> {
        Binding(get: {
            guard let l = item.setLabels, n < l.count else { return "" }
            return l[n]
        }, set: { v in
            var l = item.setLabels ?? []
            while l.count <= n { l.append("") }
            l[n] = String(v.prefix(80))
            item.setLabels = l.allSatisfy { $0.isEmpty } ? nil : l
        })
    }
}

// MARK: - Drill sheet (view a library drill, create or edit your own)

struct HoopsDrillSheetTarget: Identifiable {
    let id = UUID()
    let drill: HoopsDrill?
}

struct HoopsDrillSheet: View {
    let drill: HoopsDrill?
    @Environment(\.dismiss) private var dismiss
    @State private var library = HoopsLibrary.shared
    @State private var name = ""
    @State private var kind = "Shooting"
    @State private var measure = "Shots"
    @State private var category: String?
    @State private var zone: String?
    @State private var description = ""
    @State private var instructions = ""
    @State private var cues = ""
    @State private var progression = ""
    @State private var sets = 3
    @State private var target = 10
    @State private var seconds = 30
    @State private var rest: Int?
    @State private var busy = false

    private var editable: Bool { drill == nil || drill?.isCustom == true }

    var body: some View {
        NavigationStack {
            Form {
                if let d = drill, !d.isCustom {
                    Section {
                        LabeledContent("Kind", value: d.kind)
                        LabeledContent("Counted by", value: HoopsText.measure(d.measure))
                        if let c = d.category { LabeledContent("Shot type", value: HoopsText.category(c)) }
                        if let z = d.zone { LabeledContent("Default spot", value: HoopsText.zone(z)) }
                        LabeledContent("Default", value: d.measure == "Time" ? "\(d.defaultSets) × \(d.defaultSeconds ?? 60)s" : "\(d.defaultSets) × \(d.defaultTarget)")
                    }
                    if let s = d.description, !s.isEmpty { Section("Description") { Text(s) } }
                    if let s = d.instructions, !s.isEmpty { Section("Instructions") { Text(s) } }
                    if let s = d.cues, !s.isEmpty { Section("Coaching cues") { Text(s) } }
                    if let s = d.progression, !s.isEmpty { Section("Progression") { Text(s) } }
                    Section {
                        NavigationLink { HoopsDrillHistoryView(drillId: d.id, name: d.name) } label: { Label("Drill history", systemImage: "clock.arrow.circlepath") }
                    }
                } else {
                    Section {
                        TextField("Name", text: $name)
                        Picker("Kind", selection: $kind) { ForEach(HoopsConst.drillKinds, id: \.self) { Text($0).tag($0) } }
                        Picker("Counted by", selection: $measure) { ForEach(HoopsConst.measures, id: \.self) { Text(HoopsText.measure($0)).tag($0) } }
                        if measure == "Shots" {
                            Picker("Shot type", selection: $category) {
                                Text("–").tag(String?.none)
                                ForEach(HoopsConst.categories, id: \.self) { Text(HoopsText.category($0)).tag(String?.some($0)) }
                            }
                            Picker("Default spot", selection: $zone) {
                                Text("–").tag(String?.none)
                                ForEach(HoopsConst.zones, id: \.self) { Text(HoopsText.zone($0)).tag(String?.some($0)) }
                            }
                        }
                    }
                    Section("Default") {
                        Stepper(value: $sets, in: 1...20) { LabeledContent("Sets", value: "\(sets)") }
                        if measure == "Time" {
                            Stepper(value: $seconds, in: 5...3600, step: 5) { LabeledContent("Seconds per set", value: "\(seconds)") }
                        } else {
                            Stepper(value: $target, in: 1...100) { LabeledContent(measure == "Shots" ? "Shots per set" : "Reps per set", value: "\(target)") }
                        }
                        Stepper(value: Binding(get: { rest ?? 0 }, set: { rest = $0 > 0 ? $0 : nil }), in: 0...600, step: 15) {
                            LabeledContent("Rest (s)", value: rest.map { "\($0)" } ?? "–")
                        }
                    }
                    Section {
                        TextField("Description", text: $description, axis: .vertical)
                        TextField("Instructions", text: $instructions, axis: .vertical)
                        TextField("Coaching cues", text: $cues, axis: .vertical)
                        TextField("Progression", text: $progression, axis: .vertical)
                    }
                    if let d = drill {
                        Section {
                            NavigationLink { HoopsDrillHistoryView(drillId: d.id, name: d.name) } label: { Label("Drill history", systemImage: "clock.arrow.circlepath") }
                            Button("Remove", role: .destructive) { archive(d) }
                        }
                    }
                }
            }
            .navigationTitle(drill?.name ?? String(localized: "New drill"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(editable ? "Cancel" : "Close") { dismiss() } }
                if editable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.disabled(busy || name.trimmed.isEmpty)
                    }
                }
            }
            .onAppear(perform: seed)
        }
    }

    private func seed() {
        guard let d = drill else { return }
        name = d.name; kind = d.kind; measure = d.measure; category = d.category; zone = d.zone
        description = d.description ?? ""; instructions = d.instructions ?? ""; cues = d.cues ?? ""; progression = d.progression ?? ""
        sets = d.defaultSets; target = d.defaultTarget; seconds = d.defaultSeconds ?? 30; rest = d.defaultRestSeconds
    }

    private func save() {
        busy = true
        func opt(_ s: String) -> String? { s.trimmed.isEmpty ? nil : s.trimmed }
        let body = HoopsDrillInput(
            name: name.trimmed, kind: kind, measure: measure, category: measure == "Shots" ? category : nil, zone: measure == "Shots" ? zone : nil,
            description: opt(description), instructions: opt(instructions), cues: opt(cues), progression: opt(progression),
            defaultSets: sets, defaultTarget: target, defaultSeconds: measure == "Time" ? seconds : nil, defaultRestSeconds: rest)
        Task {
            defer { busy = false }
            do {
                if let d = drill {
                    _ = try await API.shared.put("/api/hoops/drills/\(d.id)", body, as: HoopsDrill.self)
                } else {
                    _ = try await API.shared.post("/api/hoops/drills", body, as: HoopsDrill.self)
                }
                await library.load()
                Toaster.shared.show(String(localized: "Drill saved"))
                dismiss()
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    private func archive(_ d: HoopsDrill) {
        Task {
            await Toaster.shared.run(String(localized: "Drill removed")) {
                try await API.shared.delete("/api/hoops/drills/\(d.id)")
                await library.load()
            }
            dismiss()
        }
    }
}
