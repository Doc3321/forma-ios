import PhotosUI
import SwiftUI
import UIKit

// MARK: - Private image loading

/// Progress photos are private: their bytes come through the API session (cookie), never a public URL.
@MainActor
final class BodyPhotoCache {
    static let shared = BodyPhotoCache()
    private let cache = NSCache<NSString, UIImage>()

    init() { cache.countLimit = 80 }

    func image(_ id: String) -> UIImage? { cache.object(forKey: id as NSString) }

    func load(_ id: String) async -> UIImage? {
        if let hit = image(id) { return hit }
        do {
            let data = try await API.shared.send(API.shared.request("GET", "/api/body/photos/\(id)/content"))
            guard let img = UIImage(data: data) else { return nil }
            cache.setObject(img, forKey: id as NSString)
            return img
        } catch {
            return nil
        }
    }

    func forget(_ id: String) { cache.removeObject(forKey: id as NSString) }
}

struct BodyPhotoImage: View {
    let id: String
    var contentMode: ContentMode = .fill
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Rectangle().fill(Color(.tertiarySystemFill))
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else if failed {
                Image(systemName: "photo").font(.title2).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .task(id: id) {
            image = BodyPhotoCache.shared.image(id)
            if image == nil {
                image = await BodyPhotoCache.shared.load(id)
                failed = image == nil
            }
        }
    }
}

enum BodyPhotoPose: String, CaseIterable, Identifiable {
    case front = "Front", side = "Side", back = "Back", other = "Other"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .front: String(localized: "Front")
        case .side: String(localized: "Side")
        case .back: String(localized: "Back")
        case .other: String(localized: "Other")
        }
    }
    static func label(_ raw: String) -> String { BodyPhotoPose(rawValue: raw)?.label ?? raw }
}

/// A picked image waiting for pose and date before upload.
private struct BodyPendingPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
    let data: Data
}

private struct BodyViewerTarget: Identifiable {
    let id: String
}

private struct BodyPhotoMonth: Identifiable {
    let label: String
    var items: [BodyPhoto]
    var id: String { label }
}

// MARK: - Photos screen

/// Private progress photos: add from the library or camera, browse by month, compare two (slider or side by side).
struct BodyPhotosView: View {
    @State private var photos = Resource<[BodyPhoto]>("/api/body/photos")
    @State private var weights = Resource<[BodyMeasurement]>("/api/body/measurements?type=Weight")
    @State private var pose = "all"
    @State private var picked: [String] = []
    @State private var sideBySide = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var showLibrary = false
    @State private var showCamera = false
    @State private var pending: BodyPendingPhoto?
    @State private var preparing = false
    @State private var viewer: BodyViewerTarget?

    private var all: [BodyPhoto] { photos.value ?? [] }
    private var shown: [BodyPhoto] { all.filter { pose == "all" || $0.pose == pose } }

    /// The two picked photos, or by default the first and latest of the current filter; oldest first.
    private var pair: [BodyPhoto] {
        let chosen = shown.filter { picked.contains($0.id) }
        let list: [BodyPhoto]
        if chosen.count == 2 { list = chosen }
        else if shown.count >= 2, let first = shown.last, let last = shown.first { list = [first, last] }
        else { list = [] }
        return list.sorted { $0.takenOn < $1.takenOn }
    }

    private var months: [BodyPhotoMonth] {
        var groups: [BodyPhotoMonth] = []
        for p in shown {
            let label = TodayDay.date(p.takenOn).formatted(.dateTime.month(.wide).year())
            if let lastLabel = groups.last?.label, lastLabel == label { groups[groups.count - 1].items.append(p) }
            else { groups.append(BodyPhotoMonth(label: label, items: [p])) }
        }
        return groups
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Label("Private. Only you can ever see them.", systemImage: "lock.fill")
                    .font(.footnote).foregroundStyle(.secondary)

                if let error = photos.error, photos.value == nil { ErrorBanner(text: error) }

                if !all.isEmpty { poseFilter }

                if pair.count == 2 { compareSection(pair[0], pair[1]) }

                if photos.value == nil && photos.error == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                } else if all.isEmpty {
                    ContentUnavailableView {
                        Label("No photos yet", systemImage: "camera")
                    } description: {
                        Text("Progress photos you add will show up here. Same pose, same light, every few weeks.")
                    } actions: {
                        addMenu(label: Label("Add photo", systemImage: "camera")).buttonStyle(.glassProminent)
                    }
                } else {
                    ForEach(months) { month in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(month.label).font(.headline)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                                ForEach(month.items) { photo in thumbnail(photo) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Progress photos")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                addMenu(label: Group { if preparing { ProgressView() } else { Image(systemName: "camera") } })
                    .accessibilityLabel(Text("Add photo"))
                    .accessibilityIdentifier("photos.add")
            }
        }
        .photosPicker(isPresented: $showLibrary, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) {
            guard let item = pickerItem else { return }
            pickerItem = nil
            preparing = true
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                preparing = false
                if let data, let img = UIImage(data: data) { prepare(img) } else { Toaster.shared.show(String(localized: "Couldn't read that photo."), error: true) }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            BodyCameraPicker { img in prepare(img) }.ignoresSafeArea()
        }
        .sheet(item: $pending) { p in BodyUploadSheet(pending: p, defaultPose: pose == "all" ? "Front" : pose) }
        .sheet(item: $viewer) { v in
            BodyPhotoViewer(photos: shown, startId: v.id) { deleted in picked.removeAll { $0 == deleted } }
        }
        .live(every: 120) {
            await photos.load()
            await weights.load()
        }
    }

