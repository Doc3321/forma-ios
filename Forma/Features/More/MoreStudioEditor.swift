import SwiftUI
import UIKit
import Photos
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Design

struct MoreShareDesign {
    enum Format: String, CaseIterable, Identifiable {
        case story, portrait, square
        var id: String { rawValue }
        /// Card size in points; exports render at 3× (1080 px wide).
        var size: CGSize {
            switch self {
            case .story: CGSize(width: 360, height: 640)
            case .portrait: CGSize(width: 360, height: 450)
            case .square: CGSize(width: 360, height: 360)
            }
        }
        var title: LocalizedStringKey {
            switch self {
            case .story: return "Story"
            case .portrait: return "Portrait"
            case .square: return "Square"
            }
        }
    }

    enum Preset: String, CaseIterable, Identifiable {
        case minimal, athletic, glass, editorial, darksport, data, milestone
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .minimal: "Stripped Minimal"
            case .athletic: "Athletic Bold"
            case .glass: "Glass"
            case .editorial: "Editorial"
            case .darksport: "Dark Sport"
            case .data: "Performance Data"
            case .milestone: "Milestone"
            }
        }
    }

    enum Mode: String, CaseIterable, Identifiable {
        case hero, data, progress
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .hero: return "Hero"
            case .data: return "Data"
            case .progress: return "Progress"
            }
        }
    }

    enum Ink: String, CaseIterable { case auto, light, dark }
    enum Align: String, CaseIterable { case leading, center, trailing }
    enum Background: String, CaseIterable { case gradient, photo, none }

    var format = Format.story
    var preset = Preset.athletic
    var mode = Mode.hero
    var keys: [String] = []
    var hero: String?
    var accent = Theme.accent
    var ink = Ink.auto
    var align = Align.leading
    var branding = true
    var background = Background.gradient
    var darken = true
    var photoZoom: CGFloat = 1
    var photoOffset: CGSize = .zero
}

// MARK: - Editor

/// Social Studio editor: live preview of the card, template/format/mode/stat pickers, photo background, and export
/// (share sheet, save to Photos, copy transparent overlay). Port of web /studio/edit.
struct MoreStudioEditorView: View {
    let source: MoreShareSource

    @State private var activity: MoreShareActivity?
    @State private var loadError: String?
    @State private var design = MoreShareDesign()
    @State private var photo: UIImage?
    @State private var photoItem: PhotosPickerItem?
    @State private var range = "week"
    @State private var compare = true
    @State private var shareFile: MoreShareFile?
    @State private var busy = false
    @State private var showStats = false
    @State private var dragStart: CGSize?

    private struct RangeOption: Identifiable { let key: String; let title: LocalizedStringKey; var id: String { key } }

    private static let ranges: [RangeOption] = [
        RangeOption(key: "week", title: "This week"), RangeOption(key: "lastWeek", title: "Last week"),
        RangeOption(key: "month", title: "This month"), RangeOption(key: "lastMonth", title: "Last month"),
        RangeOption(key: "d30", title: "Last 30 days"), RangeOption(key: "d90", title: "Last 90 days"),
    ]

    private var isProgress: Bool { if case .progress = source { return true }; return false }

