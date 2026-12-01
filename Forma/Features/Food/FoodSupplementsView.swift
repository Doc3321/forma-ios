import SwiftUI
import UIKit
import UserNotifications

/// Supplement reminders as local notifications, used until the server confirms it pushes them to this phone
/// (`PushRegistrar.serverDeliversReminders`). Rebuilt from the supplement list every time it loads or changes,
/// so the phone always matches the server's schedules.
enum FoodReminders {
    private static let prefix = "forma.supplement."
    /// iOS keeps at most 64 pending local notifications per app; leave room for other features.
    private static let budget = 40

    static func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func clear() async {
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Replaces this app's supplement reminders with the active schedules that ask for one.
    static func sync(_ supplements: [FoodSupplement], enabled: Bool) async {
        await clear()
        // The server pushes reminders to this phone (and skips doses already recorded): no local copies.
        guard enabled, !Config.demo, !PushRegistrar.serverDeliversReminders else { return }
        let st = await status()
        guard st == .authorized || st == .provisional || st == .ephemeral else { return }
        let center = UNUserNotificationCenter.current()
        let today = DateOnly.today
        var count = 0
        for s in supplements where s.isActive {
            if let end = s.endDate, end < today { continue }
            for sched in s.schedules where sched.reminder {
                let parts = sched.time.split(separator: ":").compactMap { Int($0) }
                guard parts.count == 2 else { continue }
                let content = UNMutableNotificationContent()
                content.title = s.name
                let dose = s.dose.map { "\(Units.trim($0, 2))\(s.unit.map { " \($0)" } ?? "")" }
                content.body = [dose, sched.label, s.instructions].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if content.body.isEmpty { content.body = String(localized: "Time for your supplement") }
                content.sound = .default
                content.threadIdentifier = "forma.supplements"
                let days = sched.daysMask & FoodSchedule.everyDay
                let weekdays: [Int?] = days == FoodSchedule.everyDay ? [nil] : (0..<7).filter { days & (1 << $0) != 0 }.map { Optional($0 + 1) }
                for weekday in weekdays {
                    guard count < budget else { return }
                    var dc = DateComponents()
                    dc.hour = parts[0]
                    dc.minute = parts[1]
                    if let weekday { dc.weekday = weekday }  // 1 = Sunday, matching daysMask bit 0
                    let trigger = UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)
                    let id = "\(prefix)\(s.id).\(sched.id ?? sched.time).\(weekday ?? 0)"
                    try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                    count += 1
                }
            }
        }
    }
}

private struct FoodSupplementEdit: Identifiable {
    let supplementId: String?
    let form: FoodSupplementPayload
    let id = UUID()
}

private enum FoodSupplementPreset: String, CaseIterable, Identifiable {
    case magnesium, omega3, d3k2, creatine
    var id: String { rawValue }
    var name: String {
        switch self {
        case .magnesium: String(localized: "Magnesium")
        case .omega3: String(localized: "Omega-3")
        case .d3k2: String(localized: "Vitamin D3 + K2")
        case .creatine: String(localized: "Creatine")
        }
    }
    var label: String {
        switch self {
        case .magnesium: String(localized: "Evening")
        case .omega3, .d3k2: String(localized: "With lunch")
        case .creatine: String(localized: "Morning")
        }
    }
    /// Fills the name, kind and a time to change — never a dose: the user enters their own.
    var form: FoodSupplementPayload {
        var f = FoodSupplementPayload()
        f.name = name
        let time: String
        let repeatAfter: Int
        switch self {
        case .magnesium: f.category = "Mineral"; time = "21:30"; repeatAfter = 30
        case .omega3: f.category = "Omega3"; f.withFood = true; time = "13:00"; repeatAfter = 60
        case .d3k2: f.category = "Vitamin"; f.withFood = true; time = "13:00"; repeatAfter = 60
        case .creatine: f.category = "Creatine"; f.extraWaterMl = 500; time = "09:00"; repeatAfter = 60
        }
        f.schedules = [FoodSchedule(id: nil, time: time, daysMask: FoodSchedule.everyDay, label: label, reminder: true, repeatAfterMinutes: repeatAfter)]
        return f
    }
}