    private func addMenu<L: View>(label: L) -> some View {
        Menu {
            Button("Choose from library", systemImage: "photo.on.rectangle") { showLibrary = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take photo", systemImage: "camera") { showCamera = true }
            }
        } label: { label }
        .disabled(preparing)
    }

    private func prepare(_ img: UIImage) {
        guard let data = Self.jpeg(img) else { Toaster.shared.show(String(localized: "Couldn't read that photo."), error: true); return }
        pending = BodyPendingPhoto(image: img, data: data)
    }

    /// Longest side 2000 px, JPEG 85%, orientation baked in (the API keeps the bytes as sent; limit 10 MB).
    static func jpeg(_ image: UIImage) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, 2000 / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return resized.jpegData(compressionQuality: 0.85)
    }

    // MARK: filter

    private var poseFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(String(localized: "All"), value: "all")
                ForEach(BodyPhotoPose.allCases.filter { p in all.contains { $0.pose == p.rawValue } }) { p in chip(p.label, value: p.rawValue) }
            }
        }
    }

    private func chip(_ title: String, value: String) -> some View {
        Button { pose = value } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(pose == value ? Color.white : Color.primary)
                .background(pose == value ? Theme.accent : Color(.tertiarySystemFill), in: .capsule)
        }
        .buttonStyle(.plain)
    }

    // MARK: compare

    private func weightNear(_ day: String) -> Double? {
        var best: BodyMeasurement?
        var gap = 8
        for m in (weights.value ?? []) where m.type == "Weight" {
            let g = TodayDay.daysBetween(day, m.measuredOn)
            if g < gap { best = m; gap = g }
        }
        return best?.value
    }

    @ViewBuilder private func compareSection(_ before: BodyPhoto, _ after: BodyPhoto) -> some View {
        let wb = weightNear(before.takenOn)
        let wa = weightNear(after.takenOn)
        let delta: Double? = (wa ?? 0) != 0 && (wb ?? 0) != 0 ? Units.fromKg((wa ?? 0) - (wb ?? 0)) : nil
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(picked.count == 2 ? "Compare" : "First vs latest").font(.title3.weight(.bold))
                Spacer()
                Picker("View", selection: $sideBySide) {
                    Image(systemName: "slider.horizontal.below.rectangle").tag(false).accessibilityLabel(Text("Slider"))
                    Image(systemName: "rectangle.split.2x1").tag(true).accessibilityLabel(Text("Side by side"))
                }
                .pickerStyle(.segmented)
                .frame(width: 110)
            }
            if sideBySide {
                HStack(spacing: 8) {
                    sideImage(before, label: String(localized: "Before"))
                    sideImage(after, label: String(localized: "After"))
                }
            } else {
                BodyCompareSlider(before: before, after: after)
            }
            HStack(spacing: 8) {
                StatTile(value: "\(TodayDay.daysBetween(before.takenOn, after.takenOn))", label: String(localized: "days apart"))
                StatTile(value: delta.map { d in (d > 0 ? "+" : d < 0 ? "−" : "") + Units.trim(abs(d), 1) + " " + Units.weightUnit } ?? "—",
                         label: String(localized: "Weight"), tint: (delta ?? 0) < 0 ? Theme.accent : .primary)
            }
            if shown.count > 2 {
                Text("Tap the circle on two photos to compare them.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
        }
    }

    private func sideImage(_ photo: BodyPhoto, label: String) -> some View {
        BodyPhotoImage(id: photo.id)
            .aspectRatio(3 / 4, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
            .overlay(alignment: .topLeading) {
                Text("\(label) · \(TodayDay.short(photo.takenOn))")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                    .padding(8)
            }
    }

    // MARK: grid

    private func thumbnail(_ photo: BodyPhoto) -> some View {
        let index = picked.firstIndex(of: photo.id)
        return Button { viewer = BodyViewerTarget(id: photo.id) } label: {
            BodyPhotoImage(id: photo.id)
                .aspectRatio(3 / 4, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Text("\(TodayDay.short(photo.takenOn)) · \(BodyPhotoPose.label(photo.pose))")
                        .font(.caption2.weight(.medium)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .bottom, endPoint: .top))
                        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
                }
                .overlay {
                    if index != nil { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3) }
                }
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button { togglePick(photo) } label: {
                ZStack {
                    Circle().fill(index != nil ? Theme.accent : Color.black.opacity(0.25))
                    Circle().strokeBorder(.white, lineWidth: 2)
                    if let index { Text("\(index + 1)").font(.caption.weight(.bold)).foregroundStyle(.white) }
                }
                .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .padding(6)
            .accessibilityLabel(Text("Compare"))
            .accessibilityAddTraits(index != nil ? .isSelected : [])
        }
        .contextMenu {
            Button(index != nil ? "Remove from compare" : "Compare", systemImage: "rectangle.split.2x1") { togglePick(photo) }
        }
    }

    private func togglePick(_ photo: BodyPhoto) {
        UISelectionFeedbackGenerator().selectionChanged()
        if let i = picked.firstIndex(of: photo.id) { picked.remove(at: i) }
        else { picked = Array((picked + [photo.id]).suffix(2)) }
    }
}