    var body: some View {
        Group {
            if let activity {
                editor(activity)
            } else if let loadError {
                ContentUnavailableView("Nothing to share", systemImage: "photo.badge.exclamationmark", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(activity?.title ?? String(localized: "Social Studio"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(range)-\(compare)") { await load() }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    photo = img
                    design.background = .photo
                    design.photoZoom = 1
                    design.photoOffset = .zero
                    if design.ink == .dark { design.ink = .auto }
                }
            }
        }
        .sheet(item: $shareFile) { f in MoreActivitySheet(items: [f.url]).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showStats) {
            if let activity { MoreStatPicker(activity: activity, design: $design).presentationDetents([.medium, .large]) }
        }
    }

    @ViewBuilder
    private func editor(_ a: MoreShareActivity) -> some View {
        let modes = availableModes(a)
        List {
            Section {
                MoreCardPreview(activity: a, design: design, photo: photo)
                    .frame(maxWidth: .infinity)
                    .gesture(photoDrag, isEnabled: design.background == .photo)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .accessibilityLabel("Card preview")
            } footer: {
                if design.background == .photo { Text("Drag the preview to move your photo.").frame(maxWidth: .infinity) }
            }

            if isProgress {
                Section("Period") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Self.ranges) { r in
                                if range == r.key {
                                    Button { range = r.key } label: { Text(r.title).font(.subheadline.weight(.semibold)) }
                                        .buttonStyle(.glassProminent)
                                } else {
                                    Button { range = r.key } label: { Text(r.title).font(.subheadline.weight(.semibold)) }
                                        .buttonStyle(.glass)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    Toggle("Compare with previous period", isOn: $compare)
                    if a.metrics.isEmpty { Text("No training in this period yet.").foregroundStyle(.secondary) }
                }
            }

            Section("Template") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(MoreShareDesign.Preset.allCases) { p in
                            Button {
                                design.preset = p
                                UISelectionFeedbackGenerator().selectionChanged()
                            } label: {
                                VStack(spacing: 6) {
                                    MoreShareCard(activity: a, design: { var d = design; d.preset = p; d.format = .portrait; return d }(), photo: photo)
                                        .scaleEffect(0.25, anchor: .topLeading)
                                        .frame(width: 90, height: 112.5, alignment: .topLeading)
                                        .clipShape(.rect(cornerRadius: 10, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(design.preset == p ? Theme.accent : .clear, lineWidth: 3))
                                        .allowsHitTesting(false)
                                    Text(p.title).font(.caption2.weight(.medium)).lineLimit(1).frame(width: 90)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if modes.count > 1 {
                    Picker("Layout", selection: $design.mode) {
                        ForEach(modes) { m in Text(m.title).tag(m) }
                    }
                    .pickerStyle(.segmented)
                }
                Picker("Format", selection: $design.format) {
                    ForEach(MoreShareDesign.Format.allCases) { f in Text(f.title).tag(f) }
                }
                .pickerStyle(.segmented)
                Button { showStats = true } label: {
                    LabeledContent("Stats", value: "\(design.keys.count)")
                }
                .foregroundStyle(.primary)
            }

            Section("Background") {
                Picker("Background", selection: $design.background) {
                    Text("Colour").tag(MoreShareDesign.Background.gradient)
                    Text("Photo").tag(MoreShareDesign.Background.photo)
                    Text("None").tag(MoreShareDesign.Background.none)
                }
                .pickerStyle(.segmented)
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(photo == nil ? "Choose a photo" : "Change photo", systemImage: "photo.on.rectangle")
                }
                if design.background == .photo && photo != nil {
                    HStack {
                        Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                        Slider(value: $design.photoZoom, in: 1...3)
                        Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
                    }
                    Toggle("Darken behind text", isOn: $design.darken)
                }
                if design.background == .none {
                    Text("Transparent: paste it on any photo as a sticker.").font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section("Style") {
                ColorPicker("Accent", selection: $design.accent, supportsOpacity: false)
                Picker("Text colour", selection: $design.ink) {
                    Text("Auto").tag(MoreShareDesign.Ink.auto)
                    Text("White").tag(MoreShareDesign.Ink.light)
                    Text("Dark").tag(MoreShareDesign.Ink.dark)
                }
                Picker("Alignment", selection: $design.align) {
                    Image(systemName: "text.alignleft").tag(MoreShareDesign.Align.leading).accessibilityLabel("Left")
                    Image(systemName: "text.aligncenter").tag(MoreShareDesign.Align.center).accessibilityLabel("Centre")
                    Image(systemName: "text.alignright").tag(MoreShareDesign.Align.trailing).accessibilityLabel("Right")
                }
                .pickerStyle(.segmented)
                Toggle("FORMA branding", isOn: $design.branding)
            }
        }
        .coachFloatingButtonHidden()
        .safeAreaInset(edge: .bottom) { actionBar(a) }
    }

    private var photoDrag: some Gesture {
        DragGesture()
            .onChanged { v in
                let start = dragStart ?? design.photoOffset
                if dragStart == nil { dragStart = start }
                design.photoOffset = CGSize(width: start.width + v.translation.width / MoreCardPreview.scale, height: start.height + v.translation.height / MoreCardPreview.scale)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func actionBar(_ a: MoreShareActivity) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button { share(a) } label: {
                    Label("Share", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("studio.share")
                Button { instagram(a) } label: { Image(systemName: "camera.aperture").font(.headline).padding(.vertical, 4) }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Instagram Stories")
                    .accessibilityIdentifier("studio.instagram")
                Button { save(a) } label: { Image(systemName: "square.and.arrow.down").font(.headline).padding(.vertical, 4) }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Save to Photos")
                Button { copyOverlay(a) } label: { Image(systemName: "doc.on.doc").font(.headline).padding(.vertical, 4) }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Copy overlay")
            }
            .controlSize(.large)
            .disabled(busy)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func availableModes(_ a: MoreShareActivity) -> [MoreShareDesign.Mode] {
        var m: [MoreShareDesign.Mode] = [.hero]
        if !a.isAchievement || a.metrics.count > 1 { m.append(.data) }
        if !a.compareRows.isEmpty { m.append(.progress) }
        return m
    }

    // MARK: loading

    private func load() async {
        loadError = nil
        do {
            let a: MoreShareActivity?
            switch source {
            case .workout(let id):
                let recap = try await API.shared.get("/api/workouts/\(id)/summary", as: MoreRecap.self)
                a = MoreShareBuilder.workout(recap)
            case .run(let id):
                let run = try await API.shared.get("/api/runs/\(id)", as: MoreRunDetail.self)
                a = MoreShareBuilder.run(run)
            case .hoops(let row):
                a = MoreShareBuilder.hoops(row)
            case .meal(let date, let meal):
                let day = try await API.shared.get("/api/nutrition/diary?date=\(date)", as: MoreDiaryDay.self)
                a = MoreShareBuilder.meal(date, meal, day)
            case .foodDay(let date):
                let day = try await API.shared.get("/api/nutrition/diary?date=\(date)", as: MoreDiaryDay.self)
                a = MoreShareBuilder.foodDay(day)
            case .achievement(let ach):
                a = MoreShareBuilder.achievement(ach)
            case .progress(let kind):
                let today = DateOnly.today
                let r = MoreStudioDates.range(range, today: today, sundayFirst: MoreStudioDates.sundayFirst, compare: compare)
                var q = "from=\(r.from)&to=\(r.to)&tz=\(TimeZone.current.secondsFromGMT() / 60)&weekStart=\(MoreStudioDates.sundayFirst ? "sun" : "mon")"
                if let cf = r.compareFrom, let ct = r.compareTo { q += "&compareFrom=\(cf)&compareTo=\(ct)" }
                let progress = try await API.shared.get("/api/social/progress?\(q)", as: MoreProgress.self)
                a = MoreShareBuilder.progress(kind, progress)
            }
            guard let a else {
                loadError = String(localized: "There's nothing logged here to share yet.")
                return
            }
            apply(a)
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            if activity == nil { loadError = error.localizedDescription } else { Toaster.shared.show(error.localizedDescription, error: true) }
        }
    }

    /// Keeps the user's choices when the data refreshes (e.g. a new period); resets stats only when they no longer exist.
    private func apply(_ a: MoreShareActivity) {
        let first = activity == nil
        activity = a
        let available = Set(a.metrics.map(\.key))
        if first || design.keys.isEmpty || !design.keys.allSatisfy(available.contains) {
            design.keys = a.metrics.filter(\.primary).map(\.key)
            if design.keys.isEmpty { design.keys = Array(a.metrics.prefix(3).map(\.key)) }
            design.hero = a.metrics.first(where: \.hero)?.key ?? design.keys.first
        }
        if let h = design.hero, !available.contains(h) { design.hero = design.keys.first }
        if first {
            design.accent = MoreSport.tint(a.sport)
            if a.isAchievement { design.preset = .milestone }
        }
        if !availableModes(a).contains(design.mode) { design.mode = .hero }
    }

    // MARK: export

    private func render(_ a: MoreShareActivity, transparent: Bool) -> Data? {
        var d = design
        if transparent { d.background = .none }
        let card = MoreShareCard(activity: a, design: d, photo: transparent ? nil : photo)
        let r = ImageRenderer(content: card)
        r.scale = 3
        r.isOpaque = d.background != .none
        return r.uiImage?.pngData()
    }

    private func fileName(_ a: MoreShareActivity) -> String {
        let safe = a.title.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        return "forma-\(safe.isEmpty ? "story" : safe.lowercased()).png"
    }

    private func share(_ a: MoreShareActivity) {
        guard let png = render(a, transparent: false) else { Toaster.shared.show("The image couldn't be created.", error: true); return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName(a))
        do {
            try png.write(to: url, options: .atomic)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            shareFile = MoreShareFile(url: url)
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }

    private func save(_ a: MoreShareActivity) {
        guard let png = render(a, transparent: false) else { Toaster.shared.show("The image couldn't be created.", error: true); return }
        busy = true
        Task {
            defer { busy = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                Toaster.shared.show("Allow FORMA to add photos in Settings to save cards.", error: true)
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
                }
                Toaster.shared.show("Saved to Photos")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
            }
        }
    }

    /// Instagram Stories: a transparent card goes in as a movable sticker; a full story card as the background; other
    /// formats as a sticker on a dark backdrop.
    private func instagram(_ a: MoreShareActivity) {
        let transparent = design.background == .none
        guard let png = render(a, transparent: transparent) else { Toaster.shared.show("The image couldn't be created.", error: true); return }
        let asBackground = !transparent && design.format == .story
        switch ShareExport.instagramStories(sticker: asBackground ? nil : png, background: asBackground ? png : nil) {
        case .opened: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .copiedSticker: Toaster.shared.show("Copied! Open Instagram Stories, pick your photo and paste.")
        case .notInstalled:
            Toaster.shared.show("Instagram isn't installed. Use Share instead.", error: true)
            share(a)
        }
    }

    private func copyOverlay(_ a: MoreShareActivity) {
        guard let png = render(a, transparent: true) else { Toaster.shared.show("The image couldn't be created.", error: true); return }
        UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Toaster.shared.show("Copied! Open Instagram Stories, pick your photo and paste.")
    }
}

/// Choose which stats appear and which one is the big number.
private struct MoreStatPicker: View {
    let activity: MoreShareActivity
    @Binding var design: MoreShareDesign
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(activity.metrics) { m in
                        HStack {
                            Button {
                                if let i = design.keys.firstIndex(of: m.key) {
                                    design.keys.remove(at: i)
                                    if design.hero == m.key { design.hero = design.keys.first }
                                } else {
                                    design.keys.append(m.key)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: design.keys.contains(m.key) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(design.keys.contains(m.key) ? Theme.accent : .secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(m.label).foregroundStyle(.primary)
                                        Text(m.value + (m.unit.map { " \($0)" } ?? "")).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.borderless)
                            Spacer()
                            Button {
                                design.hero = m.key
                                if !design.keys.contains(m.key) { design.keys.insert(m.key, at: 0) }
                            } label: {
                                Image(systemName: design.hero == m.key ? "star.fill" : "star")
                                    .foregroundStyle(design.hero == m.key ? Theme.waiting : .secondary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Use as big number")
                        }
                    }
                } footer: {
                    Text("Tap to show or hide a stat; the star picks the big number.")
                }
            }
            .navigationTitle("Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: - Preview

private struct MoreCardPreview: View {
    let activity: MoreShareActivity
    let design: MoreShareDesign
    let photo: UIImage?
    static let scale: CGFloat = 0.78

    var body: some View {
        let size = design.format.size
        MoreShareCard(activity: activity, design: design, photo: photo)
            .scaleEffect(Self.scale, anchor: .topLeading)
            .frame(width: size.width * Self.scale, height: size.height * Self.scale, alignment: .topLeading)
            .background {
                // Checkerboard hint for transparent overlays.
                if design.background == .none {
                    Rectangle().fill(Color.gray.opacity(0.35))
                }
            }
            .clipShape(.rect(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            .animation(.snappy, value: design.format)
    }
}

// MARK: - The card (drawn the same for preview and export)

struct MoreShareCard: View {
    let activity: MoreShareActivity
    let design: MoreShareDesign
    let photo: UIImage?

    private var size: CGSize { design.format.size }
    private var compact: Bool { design.format != .story }
    private var accent: Color { design.accent }

    private var ink: Color {
        switch design.ink {
        case .light: .white
        case .dark: Color(red: 0.07, green: 0.07, blue: 0.09)
        case .auto: design.preset == .editorial && design.background == .gradient ? Color(red: 0.1, green: 0.09, blue: 0.08) : .white
        }
    }

    private var hAlign: HorizontalAlignment { design.align == .center ? .center : design.align == .trailing ? .trailing : .leading }
    private var tAlign: TextAlignment { design.align == .center ? .center : design.align == .trailing ? .trailing : .leading }
    private var frameAlign: Alignment { design.align == .center ? .center : design.align == .trailing ? .trailing : .leading }
    private var upper: Bool { design.preset == .athletic || design.preset == .darksport }

    private func font(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        switch design.preset {
        case .minimal: .system(size: size, weight: weight == .black ? .bold : .semibold)
        case .athletic: ShareFont.display(size * 1.12, .heavy)
        case .glass: .system(size: size, weight: weight, design: .rounded)
        case .editorial: .system(size: size, weight: weight == .black ? .bold : .regular, design: .serif)
        case .darksport: ShareFont.display(size * 1.12, .bold)
        case .data: .system(size: size, weight: weight == .black ? .bold : .medium, design: .monospaced)
        case .milestone: .system(size: size, weight: .heavy, design: .rounded)
        }
    }

    private func up(_ s: String) -> String { upper ? s.uppercased() : s }

    /// Small tracked labels: the share display face on the sporty presets (matches the run stickers), else SF.
    private func labelFont(_ size: CGFloat) -> Font {
        upper ? ShareFont.display(size * 1.25, .semibold) : .system(size: size, weight: .bold)
    }

    private var heroMetric: MoreShareMetric? {
        let chosen = activity.metrics.filter { design.keys.contains($0.key) }
        return activity.metrics.first { $0.key == design.hero } ?? chosen.first ?? activity.metrics.first
    }

    private var others: [MoreShareMetric] {
        let ordered = design.keys.compactMap { k in activity.metrics.first { $0.key == k } }
        return ordered.filter { $0.key != heroMetric?.key }
    }

    var body: some View {
        ZStack {
            background
            VStack(alignment: hAlign, spacing: 0) {
                header
                Spacer(minLength: 12)
                Group {
                    switch design.mode {
                    case .hero: heroLayout
                    case .data: dataLayout
                    case .progress: progressLayout
                    }
                }
                .frame(maxWidth: .infinity, alignment: frameAlign)
                if design.branding {
                    Text(verbatim: "FORMA")
                        .font(ShareFont.display(13, .heavy)).tracking(4)
                        .foregroundStyle(ink.opacity(0.75))
                        .frame(maxWidth: .infinity, alignment: frameAlign)
                        .padding(.top, compact ? 12 : 22)
                }
            }
            .padding(compact ? 22 : 28)
            .padding(.vertical, compact ? 0 : 18)
            .foregroundStyle(ink)
            .multilineTextAlignment(tAlign)
            .shadow(color: design.background == .photo ? .black.opacity(0.35) : .clear, radius: 6, y: 1)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.colorScheme, .light)
    }

    // MARK: background

    @ViewBuilder private var background: some View {
        switch design.background {
        case .none:
            Color.clear
        case .photo:
            if let photo {
                ZStack {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(design.photoZoom)
                        .offset(design.photoOffset)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                    if design.darken {
                        LinearGradient(colors: [.black.opacity(0.45), .clear, .clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                    }
                }
            } else {
                presetBackground
            }
        case .gradient:
            presetBackground
        }
    }

    @ViewBuilder private var presetBackground: some View {
        switch design.preset {
        case .minimal:
            LinearGradient(colors: [Color(white: 0.07), Color(white: 0.17)], startPoint: .top, endPoint: .bottom)
        case .athletic:
            ZStack {
                LinearGradient(colors: [accent, Color(white: 0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.white.opacity(0.06)).frame(width: 120).rotationEffect(.degrees(20)).offset(x: 120)
            }
        case .glass:
            ZStack {
                LinearGradient(colors: [accent.opacity(0.95), Color(red: 0.36, green: 0.27, blue: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(.white.opacity(0.18)).frame(width: 260).offset(x: -110, y: -170).blur(radius: 30)
                Circle().fill(accent.opacity(0.6)).frame(width: 240).offset(x: 120, y: 200).blur(radius: 40)
            }
        case .editorial:
            Color(red: 0.96, green: 0.94, blue: 0.9)
        case .darksport:
            ZStack(alignment: .leading) {
                Color(white: 0.03)
                Rectangle().fill(accent).frame(width: 6)
            }
        case .data:
            LinearGradient(colors: [Color(red: 0.04, green: 0.07, blue: 0.13), Color(red: 0.07, green: 0.12, blue: 0.2)], startPoint: .top, endPoint: .bottom)
        case .milestone:
            RadialGradient(colors: [accent, Color(white: 0.05)], center: .center, startRadius: 10, endRadius: 420)
        }
    }

    // MARK: header

    private var header: some View {
        VStack(alignment: hAlign, spacing: 6) {
            Text(up(activity.subtitle ?? MoreSport.name(activity.sport)))
                .font(labelFont(11)).tracking(2)
                .foregroundStyle(design.preset == .editorial || design.background != .gradient ? ink.opacity(0.8) : accent == ink ? ink : accentOnDark)
                .lineLimit(1)
            Text(up(activity.title))
                .font(font(compact ? 26 : 32, .black))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(activity.dateLabel)
                .font(.system(size: 13, weight: .medium))
                .opacity(0.75)
            if !activity.tags.isEmpty && !compact {
                HStack(spacing: 6) {
                    ForEach(activity.tags.prefix(3), id: \.self) { t in
                        Text(up(t)).font(.system(size: 10, weight: .bold)).tracking(1)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .overlay(Capsule().stroke(ink.opacity(0.5), lineWidth: 1))
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: frameAlign)
    }

    /// The accent on dark presets, lifted a little so it reads on black.
    private var accentOnDark: Color { design.preset == .athletic ? .white.opacity(0.85) : accent }

    // MARK: layouts

    @ViewBuilder private var heroLayout: some View {
        VStack(alignment: hAlign, spacing: compact ? 12 : 18) {
            if !activity.route.isEmpty && !compact {
                MoreRouteShape(points: activity.route)
                    .stroke(design.preset == .editorial ? accent : ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .frame(height: 170)
                    .padding(.bottom, 6)
            }
            if let h = heroMetric {
                if design.preset == .milestone {
                    VStack(spacing: 4) {
                        Image(systemName: "medal.fill").font(.system(size: 26)).foregroundStyle(ink)
                        bigValue(h, size: compact ? 54 : 70)
                        Text(h.label).font(.system(size: 13, weight: .semibold)).opacity(0.85)
                    }
                    .padding(26)
                    .background(Circle().stroke(ink.opacity(0.85), lineWidth: 3).padding(-6))
                    .frame(maxWidth: .infinity)
                } else {
                    VStack(alignment: hAlign, spacing: 2) {
                        Text(up(h.label)).font(.system(size: 12, weight: .bold)).tracking(1.5).opacity(0.8)
                        bigValue(h, size: compact ? 64 : 88)
                        if let d = h.detail { Text(d).font(.system(size: 13, weight: .medium)).opacity(0.8).lineLimit(2) }
                    }
                }
            }
            if let cap = activity.achievementCaption, heroMetric?.detail != cap, !cap.isEmpty {
                Text(cap).font(.system(size: 13, weight: .medium)).opacity(0.85).lineLimit(3)
            }
            let rest = Array(others.prefix(3))
            if !rest.isEmpty {
                HStack(alignment: .top, spacing: 18) {
                    ForEach(rest) { m in statBlock(m, size: compact ? 20 : 24) }
                }
                .padding(design.preset == .glass ? 14 : 0)
                .background {
                    if design.preset == .glass { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.16)) }
                }
            }
        }
    }

    @ViewBuilder private var dataLayout: some View {
        let shown = design.keys.compactMap { k in activity.metrics.first { $0.key == k } }
        VStack(alignment: hAlign, spacing: compact ? 10 : 16) {
            // Plain stacks, not a lazy grid: ImageRenderer draws only non-lazy views.
            let cells = Array(shown.prefix(compact ? 4 : 6))
            VStack(alignment: .leading, spacing: compact ? 8 : 14) {
                ForEach(Array(stride(from: 0, to: cells.count, by: 2)), id: \.self) { i in
                    HStack(alignment: .top, spacing: 12) {
                        statBlock(cells[i], size: compact ? 20 : 24).frame(maxWidth: .infinity, alignment: frameAlign)
                        if i + 1 < cells.count {
                            statBlock(cells[i + 1], size: compact ? 20 : 24).frame(maxWidth: .infinity, alignment: frameAlign)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
            }
            if let chart = activity.charts.first, !compact || activity.breakdown.isEmpty {
                MoreShareChartView(chart: chart, ink: ink, accent: design.preset == .editorial || design.preset == .data ? accent : ink)
                    .frame(height: compact ? 70 : 110)
            }
            if !activity.breakdown.isEmpty && !(compact && activity.charts.first != nil) {
                VStack(alignment: .leading, spacing: 6) {
                    if let t = activity.breakdownTitle { Text(up(t)).font(.system(size: 11, weight: .bold)).tracking(1.5).opacity(0.75) }
                    ForEach(activity.breakdown.prefix(compact ? 3 : 6), id: \.key) { r in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(r.label).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Spacer()
                                Text(r.value + (r.unit.map { " \($0)" } ?? "")).font(font(14, .bold)).monospacedDigit()
                            }
                            if let ratio = r.ratio {
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(ink.opacity(0.18))
                                        Capsule().fill(design.preset == .editorial ? accent : ink.opacity(0.85)).frame(width: g.size.width * max(0, min(1, ratio)))
                                    }
                                }
                                .frame(height: 4)
                            }
                        }
                    }
                }
                .padding(design.preset == .glass ? 14 : 0)
                .background {
                    if design.preset == .glass { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.16)) }
                }
            }
        }
    }

    @ViewBuilder private var progressLayout: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            Text(up(String(localized: "Compared with last time"))).font(.system(size: 11, weight: .bold)).tracking(1.5).opacity(0.8)
            if let against = activity.compareAgainst { Text(against).font(.system(size: 13, weight: .medium)).opacity(0.8).lineLimit(2) }
            ForEach(activity.compareRows.prefix(compact ? 3 : 5), id: \.key) { r in
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.label).font(.system(size: 12, weight: .semibold)).opacity(0.75)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(r.before).font(font(16, .bold)).opacity(0.6)
                        Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)).opacity(0.6)
                        Text(r.now).font(font(compact ? 22 : 26, .black))
                        Spacer(minLength: 4)
                        if !r.delta.isEmpty {
                            Text(r.delta).font(.system(size: 12, weight: .bold))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Capsule().fill(r.trend > 0 ? Theme.ok.opacity(0.9) : r.trend < 0 ? Color.white.opacity(0.25) : Color.white.opacity(0.15)))
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
        }
        .padding(design.preset == .glass ? 14 : 0)
        .background {
            if design.preset == .glass { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.16)) }
        }
    }

    private func bigValue(_ m: MoreShareMetric, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(m.value).font(font(size, .black)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
            if let u = m.unit { Text(u).font(font(size * 0.3, .bold)).opacity(0.85) }
        }
    }

    private func statBlock(_ m: MoreShareMetric, size: CGFloat) -> some View {
        VStack(alignment: hAlign, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(m.value).font(font(size, .black)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                if let u = m.unit { Text(u).font(font(size * 0.5, .bold)).opacity(0.8).lineLimit(1) }
            }
            Text(up(m.label)).font(labelFont(10)).tracking(1).opacity(0.75).lineLimit(1)
        }
    }
}

/// Bars or a line from real values (never a screenshot).
private struct MoreShareChartView: View {
    let chart: MoreShareChart
    let ink: Color
    let accent: Color

    private var normalized: [Double] {
        let values = chart.points.map(\.value)
        guard let maxV = values.max(), maxV > 0 else { return values.map { _ in 0 } }
        if chart.invert, let minV = values.filter({ $0 > 0 }).min() { return values.map { $0 > 0 ? minV / $0 : 0 } }
        let top = chart.maxValue ?? maxV
        return values.map { min(1, $0 / top) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chart.label.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.2).opacity(0.75)
            if chart.line {
                GeometryReader { g in
                    let n = normalized
                    Path { p in
                        for (i, v) in n.enumerated() {
                            let x = n.count > 1 ? g.size.width * CGFloat(i) / CGFloat(n.count - 1) : g.size.width / 2
                            let y = g.size.height * (1 - CGFloat(v))
                            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            } else {
                let n = normalized
                HStack(alignment: .bottom, spacing: chart.points.count > 14 ? 2 : 5) {
                    ForEach(Array(chart.points.enumerated()), id: \.offset) { i, pt in
                        VStack(spacing: 3) {
                            GeometryReader { g in
                                VStack {
                                    Spacer(minLength: 0)
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(pt.highlight ? accent : ink.opacity(0.55))
                                        .frame(height: max(2, g.size.height * CGFloat(i < n.count ? n[i] : 0)))
                                }
                            }
                            if chart.points.count <= 10 {
                                Text(pt.label).font(.system(size: 8, weight: .semibold)).opacity(0.7).lineLimit(1).minimumScaleFactor(0.6)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A GPS track fitted into the frame (longitude scaled by latitude so the shape isn't stretched).
private struct MoreRouteShape: Shape {
    let points: [(Double, Double)]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard points.count >= 2 else { return p }
        let lats = points.map(\.0), lons = points.map(\.1)
        guard let minLat = lats.min(), let maxLat = lats.max(), let minLon = lons.min(), let maxLon = lons.max() else { return p }
        let k = cos((minLat + maxLat) / 2 * .pi / 180)
        let w = max((maxLon - minLon) * k, 1e-9), h = max(maxLat - minLat, 1e-9)
        let s = min(rect.width / w, rect.height / h)
        let ox = rect.minX + (rect.width - w * s) / 2, oy = rect.minY + (rect.height - h * s) / 2
        for (i, pt) in points.enumerated() {
            let x = ox + (pt.1 - minLon) * k * s
            let y = oy + (maxLat - pt.0) * s
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}
