import PhotosUI
import SwiftUI
import UIKit

private struct FoodOpenQuestion: Identifiable, Hashable {
    let question: FoodClarification
    let origin: String
    let input: String?
    let forName: String?
    var id: String { "\(origin)-\(question.id)" }
}

private struct FoodLabelCheck: Identifiable {
    let key: String
    let food: FoodItem
    var id: String { key }
}

private struct FoodBarcodeMiss: Identifiable {
    let code: String
    var id: String { code }
}

private struct FoodQuickPick: Identifiable {
    let food: FoodItem
    let favorite: Bool
    var id: String { food.id }
}

/// Add Meal: type it, scan it, or photograph it — all into one draft the user corrects before saving.
/// Numbers come from data (own foods, the national database, labels, typical values); AI only recognises
/// foods, and everything estimated says so.
struct FoodLogView: View {
    let date: String
    var onDone: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var meal: FoodMeal
    @State private var mode: FoodLogMode
    @State private var text = ""
    @State private var result: FoodParseResult?
    @State private var items: [FoodDraftItem] = []
    @State private var questions: [FoodOpenQuestion] = []
    @State private var notes: [String] = []
    @State private var changingKey: String?
    @State private var checking: FoodLabelCheck?
    @State private var saveAsOn = false
    @State private var saveAs = ""
    @State private var timeOn = false
    @State private var time = Date()
    /// One id per meal being saved, so a double tap or a retry logs it once.
    @State private var logId = clientId()
    @State private var busy = false
    @State private var reading = false
    @State private var route: FoodRoute?

    // Scan
    @State private var armed = true
    @State private var scanBusy = false
    @State private var miss: FoodBarcodeMiss?
    @State private var scanCount = 0

    // Photo: kept in memory only until it is read.
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var preview: UIImage?
    @State private var photoNote = ""
    @State private var cameraOpen = false

    @State private var targets = Resource<FoodTargets>("/api/nutrition/targets")
    @State private var ai = Resource<FoodAiStatus>("/api/nutrition/ai")
    @State private var recent = Resource<[FoodItem]>("/api/nutrition/foods/recent")
    @State private var favorites = Resource<[FoodItem]>("/api/nutrition/foods/favorites")
    @State private var supplementDay: Resource<[FoodDose]>

    init(date: String, meal: FoodMeal? = nil, mode: FoodLogMode = .typed, onDone: (() -> Void)? = nil) {
        self.date = date
        self.onDone = onDone
        _meal = State(initialValue: meal ?? FoodMeal.forNow())
        _mode = State(initialValue: mode)
        let time = date == DateOnly.today ? "&time=\(FoodAPI.localTime())" : ""
        _supplementDay = State(initialValue: Resource("/api/supplements/day?date=\(date)\(time)"))
    }

    private var view: FoodModeView { FoodModeView(targets.value) }
    private var aiOn: Bool { ai.value?.enabled ?? result?.aiAvailable ?? false }
    private var ready: Bool { !items.isEmpty && items.allSatisfy(\.isReady) }
    private var isToday: Bool { date == DateOnly.today }
    private var withMeal: [FoodDose] {
        guard isToday else { return [] }
        return (supplementDay.value ?? []).filter { ($0.withFood ?? false) && ["Due", "Upcoming", "AsNeeded"].contains($0.state) }
    }
    private var quickFoods: [FoodQuickPick] {
        var seen = Set<String>()
        var out: [FoodQuickPick] = []
        for f in favorites.value ?? [] where !seen.contains(f.id) { seen.insert(f.id); out.append(FoodQuickPick(food: f, favorite: true)) }
        for f in recent.value ?? [] where !seen.contains(f.id) { seen.insert(f.id); out.append(FoodQuickPick(food: f, favorite: false)) }
        return Array(out.prefix(10))
    }