/// Supplements: today's doses, the list with schedules, last 7 days, and reminders.
struct FoodSupplementsView: View {
    @State private var list = Resource<[FoodSupplement]>("/api/supplements/")
    @State private var day = Resource<[FoodDose]>("/api/supplements/day?date=\(DateOnly.today)&time=\(FoodAPI.localTime())")
    @State private var history = Resource<FoodSupplementHistory>("/api/supplements/history?days=7")
    @State private var targets = Resource<FoodTargets>("/api/nutrition/targets")
    @State private var editing: FoodSupplementEdit?
    @State private var permission: UNAuthorizationStatus = .notDetermined
    @State private var syncedKey = ""

    private var remindersOn: Bool { targets.value?.supplementReminders ?? true }

    var body: some View {
        List {
            let supplements = list.value ?? []
            let presets = FoodSupplementPreset.allCases.filter { p in !supplements.contains { $0.name.lowercased() == p.name.lowercased() } }
            if list.value != nil, !presets.isEmpty {
                Section("Quick add (you enter your own dose)") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(presets) { p in
                                Button { editing = FoodSupplementEdit(supplementId: nil, form: p.form) } label: { Label(p.name, systemImage: "plus") }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                    .font(.footnote.weight(.medium))
                            }
                        }
                    }
                }
            }

            if list.value == nil {
                if let e = list.error { ErrorBanner(text: e) } else { ProgressView().frame(maxWidth: .infinity) }
            } else if supplements.isEmpty {
                EmptyState(symbol: "pills", title: String(localized: "Add what you take to get reminders and a simple history."),
                           detail: String(localized: "FORMA doesn't recommend supplements or doses — it records what you set up."))
            } else {
                if let doses = day.value, !doses.isEmpty {
                    Section("Today") {
                        ForEach(doses) { d in FoodDoseRow(dose: d, date: DateOnly.today) }
                    }
                }
                Section("Your supplements") {
                    ForEach(supplements) { s in
                        Button { editing = FoodSupplementEdit(supplementId: s.id, form: FoodSupplementPayload(s)) } label: { supplementRow(s) }
                    }
                }
                if let h = history.value, !h.supplements.isEmpty {
                    Section("Last 7 days") {
                        ForEach(h.supplements) { a in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(a.asNeeded ? "\(a.name) recorded \(a.asNeededTimes)× (as needed)." : "\(a.name) recorded on \(a.takenDays) of \(a.scheduledDays) scheduled days.")
                                    .font(.subheadline)
                                if !a.asNeeded && a.scheduledDays > 0 {
                                    ProgressBar(value: Double(a.takenDays), total: Double(a.scheduledDays), tint: Theme.food)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }

            Section {
                Toggle("Supplement reminders", isOn: Binding(get: { remindersOn }, set: { setReminders($0) }))
                Text(permissionText).font(.footnote).foregroundStyle(.secondary)
                if permission == .notDetermined {
                    Button { Task { await askPermission() } } label: { Label("Turn on", systemImage: "bell") }
                } else if permission == .denied {
                    Button { openSettings() } label: { Label("Open Settings", systemImage: "gear") }
                }
                if let tz = targets.value?.timeZone { Text("Reminders follow your time zone: \(tz).").font(.caption).foregroundStyle(.secondary) }
            } header: {
                Text("Reminders")
            } footer: {
                Text("FORMA doesn't recommend supplements or doses — it records what you set up.")
            }
        }
        .navigationTitle("Supplements")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = FoodSupplementEdit(supplementId: nil, form: FoodSupplementPayload()) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add supplement")
            }
        }
        .live(every: 60) {
            day.path = "/api/supplements/day?date=\(DateOnly.today)&time=\(FoodAPI.localTime())"
            await list.load()
            await day.load()
            await history.load()
            await targets.load()
            permission = await FoodReminders.status()
            // Rebuild the phone's reminders only when something that affects them changed.
            if let supplements = list.value {
                let key = "\(supplements.hashValue)-\(remindersOn)-\(permission.rawValue)"
                if key != syncedKey {
                    syncedKey = key
                    await FoodReminders.sync(supplements, enabled: remindersOn)
                }
            }
        }
        .sheet(item: $editing) { e in FoodSupplementEditor(supplementId: e.supplementId, initial: e.form) }
    }

    private var permissionText: String {
        switch permission {
        case .authorized, .provisional, .ephemeral: String(localized: "Notifications are on for this device.")
        case .denied: String(localized: "Notifications are blocked for FORMA in Settings.")
        default: String(localized: "Turn on notifications on this device to get reminders.")
        }
    }

    private func supplementRow(_ s: FoodSupplement) -> some View {
        var parts: [String] = [FoodSupplementCategory.title(s.category)]
        if let d = s.dose { parts.append("\(Units.trim(d, 2))\(s.unit.map { " \($0)" } ?? "")") }
        parts.append(s.schedules.isEmpty ? String(localized: "As needed") : s.schedules.map { $0.label ?? $0.time }.joined(separator: ", "))
        if s.withFood == true { parts.append(String(localized: "with food")) }
        if let w = s.extraWaterMl { parts.append("+\(w) ml water") }
        if !s.isActive { parts.append(String(localized: "Stopped")) }
        return HStack(spacing: 12) {
            Image(systemName: "pills.fill")
                .foregroundStyle(s.isActive ? Theme.food : .secondary)
                .frame(width: 32, height: 32)
                .background((s.isActive ? Theme.food : Color.secondary).opacity(0.14), in: .rect(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(s.name).foregroundStyle(s.isActive ? .primary : .secondary)
                Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if s.isActive && s.schedules.contains(where: \.reminder) {
                Image(systemName: "bell.fill").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Remind me")
            }
        }
    }

    private func setReminders(_ on: Bool) {
        Task {
            if on && permission == .notDetermined { await askPermission() }
            await Toaster.shared.run(nil) {
                try await API.shared.put("/api/nutrition/preferences", FoodPreferencesPayload(supplementReminders: on))
            }
            await targets.load()
            if let supplements = list.value { await FoodReminders.sync(supplements, enabled: on) }
        }
    }

    private func askPermission() async {
        _ = await FoodReminders.requestPermission()
        permission = await FoodReminders.status()
        if let supplements = list.value { await FoodReminders.sync(supplements, enabled: remindersOn) }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

private struct FoodSupplementEditor: View {
    let supplementId: String?
    @Environment(\.dismiss) private var dismiss
    @State private var form: FoodSupplementPayload
    @State private var busy = false
    @State private var confirmDelete = false

    init(supplementId: String?, initial: FoodSupplementPayload) {
        self.supplementId = supplementId
        _form = State(initialValue: initial)
    }

    private static let weekdays = ["S", "M", "T", "W", "T", "F", "S"]

    private var valid: Bool {
        !form.name.trimmed.isEmpty
            && Set(form.schedules.map(\.time)).count == form.schedules.count
            && (form.extraWaterMl == nil || (form.extraWaterMl ?? 0) >= 50)
            && form.schedules.allSatisfy { $0.daysMask > 0 }
            && (form.startDate == nil || form.endDate == nil || (form.endDate ?? "") >= (form.startDate ?? ""))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $form.name)
                    FoodNumberRow(title: String(localized: "Dose"), value: $form.dose, prompt: "–")
                    TextField("Unit (e.g. mg)", text: Binding(get: { form.unit ?? "" }, set: { form.unit = $0.isEmpty ? nil : $0 }))
                    Picker("Category", selection: $form.category) {
                        ForEach(FoodSupplementCategory.allCases) { c in Text(c.title).tag(c.rawValue) }
                    }
                }
                Section {
                    Toggle(isOn: $form.withFood) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Take with food")
                            Text("Offered when you log a meal, so you can tick it off with it.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    FoodNumberRow(title: String(localized: "Extra water"), value: Binding(
                        get: { form.extraWaterMl.map { Double($0) } },
                        set: { v in form.extraWaterMl = v.map { Int(Swift.min(2000, Swift.max(0, $0.rounded()))) }.flatMap { $0 > 0 ? $0 : nil } }
                    ), unit: "ml", prompt: "0")
                } footer: {
                    Text("Added to that day's water target on days you take it (creatine: about 500 ml is a common rule of thumb). Leave empty for none.")
                }
                Section {
                    TextField("Instructions (e.g. with food)", text: Binding(get: { form.instructions ?? "" }, set: { form.instructions = $0.isEmpty ? nil : $0 }))
                }

                ForEach(form.schedules.indices, id: \.self) { i in
                    Section {
                        scheduleEditor(i)
                    } header: {
                        HStack {
                            Text("When")
                            Spacer()
                            Button(role: .destructive) { form.schedules.remove(at: i) } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Delete")
                        }
                    }
                }
                Section {
                    Button {
                        form.schedules.append(FoodSchedule(id: nil, time: "08:00", daysMask: FoodSchedule.everyDay, label: nil, reminder: true, repeatAfterMinutes: nil))
                    } label: { Label("Add a time", systemImage: "plus") }
                    .disabled(form.schedules.count >= 8)
                } footer: { Text("No times = as needed (no reminders).") }

                Section {
                    dateRow(String(localized: "Start"), value: $form.startDate)
                    dateRow(String(localized: "End"), value: $form.endDate)
                    Toggle("Taking it now", isOn: $form.isActive)
                }

                if supplementId != nil {
                    Section { Button("Delete supplement", role: .destructive) { confirmDelete = true } }
                }
            }
            .navigationTitle(supplementId == nil ? "Add supplement" : "Edit supplement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!valid || busy) }
            }
            .confirmationDialog("Delete this supplement and its history? To keep the history, stop it instead.", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    guard let id = supplementId else { return }
                    Task {
                        await Toaster.shared.run("Deleted") { try await API.shared.delete("/api/supplements/\(id)") }
                        await resync()
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func scheduleEditor(_ i: Int) -> some View {
        if i < form.schedules.count {
            DatePicker("Time", selection: Binding(
                get: { i < form.schedules.count ? Self.date(from: form.schedules[i].time) : Date() },
                set: { d in if i < form.schedules.count { form.schedules[i].time = FoodAPI.localTime(d) } }
            ), displayedComponents: .hourAndMinute)
            TextField("Label (e.g. Evening)", text: Binding(
                get: { i < form.schedules.count ? (form.schedules[i].label ?? "") : "" },
                set: { v in if i < form.schedules.count { form.schedules[i].label = v.isEmpty ? nil : v } }
            ))
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { d in
                    let on = i < form.schedules.count && (form.schedules[i].daysMask & (1 << d)) != 0
                    Button {
                        guard i < form.schedules.count else { return }
                        let mask = form.schedules[i].daysMask ^ (1 << d)
                        if mask != 0 { form.schedules[i].daysMask = mask }
                    } label: {
                        Text(Self.weekdays[d]).font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(on ? Color.white : Color.secondary)
                    .background(on ? Theme.accent : Color.secondary.opacity(0.12), in: .rect(cornerRadius: 8, style: .continuous))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Toggle("Remind me", isOn: Binding(
                get: { i < form.schedules.count ? form.schedules[i].reminder : false },
                set: { v in if i < form.schedules.count { form.schedules[i].reminder = v } }
            ))
            if i < form.schedules.count, form.schedules[i].reminder {
                Picker("Remind again", selection: Binding(
                    get: { i < form.schedules.count ? (form.schedules[i].repeatAfterMinutes ?? 0) : 0 },
                    set: { v in if i < form.schedules.count { form.schedules[i].repeatAfterMinutes = v == 0 ? nil : v } }
                )) {
                    Text("Once").tag(0)
                    ForEach([15, 30, 60], id: \.self) { m in Text("after \(m) min").tag(m) }
                }
            }
        }
    }

    private func dateRow(_ title: String, value: Binding<String?>) -> some View {
        HStack {
            Toggle(title, isOn: Binding(
                get: { value.wrappedValue != nil },
                set: { on in value.wrappedValue = on ? (value.wrappedValue ?? DateOnly.today) : nil }
            ))
            if let s = value.wrappedValue {
                DatePicker("", selection: Binding(
                    get: { DateOnly.parse(s) ?? Date() },
                    set: { value.wrappedValue = DateOnly.string($0) }
                ), displayedComponents: .date)
                .labelsHidden()
            }
        }
    }

    private static func date(from hhmm: String) -> Date {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        c.hour = p.first ?? 8
        c.minute = p.count > 1 ? p[1] : 0
        return Calendar.current.date(from: c) ?? Date()
    }

    private func resync() async {
        let list = (try? await API.shared.get("/api/supplements/", as: [FoodSupplement].self)) ?? []
        let t = try? await API.shared.get("/api/nutrition/targets", as: FoodTargets.self)
        await FoodReminders.sync(list, enabled: t?.supplementReminders ?? true)
    }

    private func save() {
        busy = true
        var payload = form
        payload.name = payload.name.trimmed
        let id = supplementId
        Task {
            var ok = false
            await Toaster.shared.run("Saved") {
                if let id { try await API.shared.put("/api/supplements/\(id)", payload) } else { try await API.shared.post("/api/supplements/", payload) }
                ok = true
            }
            if ok {
                await resync()
                if FoodReminders.wantsPermission(payload), await FoodReminders.status() == .notDetermined {
                    _ = await FoodReminders.requestPermission()
                    await resync()
                }
            }
            busy = false
            if ok { dismiss() }
        }
    }
}

extension FoodReminders {
    static func wantsPermission(_ form: FoodSupplementPayload) -> Bool {
        form.isActive && form.schedules.contains { $0.reminder }
    }
}
