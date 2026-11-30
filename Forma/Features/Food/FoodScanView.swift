import SwiftUI
import UIKit
import Vision
import VisionKit

/// Live barcode scanner (VisionKit) with a typed-barcode fallback for devices without it or with the
/// camera denied. Calls `onCode` once per product while `armed`.
struct FoodScannerPanel: View {
    let armed: Bool
    let busy: Bool
    let onCode: (String) -> Void
    @State private var typed = ""

    private var scannerAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        VStack(spacing: 0) {
            if scannerAvailable {
                ZStack {
                    FoodDataScanner(armed: armed && !busy, onCode: onCode)
                    if busy { ProgressView().controlSize(.large).padding(20).glassEffect(.regular, in: .circle) }
                    if !busy {
                        VStack {
                            Spacer()
                            Text("Point the camera at the product barcode")
                                .font(.footnote.weight(.medium))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .glassEffect(.regular, in: .capsule)
                                .padding(.bottom, 12)
                        }
                    }
                }
                .frame(height: 300)
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
                .padding(10)
            } else {
                Label("Camera access is needed to scan barcodes. You can also type the barcode below.", systemImage: "camera.badge.ellipsis")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(14)
            }
            HStack {
                TextField("Enter barcode manually", text: $typed)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                Button("Look up") {
                    let code = typed.filter(\.isNumber)
                    guard code.count >= 6 else { return }
                    typed = ""
                    onCode(code)
                }
                .buttonStyle(.bordered)
                .disabled(typed.filter(\.isNumber).count < 6 || busy)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }
}

/// VisionKit's DataScannerViewController for EAN/UPC product barcodes.
struct FoodDataScanner: UIViewControllerRepresentable {
    let armed: Bool
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128, .itf14])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        vc.delegate = context.coordinator
        DispatchQueue.main.async { try? vc.startScanning() }
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        context.coordinator.parent = self
        if !vc.isScanning { try? vc.startScanning() }
    }

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var parent: FoodDataScanner
        private var last: (code: String, at: Date)?

        init(_ parent: FoodDataScanner) { self.parent = parent }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems { handle(item) }
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            last = nil
            handle(item)
        }

        private func handle(_ item: RecognizedItem) {
            guard parent.armed else { return }
            guard case .barcode(let barcode) = item, let payload = barcode.payloadStringValue else { return }
            let code = payload.filter(\.isNumber)
            guard code.count >= 6, code.count <= 48 else { return }
            // The same code stays in view for a moment: ignore repeats for a few seconds.
            if let last, last.code == code, Date().timeIntervalSince(last.at) < 4 { return }
            last = (code, Date())
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            parent.onCode(code)
        }
    }
}

/// Scan a product straight into the diary. (Scanning inside a meal lives on Add Meal.)
struct FoodScanView: View {
    let date: String
    let meal: FoodMeal
    var onDone: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var armed = true
    @State private var busy = false
    @State private var found: FoodItem?
    @State private var miss: String?
    @State private var route: FoodRoute?

    var body: some View {
        List {
            Section {
                FoodScannerPanel(armed: armed && found == nil && miss == nil, busy: busy) { code in lookup(code) }
                    .listRowInsets(EdgeInsets())
            } footer: {
                Text("Point the camera at a product barcode")
            }
            Section {
                Button { route = .add(date: date, meal: meal) } label: { Label("Search instead", systemImage: "magnifyingglass") }
            }
        }
        .navigationTitle("Scan barcode")
        .navigationDestination(item: $route) { r in foodDestination(r, onDone: onDone) }
        .sheet(item: $found, onDismiss: { armed = true }) { food in
            FoodQuantitySheet(food: food, meal: meal) { grams, chosen in
                try await API.shared.post("/api/nutrition/diary", FoodAddDiaryPayload(id: clientId(), date: date, meal: chosen.rawValue, foodItemId: food.id, quantity: grams))
                Toaster.shared.show("\(food.name) ✓")
                if let onDone { onDone() } else { dismiss() }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: Binding(get: { miss != nil }, set: { if !$0 { miss = nil; armed = true } })) {
            FoodEditorSheet(initial: nil, barcode: miss) { food in
                miss = nil
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    found = food
                }
            }
        }
    }

    private func lookup(_ code: String) {
        armed = false
        busy = true
        Task {
            do {
                let r = try await API.shared.get("/api/nutrition/barcode/\(code)", as: FoodBarcodeLookup.self)
                if r.found, let food = r.food { found = food } else {
                    Toaster.shared.show(String(localized: "No product found for this barcode. Add it manually."))
                    miss = code
                }
            } catch {
                Toaster.shared.show(error.localizedDescription, error: true)
                armed = true
            }
            busy = false
        }
    }
}