    var body: some View {
        List {
            Section {
                FoodMealPicker(meal: $meal)
                Picker("How to add", selection: $mode) {
                    Label("Type", systemImage: "keyboard").tag(FoodLogMode.typed)
                    Label("Scan", systemImage: "barcode.viewfinder").tag(FoodLogMode.scan)
                    Label("Photo", systemImage: "camera").tag(FoodLogMode.photo)
                }
                .pickerStyle(.segmented)
            }
            .listRowSeparator(.hidden)

            switch mode {
            case .typed: typeSection
            case .scan: scanSection
            case .photo: photoSection
            }

            if let saved = result?.savedMeal {
                Section {
                    HStack {
                        Text("Add your saved meal “\(saved.name)”?").font(.subheadline)
                        Spacer()
                        Button("Add it") { logSaved(saved.id) }
                            .buttonStyle(.glassProminent)
                            .tint(Theme.food)
                            .disabled(busy)
                    }
                }
            }

            if let result, items.isEmpty, result.savedMeal == nil {
                Section { Text("Nothing recognised. Try “2 eggs and a slice of bread”.").font(.subheadline).foregroundStyle(.secondary) }
            }

            if !questions.isEmpty {
                Section {
                    ForEach(questions) { q in questionCard(q) }
                }
            }

            if !items.isEmpty { reviewSections }

            Section {
                Button { route = .add(date: date, meal: meal) } label: { Label("Search foods", systemImage: "magnifyingglass") }
                Button { route = .meals(date: date, meal: meal) } label: { Label("Meals", systemImage: "arrow.2.squarepath") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Log a meal")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $route) { r in foodDestination(r, onDone: finish) }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { finish() } }
        }
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) {
            if !items.isEmpty {
                let sum = FoodDraftItem.totals(items)
                Button { save() } label: {
                    Text("Save meal · \(view.showCalories ? "\(Int(sum.calories.rounded())) kcal · " : "")P \(Int(sum.proteinG.rounded())) g")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.food)
                .disabled(!ready || busy)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityIdentifier("food-save-meal")
            }
        }
        .live(every: 120) {
            await targets.load()
            await ai.load()
            await recent.load()
            await favorites.load()
            await supplementDay.load()
        }
        .sheet(isPresented: Binding(get: { changingKey != nil }, set: { if !$0 { changingKey = nil } })) {
            if let key = changingKey, let item = items.first(where: { $0.key == key }) {
                FoodChangeFoodSheet(item: item, view: view) { alt in
                    update(key, item.switched(to: alt))
                    changingKey = nil
                }
                .presentationDetents([.medium, .large])
            }
        }
        .sheet(item: $miss) { m in
            FoodEditorSheet(initial: nil, barcode: m.code) { food in
                addFood(food, input: "Barcode", origin: nextScanOrigin())
            }
        }
        .sheet(item: $checking) { c in
            FoodEditorSheet(initial: c.food, barcode: nil) { food in
                if let old = items.first(where: { $0.key == c.key }) {
                    var next = FoodDraftItem.from(food: food, origin: old.origin, input: old.input ?? "Barcode").withAmount(old.amount)
                    next.key = c.key
                    update(c.key, next)
                }
            }
        }
        .fullScreenCover(isPresented: $cameraOpen) {
            FoodCameraPicker(onImage: { image in
                takePhoto(image.jpegData(compressionQuality: 0.9))
            }, onClose: { cameraOpen = false })
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                takePhoto(data)
                photoItem = nil
            }
        }
        .onChange(of: miss == nil) { _, closed in
            if closed { rearm() }
        }
    }

    private func finish() {
        if let onDone { onDone() } else { dismiss() }
    }

    // MARK: type

