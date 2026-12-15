import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor fileprivate func L(_ en: String, _ he: String) -> String { CoachL10n.pick(en, he) }

// MARK: - Model

/// One sticker design. `width` is its natural width in points (exports render at 3×); the height is the content's own.
struct ShareTemplate: Identifiable {
    let id: String
    let title: String
    var width: CGFloat = 340
    let make: @MainActor () -> AnyView

    init<V: View>(id: String, title: String, width: CGFloat = 340, @ViewBuilder content: @escaping @MainActor () -> V) {
        self.id = id
        self.title = title
        self.width = width
        self.make = { AnyView(content()) }
    }

    /// The sticker as drawn and exported: natural width, own height, shadow room around it, dark scheme, the app's direction.
    @MainActor func sticker() -> some View {
        make()
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .environment(\.colorScheme, .dark)
            .environment(\.layoutDirection, CoachL10n.isHebrew ? .rightToLeft : .leftToRight)
    }
}

enum ShareBackdrop: String, CaseIterable, Identifiable {
    case sample, transparent, photo
    var id: String { rawValue }
}

enum SharePlacement: String, CaseIterable, Identifiable {
    case top, center, bottom
    var id: String { rawValue }
    var alignment: Alignment { self == .top ? .top : self == .bottom ? .bottom : .center }
    var anchor: UnitPoint { self == .top ? .top : self == .bottom ? .bottom : .center }
}

/// A 9:16 story frame: the backdrop (sample, checkerboard, the user's photo, or nothing) with the sticker placed on it.
struct ShareCanvas: View {
    static let size = CGSize(width: 360, height: 640)

    let template: ShareTemplate
    var backdrop: ShareBackdrop?
    var photo: UIImage?
    var placement: SharePlacement = .center
    /// Sticker width as a share of the frame width.
    var scale: CGFloat = 0.82

    var body: some View {
        let s = Self.size
        let k = s.width * scale / (template.width + 28)
        ZStack {
            if let backdrop { ShareBackdropView(backdrop: backdrop, photo: photo) }
            template.sticker()
                .scaleEffect(k, anchor: placement.anchor)
                .frame(width: s.width, height: s.height - 120, alignment: placement.alignment)
        }
        .frame(width: s.width, height: s.height)
        .clipped()
    }
}

struct ShareBackdropView: View {
    let backdrop: ShareBackdrop
    var photo: UIImage?

    var body: some View {
        let s = ShareCanvas.size
        switch backdrop {
        case .photo:
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill().frame(width: s.width, height: s.height).clipped()
            } else {
                ShareSampleBackdrop()
            }
        case .sample:
            ShareSampleBackdrop()
        case .transparent:
            ShareCheckerboard()
        }
    }
}

/// A soft, photo-like stand-in (dusk sky over a park): previews how white type and the green line read on a real photo.
struct ShareSampleBackdrop: View {
    var body: some View {
        let s = ShareCanvas.size
        ZStack {
            LinearGradient(colors: [Color(red: 0.42, green: 0.55, blue: 0.68), Color(red: 0.86, green: 0.66, blue: 0.48),
                                    Color(red: 0.36, green: 0.40, blue: 0.30), Color(red: 0.16, green: 0.18, blue: 0.15)],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(Color(red: 1, green: 0.86, blue: 0.62).opacity(0.75)).frame(width: 220).offset(x: 90, y: -40).blur(radius: 50)
            Ellipse().fill(Color(red: 0.20, green: 0.27, blue: 0.18)).frame(width: 520, height: 260).offset(x: -60, y: 230).blur(radius: 24)
            Ellipse().fill(Color(red: 0.55, green: 0.52, blue: 0.45)).frame(width: 300, height: 120).offset(x: 120, y: 170).blur(radius: 30)
        }
        .frame(width: s.width, height: s.height)
        .clipped()
    }
}

/// The usual "this is transparent" checkerboard.
struct ShareCheckerboard: View {
    var body: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 12
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.30)))
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : cell
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: y, width: cell, height: cell)), with: .color(Color(white: 0.38)))
                    x += cell * 2
                }
                y += cell
                row += 1
            }
        }
        .frame(width: ShareCanvas.size.width, height: ShareCanvas.size.height)
    }
}