// MARK: - Compare slider

/// Before/after with a draggable divider: "before" on the left of the handle, "after" on the right.
private struct BodyCompareSlider: View {
    let before: BodyPhoto
    let after: BodyPhoto
    @State private var split: CGFloat = 0.5

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                BodyPhotoImage(id: after.id).frame(width: w, height: g.size.height).clipped()
                BodyPhotoImage(id: before.id).frame(width: w, height: g.size.height).clipped()
                    .mask(alignment: .leading) { Rectangle().frame(width: max(0, w * split)) }
                Rectangle().fill(.white).frame(width: 2).shadow(radius: 6).offset(x: w * split - 1)
                Image(systemName: "arrow.left.and.right")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .offset(x: w * split - 22)
            }
            .overlay(alignment: .topLeading) { tag(String(localized: "Before"), before) }
            .overlay(alignment: .topTrailing) { tag(String(localized: "After"), after) }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                guard w > 0 else { return }
                split = min(1, max(0, v.location.x / w))
            })
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(Text("Drag the handle to compare"))
        .accessibilityValue(Text("\(Int(split * 100))%"))
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: split = min(1, split + 0.05)
            case .decrement: split = max(0, split - 0.05)
            @unknown default: break
            }
        }
    }

    private func tag(_ label: String, _ photo: BodyPhoto) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption.weight(.bold))
            Text(TodayDay.short(photo.takenOn)).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
        .padding(10)
        .allowsHitTesting(false)
    }
}

// MARK: - Upload sheet

private struct BodyUploadSheet: View {
    let pending: BodyPendingPhoto
    let defaultPose: String
    @Environment(\.dismiss) private var dismiss
    @State private var pose = "Front"
    @State private var date = Date()
    @State private var busy = false
    @State private var started = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(uiImage: pending.image).resizable().scaledToFit().frame(maxHeight: 280)
                        .clipShape(.rect(cornerRadius: 16)).frame(maxWidth: .infinity)
                }
                Section {
                    Picker("Pose", selection: $pose) {
                        ForEach(BodyPhotoPose.allCases) { p in Text(p.label).tag(p.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                }
                Section {
                    Button { Task { await upload() } } label: {
                        Group { if busy { ProgressView() } else { Text("Save").font(.headline) } }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(busy)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("Add photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                guard !started else { return }
                started = true
                pose = defaultPose
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func upload() async {
        busy = true
        defer { busy = false }
        do {
            _ = try await API.shared.upload("/api/body/photos", fileName: "photo.jpg", mimeType: "image/jpeg", data: pending.data,
                                            fields: ["takenOn": DateOnly.string(date), "pose": pose], as: BodyPhoto.self)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Toaster.shared.show(String(localized: "Photo saved"))
            Refresh.shared.bump()
            dismiss()
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }
}

// MARK: - Viewer

/// Full photo, swipe between them (newest first), delete.
private struct BodyPhotoViewer: View {
    let photos: [BodyPhoto]
    let startId: String
    let onDeleted: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var confirming = false

    private var photo: BodyPhoto? { photos.first { $0.id == current } }

    var body: some View {
        NavigationStack {
            TabView(selection: $current) {
                ForEach(photos) { p in
                    BodyPhotoImage(id: p.id, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 16))
                        .padding()
                        .tag(p.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .navigationTitle(photo.map { "\(TodayDay.short($0.takenOn)) · \(BodyPhotoPose.label($0.pose))" } ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) { confirming = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel(Text("Delete"))
                }
            }
            .confirmationDialog("Delete this photo?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await delete() } }
            }
            .onAppear { if current.isEmpty { current = startId } }
            .sensoryFeedback(.selection, trigger: current)
        }
    }

    private func delete() async {
        let id = current
        guard !id.isEmpty else { return }
        do {
            try await API.shared.delete("/api/body/photos/\(id)")
            BodyPhotoCache.shared.forget(id)
            onDeleted(id)
            Toaster.shared.show(String(localized: "Deleted"))
            Refresh.shared.bump()
            dismiss()
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }
}

// MARK: - Camera

struct BodyCameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage, dismiss: { dismiss() }) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage) -> Void
        let dismiss: () -> Void

        init(onImage: @escaping (UIImage) -> Void, dismiss: @escaping () -> Void) {
            self.onImage = onImage
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            dismiss()
            if let image {
                // Present the upload sheet after the camera has gone away.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.onImage(image) }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { dismiss() }
    }
}