    @ViewBuilder
    private var typeSection: some View {
        Section {
            TextField("e.g. 5 eggs, 3 slices of whole grain toast, 20g butter", text: $text, axis: .vertical)
                .lineLimit(3...6)
                .accessibilityIdentifier("food-meal-text")
            if result == nil && text.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(["2 eggs and a slice of whole grain toast", "Chicken breast with rice and salad", "Greek yogurt with granola"], id: \.self) { ex in
                            Button(ex) { text = ex }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .font(.footnote)
                                .tint(.secondary)
                        }
                    }
                }
            }
            HStack {
                Button { read(ai: false) } label: {
                    Text(reading ? "Reading…" : "Read it").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.food)
                .disabled(text.trimmed.isEmpty || reading)
                .accessibilityIdentifier("food-read")
                if aiOn {
                    Button { read(ai: true) } label: { Label("AI", systemImage: "sparkles") }
                        .buttonStyle(.glass)
                        .disabled(text.trimmed.isEmpty || reading)
                        .accessibilityLabel("Try the AI assistant")
                }
            }
        } header: {
            Text("What did you eat?")
        } footer: {
            if aiOn { Text("For dishes FORMA doesn't know. AI numbers are approximate and marked as such.") }
        }

        if !quickFoods.isEmpty {
            Section("Favourites · Recent") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quickFoods) { pair in
                            Button {
                                addFood(pair.food, input: "Saved", origin: "pick-\(pair.food.id)-\(clientId())")
                            } label: {
                                HStack(spacing: 4) {
                                    if pair.favorite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(FoodColor.carbs) }
                                    Text(pair.food.name).lineLimit(1).frame(maxWidth: 160)
                                }
                                .font(.footnote)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .tint(.primary)
                        }
                    }
                }
            }
        }
    }

    private func read(ai useAi: Bool) {
        let body = FoodParsePayload(text: text, locale: FoodAPI.locale)
        reading = true
        Task {
            defer { reading = false }
            do {
                let r = try await API.shared.post(useAi ? "/api/nutrition/parse/ai" : "/api/nutrition/parse", body, as: FoodParseResult.self)
                apply(r, origin: "text", input: "Typed")
            } catch {
                Toaster.shared.show(useAi ? aiMessage(error, photo: false) : error.localizedDescription, error: true)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func apply(_ r: FoodParseResult, origin: String, input: String) {
        let next = r.items.enumerated().map { FoodDraftItem.from(parsed: $0.element, index: $0.offset, origin: origin, input: input) }
        result = r
        items = FoodDraftItem.merge(items, origin: origin, next: next)
        let kept = questions.filter { $0.origin != origin }
        let added = (r.questions ?? []).map { q -> FoodOpenQuestion in
            var forName: String? = nil
            if let i = q.forItem, i >= 0, i < next.count { forName = next[i].name }
            return FoodOpenQuestion(question: q, origin: origin, input: input, forName: forName)
        }
        questions = kept + added
        if origin == "photo" { notes = r.notes ?? [] }
        logId = clientId()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func aiMessage(_ error: Error, photo: Bool) -> String {
        let e = error as? APIError
        let code = e?.code ?? ""
        let status = e?.status ?? 0
        if code == "ai_unavailable" {
            return photo ? String(localized: "Photo reading isn't set up on this server. Type the meal or scan it instead.")
                : String(localized: "The AI assistant isn't set up on this server. Use the reader, search, or enter numbers.")
        }
        if code == "ai_daily_limit" || code == "ai_instance_limit" { return String(localized: "Today's AI limit is reached. Type the meal or scan it instead.") }
        if code == "ai_busy" || status == 429 { return String(localized: "Too many AI requests this hour. Try again later or enter it another way.") }
        if code == "photo_type" { return String(localized: "Use a JPEG, PNG or WebP photo.") }
        if code == "photo_too_large" || status == 413 { return String(localized: "That photo is too large.") }
        return photo ? String(localized: "The photo couldn't be read. Type the meal or scan it instead.")
            : String(localized: "The AI assistant couldn't read this. Enter it another way.")
    }

    // MARK: scan

    @ViewBuilder
    private var scanSection: some View {
        Section {
            FoodScannerPanel(armed: armed && miss == nil, busy: scanBusy) { code in handleCode(code) }
                .listRowInsets(EdgeInsets())
        } footer: {
            Text("Scan packaged products for their exact label.")
        }
    }

    private func nextScanOrigin() -> String {
        scanCount += 1
        return "scan-\(scanCount)"
    }

    private func handleCode(_ code: String) {
        armed = false
        scanBusy = true
        Task {
            do {
                let r = try await API.shared.get("/api/nutrition/barcode/\(code)", as: FoodBarcodeLookup.self)
                if r.found, let food = r.food {
                    addFood(food, input: "Barcode", origin: nextScanOrigin())
                    Toaster.shared.show("Added \(food.name)")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } else {
                    Toaster.shared.show(String(localized: "Product not found. Enter its label to add it."))
                    miss = FoodBarcodeMiss(code: code)
                }
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
            scanBusy = false
            if miss == nil { rearm() }
        }
    }

    /// Ready for the next product after a short pause (the same code stays in view for a moment).
    private func rearm() {
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            armed = true
        }
    }

    // MARK: photo

    @ViewBuilder
    private var photoSection: some View {
        if let status = ai.value, !status.enabled {
            Section { Text("Photo reading isn't set up on this server. Type the meal or scan it instead.").foregroundStyle(.secondary) }
        } else {
            Section {
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(maxHeight: 240)
                        .clipShape(.rect(cornerRadius: 16, style: .continuous))
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                HStack {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { cameraOpen = true } label: {
                            Label(preview == nil ? "Take photo" : "Retake", systemImage: "camera").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.food)
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Library", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
                if photo != nil {
                    TextField("e.g. fried in olive oil, half a plate of rice", text: $photoNote, axis: .vertical)
                        .lineLimit(1...3)
                    Button { readPhoto() } label: {
                        Text(reading ? "Reading photo…" : "Read photo").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.food)
                    .disabled(reading)
                }
            } header: {
                Text("Photograph your meal")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("FORMA recognises the foods; the numbers come from food databases. Portions in a photo are estimates, so check them.")
                    Text("The photo is used for this reading only and is not saved.\(ai.value?.left.map { " · \($0.photosLeft) photo readings left today" } ?? "")")
                }
            }
        }
    }

    private func takePhoto(_ data: Data?) {
        guard let data, let small = FoodPhoto.shrink(data) else { return }
        photo = small
        preview = UIImage(data: small)
    }

    private func readPhoto() {
        guard let photo else { return }
        reading = true
        var fields = ["locale": FoodAPI.locale]
        let note = photoNote.trimmed
        if !note.isEmpty { fields["text"] = String(note.prefix(500)) }
        Task {
            defer { reading = false }
            do {
                let r = try await API.shared.upload("/api/nutrition/parse/photo", fileField: "image", fileName: "meal.jpg", mimeType: "image/jpeg",
                                                    data: photo, fields: fields, as: FoodParseResult.self)
                apply(r, origin: "photo", input: "Photo")
                // Read once, then let it go: nothing of the photo is kept.
                self.photo = nil
                Toaster.shared.show(String(localized: "Photo read. Check the items below."))
                await ai.load()
            } catch {
                Toaster.shared.show(aiMessage(error, photo: true), error: true)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                await ai.load()
            }
        }
    }

    // MARK: review

    private func questionCard(_ q: FoodOpenQuestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text("Was there \(q.question.ingredient)?").font(.subheadline.weight(.semibold))
                if let name = q.forName { Text("· with \(name)").font(.subheadline).foregroundStyle(.secondary) }
            }
            Text(FoodText.hiddenReasons[q.question.reason] ?? q.question.reason).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(q.question.options, id: \.size) { o in
                    Button {
                        if let added = FoodDraftItem.from(clarification: q.question, grams: o.grams, origin: q.origin, input: q.input) {
                            items.append(added)
                        }
                        questions.removeAll { $0.id == q.id }
                    } label: {
                        VStack(spacing: 2) {
                            Text(FoodText.hiddenOptions[o.size] ?? o.size).font(.caption.weight(.medium))
                            if o.grams > 0 { Text("\(FoodFmt.num(o.grams)) g").font(.caption2).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var reviewSections: some View {
        Section {
            if !notes.isEmpty {
                Text("From the photo: \(notes.joined(separator: " · "))").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(items) { item in
                FoodDraftCard(
                    item: item,
                    view: view,
                    onChange: { update(item.key, $0) },
                    onRemove: { items.removeAll { $0.key == item.key } },
                    onChangeFood: { changingKey = item.key },
                    onScan: { mode = .scan },
                    onCheckLabel: checkLabelAction(item)
                )
            }
            .onDelete { offsets in items.remove(atOffsets: offsets) }
        } header: {
            Text("Check and adjust")
        } footer: {
            Text("Estimates are marked. Change any amount or number before saving.")
        }

        if !withMeal.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(withMeal) { d in
                            Button { takeWithMeal(d) } label: {
                                Label("\(d.name)\(d.dose.map { " \(Units.trim($0, 2))\(d.unit.map { " \($0)" } ?? "")" } ?? "")", systemImage: "pills")
                                    .font(.footnote)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                    }
                }
            } header: {
                Text("Supplements with this meal")
            } footer: {
                Text("Tap the ones you take with it.")
            }
        }

        if view.showTimes {
            Section {
                Toggle("Time eaten", isOn: $timeOn)
                if timeOn { DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute) }
            }
        }

        Section {
            Toggle("Also save as a favourite meal", isOn: $saveAsOn)
            if saveAsOn {
                TextField("Name (e.g. Usual breakfast)", text: $saveAs)
                Button("Save the meal without logging it") { saveOnly() }
                    .disabled(!ready || saveAs.trimmed.isEmpty || busy)
            }
        }
    }

    private func checkLabelAction(_ item: FoodDraftItem) -> (() -> Void)? {
        guard let food = item.labelFood else { return nil }
        let key = item.key
        return { checking = FoodLabelCheck(key: key, food: food) }
    }

    private func update(_ key: String, _ next: FoodDraftItem) {
        if let i = items.firstIndex(where: { $0.key == key }) { items[i] = next }
    }

    private func addFood(_ food: FoodItem, input: String, origin: String) {
        items.append(FoodDraftItem.from(food: food, origin: origin, input: input))
        logId = clientId()
    }

    private func takeWithMeal(_ d: FoodDose) {
        let payload = FoodDosePayload(scheduleId: d.scheduleId, status: "Taken", logId: d.scheduleId == nil ? clientId() : nil)
        let path = "/api/supplements/\(d.supplementId)/doses/\(date)"
        Task {
            await Toaster.shared.run("\(d.name) recorded as taken") { try await API.shared.put(path, payload) }
            await supplementDay.load()
        }
    }

    private func save() {
        guard ready, !busy else { return }
        busy = true
        let payload = FoodLogMealPayload(
            id: logId, date: date, meal: meal.rawValue, items: items.map(\.payload),
            eatenAt: (view.showTimes && timeOn) ? FoodAPI.iso(date: date, time: time) : nil,
            saveAs: saveAsOn && !saveAs.trimmed.isEmpty ? saveAs.trimmed : nil
        )
        Task {
            var ok = false
            await Toaster.shared.run("Meal saved") {
                try await API.shared.post("/api/nutrition/meals", payload)
                ok = true
            }
            busy = false
            if ok { finish() }
        }
    }

    private func saveOnly() {
        busy = true
        let name = saveAs.trimmed
        let payload = FoodSaveMealPayload(name: name, defaultMeal: meal.rawValue, isFavorite: true, items: items.map(\.payload))
        Task {
            var ok = false
            await Toaster.shared.run("Saved “\(name)” to your meals (not logged)") {
                try await API.shared.post("/api/nutrition/saved-meals/", payload)
                ok = true
            }
            busy = false
            if ok { route = .meals(date: date, meal: meal) }
        }
    }

    private func logSaved(_ mealId: String) {
        busy = true
        let payload = FoodLogSavedPayload(id: logId, date: date, meal: meal.rawValue)
        Task {
            var ok = false
            await Toaster.shared.run("Added") {
                try await API.shared.post("/api/nutrition/saved-meals/\(mealId)/log", payload)
                ok = true
            }
            busy = false
            if ok { finish() }
        }
    }
}

/// One recognised food, ready to correct: amount (grams or a count of its unit), portion, numbers,
/// where they come from, and what to double-check (photo estimates, unchecked labels, ambiguity).
struct FoodDraftCard: View {
    let item: FoodDraftItem
    let view: FoodModeView
    let onChange: (FoodDraftItem) -> Void
    let onRemove: () -> Void
    let onChangeFood: () -> Void
    var onScan: (() -> Void)? = nil
    var onCheckLabel: (() -> Void)? = nil
    @State private var numbersOpen = false

    var body: some View {
        let showNumbers = numbersOpen || (item.isUnmatched && !item.isReady)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                    if item.isUnmatched {
                        Text("Not recognised — Enter its numbers, or remove it.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        FoodSourceBadge(source: item.source, confidence: item.corrected ? nil : item.confidence, corrected: item.corrected)
                    }
                    if let a = item.assumptionText {
                        Text(a).font(.caption).foregroundStyle(item.assumption?.code == "photo_estimate" ? FoodColor.fat : .secondary)
                    }
                    if view.showSources, let att = item.attribution { Text(att).font(.caption2).foregroundStyle(.secondary) }
                    if view.showSources, let note = item.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button(role: .destructive, action: onRemove) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove")
            }

            if !item.labelIssues.isEmpty && !item.corrected {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(item.labelIssues, id: \.self) { Text(FoodText.labelIssues[$0] ?? $0) }
                    }
                    Spacer(minLength: 0)
                    if let onCheckLabel { Button("Check label", action: onCheckLabel).buttonStyle(.borderless).fontWeight(.semibold) }
                }
                .font(.caption)
                .foregroundStyle(Theme.urgent)
                .padding(10)
                .background(Theme.urgent.opacity(0.1), in: .rect(cornerRadius: 12, style: .continuous))
            }
            if item.ambiguous && !item.alternatives.isEmpty {
                Button(action: onChangeFood) {
                    HStack {
                        Image(systemName: "arrow.left.arrow.right")
                        Text("Several foods match. Check this is the right one.")
                        Spacer()
                        Text("Change").fontWeight(.semibold)
                    }
                    .font(.caption)
                }
                .buttonStyle(.borderless)
                .padding(10)
                .background(Theme.accent.opacity(0.1), in: .rect(cornerRadius: 12, style: .continuous))
            }
            if item.productHint && item.verification != "Verified", let onScan {
                Button(action: onScan) {
                    Label("Branded product. Scan the package for its exact label.", systemImage: "barcode.viewfinder").font(.caption)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }

            if let portions = item.portions, item.portion != nil {
                VStack(alignment: .leading, spacing: 4) {
                    Text("How big was it?").font(.caption.weight(.medium))
                    Picker("How big was it?", selection: Binding(get: { item.portion ?? "" }, set: { onChange(item.withPortion($0)) })) {
                        ForEach(portions, id: \.size) { p in Text("\(FoodText.sizes[p.size] ?? p.size) · \(FoodFmt.num(p.grams)) g").tag(p.size) }
                    }
                    .pickerStyle(.segmented)
                }
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.isRecipe ? "Servings" : "Amount (g)").font(.caption).foregroundStyle(.secondary)
                    FoodNumberField(title: "Amount", value: Binding(
                        get: { item.amount > 0 ? item.amount : nil },
                        set: { onChange(item.withAmount(Swift.max(0, $0 ?? 0))) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                }
                if !item.isRecipe && !item.isUnmatched {
                    HStack(spacing: 2) {
                        Button { onChange(item.stepped(-1)) } label: { Image(systemName: "minus").frame(width: 30, height: 30) }
                            .accessibilityLabel("Less")
                        if let c = item.countUnit {
                            Text("\(Units.trim(item.unitCount(c.grams), 1)) \(FoodText.units[c.unit] ?? c.unit)")
                                .font(.caption.weight(.medium).monospacedDigit())
                        }
                        Button { onChange(item.stepped(1)) } label: { Image(systemName: "plus").frame(width: 30, height: 30) }
                            .accessibilityLabel("More")
                    }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 4)
                    .background(Color.secondary.opacity(0.12), in: .capsule)
                }
                Text(numbersLine).font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(2)
            }

            HStack(spacing: 18) {
                Button(item.isUnmatched && item.alternatives.isEmpty ? "Search foods" : "Change", action: onChangeFood)
                if !item.isUnmatched {
                    Button { numbersOpen.toggle() } label: {
                        HStack(spacing: 2) { Text("Edit"); Image(systemName: showNumbers ? "chevron.up" : "chevron.down") }
                    }
                }
            }
            .buttonStyle(.borderless)
            .font(.footnote)

            if showNumbers {
                HStack(spacing: 8) {
                    numberBox(String(localized: "Calories"), item.calories) { onChange(item.withNumbers(calories: .some($0))) }
                    numberBox(String(localized: "Protein"), item.proteinG) { onChange(item.withNumbers(proteinG: .some($0))) }
                    numberBox(String(localized: "Carbs"), item.carbsG) { onChange(item.withNumbers(carbsG: .some($0))) }
                    numberBox(String(localized: "Fat"), item.fatG) { onChange(item.withNumbers(fatG: .some($0))) }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var numbersLine: String {
        guard let c = item.calories else { return "–" }
        var parts: [String] = []
        if view.showCalories { parts.append("\(Int(c.rounded())) kcal") }
        parts.append("P \(Int((item.proteinG ?? 0).rounded()))")
        if view.showMacros { parts.append("C \(Int((item.carbsG ?? 0).rounded())) · F \(Int((item.fatG ?? 0).rounded()))") }
        return parts.joined(separator: " · ")
    }

    private func numberBox(_ label: String, _ value: Double?, set: @escaping (Double?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            FoodNumberField(title: label, value: Binding(get: { value }, set: set))
                .textFieldStyle(.roundedBorder)
        }
    }
}

/// "Change food": the other matches first, then a search across every source. The amount stays.
struct FoodChangeFoodSheet: View {
    let item: FoodDraftItem
    let view: FoodModeView
    let onPick: (FoodParsedItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [FoodParsedItem] = []
    @State private var loading = false

    var body: some View {
        NavigationStack {
            List {
                Section { Text("\(item.name) · Your amount is kept.").font(.caption).foregroundStyle(.secondary) }
                if query.trimmed.count >= 2 {
                    if loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if results.isEmpty {
                        Text("No matches. Try other words.").foregroundStyle(.secondary)
                    } else {
                        Section { ForEach(Array(results.enumerated()), id: \.offset) { _, alt in row(alt) } }
                    }
                } else if !item.alternatives.isEmpty {
                    Section("Suggestions") { ForEach(Array(item.alternatives.enumerated()), id: \.offset) { _, alt in row(alt) } }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search foods")
            .navigationTitle("Change food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: query) {
                let q = query.trimmed
                guard q.count >= 2 else { results = []; loading = false; return }
                loading = true
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
                let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
                let found = (try? await API.shared.get("/api/nutrition/lookup?q=\(encoded)&locale=\(FoodAPI.locale)", as: [FoodParsedItem].self)) ?? []
                if Task.isCancelled { return }
                results = found
                loading = false
            }
        }
    }

    private func row(_ alt: FoodParsedItem) -> some View {
        Button {
            onPick(alt)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(alt.name).foregroundStyle(.primary)
                    HStack(spacing: 6) {
                        FoodSourceBadge(source: alt.source == "None" ? nil : alt.source)
                        if let p = alt.per100 {
                            Text("\(view.showCalories ? "\(Int(p.calories.rounded())) kcal · " : "")P \(Int(p.proteinG.rounded())) / 100 g")
                                .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                Spacer()
                Image(systemName: "arrow.left.arrow.right").foregroundStyle(Theme.accent)
            }
        }
    }
}

/// Shrinks a photo on the phone (~1600 px JPEG) before it is read; the server caps uploads at 4 MB.
enum FoodPhoto {
    static func shrink(_ data: Data, maxSide: CGFloat = 1600) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let scale = Swift.min(1, maxSide / Swift.max(size.width, size.height, 1))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        var quality: CGFloat = 0.8
        var out = resized.jpegData(compressionQuality: quality)
        while let d = out, d.count > 3_500_000, quality > 0.3 {
            quality -= 0.15
            out = resized.jpegData(compressionQuality: quality)
        }
        return out
    }
}

/// The system camera, for a meal photo.
struct FoodCameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var parent: FoodCameraPicker
        init(_ parent: FoodCameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.onClose()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onClose() }
    }
}