// MARK: - Composer

/// The share screen for every activity sticker: swipe between templates over a sample photo, the checkerboard or your
/// own photo; then Instagram Stories, the share sheet, Save to Photos or Copy. Without a photo the export is the
/// transparent sticker (PNG with alpha); with one it is the finished 1080×1920 story.
struct ShareComposer: View {
    let title: String
    let fileStem: String
    let templates: [ShareTemplate]
    var footnote: String?

    @State private var selection: String
    @State private var backdrop: ShareBackdrop = .sample
    @State private var photo: UIImage?
    @State private var photoItem: PhotosPickerItem?
    @State private var placement: SharePlacement = .bottom
    @State private var scale: CGFloat = 0.82
    @State private var shareFile: RunShareFile?
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    init(title: String, fileStem: String, templates: [ShareTemplate], initial: String? = nil, footnote: String? = nil) {
        self.title = title
        self.fileStem = fileStem
        self.templates = templates
        self.footnote = footnote
        _selection = State(initialValue: initial.flatMap { id in templates.first { $0.id == id }?.id } ?? templates.first?.id ?? "")
    }

    private var current: ShareTemplate? { templates.first { $0.id == selection } ?? templates.first }
    private var hasPhoto: Bool { backdrop == .photo && photo != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    preview
                    templateChips
                    controls
                    if let footnote {
                        Text(footnote).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) { actions }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close", "סגירה")) { dismiss() }
                }
            }
            .runShareSheet($shareFile)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        photo = Self.downscaled(img, maxSide: 2400)
                        backdrop = .photo
                    } else {
                        Toaster.shared.show(L("That photo couldn't be opened.", "לא ניתן היה לפתוח את התמונה."), error: true)
                    }
                }
            }
        }
    }

    // MARK: preview

    private var preview: some View {
        let height: CGFloat = 470
        let f = height / ShareCanvas.size.height
        return ZStack {
            ShareBackdropView(backdrop: backdrop, photo: photo)
                .scaleEffect(f)
                .frame(width: ShareCanvas.size.width * f, height: height)
            TabView(selection: $selection) {
                ForEach(templates) { t in
                    ShareCanvas(template: t, backdrop: nil, placement: hasPhoto ? placement : .center, scale: hasPhoto ? scale : 0.86)
                        .scaleEffect(f)
                        .frame(width: ShareCanvas.size.width * f, height: height)
                        .tag(t.id)
                        .accessibilityLabel(t.title)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(width: ShareCanvas.size.width * f, height: height)
        }
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .bottom) { dots.padding(.bottom, 10) }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(templates) { t in
                Capsule()
                    .fill(.white.opacity(t.id == selection ? 1 : 0.45))
                    .frame(width: t.id == selection ? 16 : 6, height: 6)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.black.opacity(0.25), in: .capsule)
        .animation(.snappy, value: selection)
    }

    private var templateChips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(templates) { t in
                        Button {
                            withAnimation(.snappy) { selection = t.id }
                        } label: {
                            Text(t.title).font(.subheadline.weight(.semibold)).padding(.horizontal, 4)
                        }
                        .buttonStyle(.glass)
                        .tint(t.id == selection ? Theme.accent : nil)
                        .overlay(Capsule().stroke(t.id == selection ? Theme.accent : .clear, lineWidth: 2))
                        .id(t.id)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 4)
            }
            .onChange(of: selection) { _, id in withAnimation { proxy.scrollTo(id, anchor: .center) } }
        }
    }

    // MARK: controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(L("Background", "רקע"), selection: $backdrop) {
                Text(L("Sample", "דוגמה")).tag(ShareBackdrop.sample)
                Text(L("Transparent", "שקוף")).tag(ShareBackdrop.transparent)
                if photo != nil { Text(L("My photo", "התמונה שלי")).tag(ShareBackdrop.photo) }
            }
            .pickerStyle(.segmented)

            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(photo == nil ? L("Add your photo", "הוספת תמונה שלך") : L("Change photo", "החלפת תמונה"),
                      systemImage: "photo.on.rectangle.angled")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)

            if hasPhoto {
                Picker(L("Position", "מיקום"), selection: $placement) {
                    Text(L("Top", "למעלה")).tag(SharePlacement.top)
                    Text(L("Middle", "באמצע")).tag(SharePlacement.center)
                    Text(L("Bottom", "למטה")).tag(SharePlacement.bottom)
                }
                .pickerStyle(.segmented)
                HStack(spacing: 10) {
                    Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
                    Slider(value: $scale, in: 0.45...0.95)
                    Image(systemName: "textformat.size.larger").foregroundStyle(.secondary)
                }
                .accessibilityLabel(L("Sticker size", "גודל המדבקה"))
            }

            Text(hasPhoto
                 ? L("Exports the finished 9:16 story with your photo. Instagram gets the stats as a sticker you can still move.",
                     "ייצוא של הסטורי המוכן ביחס 9:16 עם התמונה שלך. באינסטגרם הנתונים יגיעו כמדבקה שאפשר להזיז.")
                 : L("Exports a transparent sticker: put it on any photo or video in your story.",
                     "ייצוא של מדבקה שקופה, לשים מעל כל תמונה או וידאו בסטורי."))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button { instagram() } label: {
                    Label(L("Instagram Stories", "לסטורי באינסטגרם"), systemImage: "camera.aperture")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .accessibilityIdentifier("share.instagram")
                Button { shareSheet() } label: { Image(systemName: "square.and.arrow.up").font(.headline).padding(.vertical, 4) }
                    .buttonStyle(.glass)
                    .accessibilityLabel(L("Share", "שיתוף"))
                Button { save() } label: { Image(systemName: "square.and.arrow.down").font(.headline).padding(.vertical, 4) }
                    .buttonStyle(.glass)
                    .accessibilityLabel(L("Save to Photos", "שמירה בתמונות"))
                Button { copy() } label: { Image(systemName: "doc.on.doc").font(.headline).padding(.vertical, 4) }
                    .buttonStyle(.glass)
                    .accessibilityLabel(L("Copy sticker", "העתקת המדבקה"))
            }
            .controlSize(.large)
            .disabled(busy || current == nil)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: export

    private func failed() {
        Toaster.shared.show(L("The image couldn't be created.", "לא ניתן היה ליצור את התמונה."), error: true)
    }

    /// The finished image: the composed story with the user's photo, else the transparent sticker.
    private func finished() -> (data: Data, ext: String)? {
        guard let t = current else { return nil }
        if hasPhoto {
            guard let img = ShareExport.story(t, photo: photo, placement: placement, scale: scale),
                  let d = img.jpegData(compressionQuality: 0.92) else { return nil }
            return (d, "jpg")
        }
        guard let d = ShareExport.sticker(t)?.pngData() else { return nil }
        return (d, "png")
    }

    private func shareSheet() {
        guard let out = finished() else { return failed() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(fileStem)-\(selection).\(out.ext)")
        do {
            try out.data.write(to: url, options: .atomic)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            shareFile = RunShareFile(url: url)
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
        }
    }

    private func save() {
        guard let out = finished() else { return failed() }
        busy = true
        Task {
            defer { busy = false }
            if await ShareExport.saveToPhotos(out.data) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Toaster.shared.show(L("Saved to Photos", "נשמר בתמונות"))
            }
        }
    }

    private func copy() {
        guard let t = current, let png = ShareExport.sticker(t)?.pngData() else { return failed() }
        UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Toaster.shared.show(L("Sticker copied. Paste it into your story.", "המדבקה הועתקה. אפשר להדביק בסטורי."))
    }

    private func instagram() {
        guard let t = current, let png = ShareExport.sticker(t)?.pngData() else { return failed() }
        let background = hasPhoto ? ShareExport.photoBackground(photo)?.jpegData(compressionQuality: 0.9) : nil
        switch ShareExport.instagramStories(sticker: png, background: background) {
        case .opened:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .copiedSticker:
            Toaster.shared.show(hasPhoto
                                ? L("Sticker copied. Pick your photo in Instagram, then paste.", "המדבקה הועתקה. בחרו את התמונה באינסטגרם והדביקו.")
                                : L("Sticker copied. Paste it into your story.", "המדבקה הועתקה. אפשר להדביק בסטורי."))
        case .notInstalled:
            Toaster.shared.show(L("Instagram isn't installed. Use Share instead.", "אינסטגרם לא מותקנת. אפשר להשתמש בשיתוף."), error: true)
            shareSheet()
        }
    }

    private static func downscaled(_ img: UIImage, maxSide: CGFloat) -> UIImage {
        let side = max(img.size.width, img.size.height)
        guard side > maxSide else { return img }
        let k = maxSide / side
        let target = CGSize(width: (img.size.width * k).rounded(), height: (img.size.height * k).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in img.draw(in: CGRect(origin: .zero, size: target)) }
    }
}

// MARK: - Export

@MainActor
enum ShareExport {
    /// The sticker alone, transparent, at 3×.
    static func sticker(_ t: ShareTemplate) -> UIImage? {
        let r = ImageRenderer(content: t.sticker())
        r.scale = 3
        r.isOpaque = false
        return r.uiImage
    }

    /// The finished 1080×1920 story: the photo filled to 9:16 with the sticker on it.
    static func story(_ t: ShareTemplate, photo: UIImage?, placement: SharePlacement, scale: CGFloat) -> UIImage? {
        let r = ImageRenderer(content: ShareCanvas(template: t, backdrop: .photo, photo: photo, placement: placement, scale: scale)
            .environment(\.layoutDirection, CoachL10n.isHebrew ? .rightToLeft : .leftToRight))
        r.scale = 3
        r.isOpaque = true
        return r.uiImage
    }

    /// The photo alone filled to 9:16 at 1080×1920 (Instagram's story background; the sticker goes on top, movable).
    static func photoBackground(_ photo: UIImage?) -> UIImage? {
        guard let photo else { return nil }
        let r = ImageRenderer(content: ShareBackdropView(backdrop: .photo, photo: photo))
        r.scale = 3
        r.isOpaque = true
        return r.uiImage
    }

    static func saveToPhotos(_ data: Data) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            Toaster.shared.show(CoachL10n.pick("Allow FORMA to add photos in Settings to save images.",
                                               "צריך לאפשר ל-FORMA להוסיף תמונות בהגדרות כדי לשמור."), error: true)
            return false
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            return true
        } catch {
            Toaster.shared.show(error.localizedDescription, error: true)
            return false
        }
    }

    enum InstagramResult { case opened, copiedSticker, notInstalled }

    /// Instagram's "Sharing to Stories": the sticker (and the photo as the background, if any) on the pasteboard under
    /// Instagram's keys, then instagram-stories://share. Instagram requires the app's Meta (Facebook) App ID as
    /// source_application, set at build time as FORMA_FACEBOOK_APP_ID → Info.plist FacebookAppID. Without it the sticker
    /// is copied and Instagram's story camera opens, ready to paste.
    static func instagramStories(sticker: Data?, background: Data?) -> InstagramResult {
        let app = UIApplication.shared
        let appID = (Bundle.main.object(forInfoDictionaryKey: "FacebookAppID") as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        if !appID.isEmpty, !appID.hasPrefix("$("),
           let url = URL(string: "instagram-stories://share?source_application=\(appID)"), app.canOpenURL(url) {
            var item: [String: Any] = [:]
            if let sticker { item["com.instagram.sharedSticker.stickerImage"] = sticker }
            if let background {
                item["com.instagram.sharedSticker.backgroundImage"] = background
            } else {
                item["com.instagram.sharedSticker.backgroundTopColor"] = "#24332B"
                item["com.instagram.sharedSticker.backgroundBottomColor"] = "#0B0F0D"
            }
            UIPasteboard.general.setItems([item], options: [.expirationDate: Date().addingTimeInterval(300)])
            app.open(url)
            return .opened
        }
        guard let camera = URL(string: "instagram://story-camera"), app.canOpenURL(camera),
              let image = sticker ?? background else { return .notInstalled }
        UIPasteboard.general.setData(image, forPasteboardType: sticker != nil ? UTType.png.identifier : UTType.jpeg.identifier)
        app.open(camera)
        return .copiedSticker
    }
}
