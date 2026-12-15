import SwiftUI

/// A GPS route for stickers: one clean line with round caps and joins in FORMA green, a soft green glow and a thin
/// dark under-stroke so it reads on bright and dark photos alike. With `highlights` (time ranges in seconds from the
/// start, e.g. interval reps) the whole route is a thin white line and only those parts are drawn in green.
/// Plain shapes only, so ImageRenderer draws it.
struct ShareRoute: View {
    let points: [RunTrackPoint]
    var highlights: [ClosedRange<Double>] = []
    var lineWidth: CGFloat = 5
    var color: Color = ShareInk.green

    private struct P {
        let pt: CGPoint
        let t: Double
    }

    /// Equirectangular projection fitted into the frame with the aspect kept, thinned to at most ~800 points.
    private func project(in size: CGSize) -> [P] {
        guard points.count >= 2 else { return [] }
        let step = max(1, points.count / 800)
        var pts = stride(from: 0, to: points.count, by: step).map { points[$0] }
        if let last = points.last, pts.last?.t != last.t { pts.append(last) }
        guard let minLat = pts.map(\.lat).min(), let maxLat = pts.map(\.lat).max(),
              let minLon = pts.map(\.lon).min(), let maxLon = pts.map(\.lon).max() else { return [] }
        let k = cos((minLat + maxLat) / 2 * .pi / 180)
        let w = max((maxLon - minLon) * k, 1e-9)
        let h = max(maxLat - minLat, 1e-9)
        let pad = Double(lineWidth * 2.5)
        let scale = min((Double(size.width) - 2 * pad) / w, (Double(size.height) - 2 * pad) / h)
        guard scale.isFinite, scale > 0 else { return [] }
        let ox = (Double(size.width) - w * scale) / 2
        let oy = (Double(size.height) - h * scale) / 2
        return pts.map { p in
            P(pt: CGPoint(x: ox + (p.lon - minLon) * k * scale, y: oy + (maxLat - p.lat) * scale), t: p.t)
        }
    }

    private func line(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard let first = pts.first, pts.count >= 2 else { return path }
        path.move(to: first)
        for p in pts.dropFirst() { path.addLine(to: p) }
        return path
    }

    private func glowing(_ path: Path, width: CGFloat) -> some View {
        ZStack {
            path.stroke(color.opacity(0.55), style: StrokeStyle(lineWidth: width * 2.6, lineCap: .round, lineJoin: .round))
                .blur(radius: width * 1.3)
            path.stroke(Color.black.opacity(0.3), style: StrokeStyle(lineWidth: width + 2, lineCap: .round, lineJoin: .round))
            path.stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
    }

    var body: some View {
        GeometryReader { g in
            let all = project(in: g.size)
            let whole = line(all.map(\.pt))
            ZStack(alignment: .topLeading) {
                if highlights.isEmpty {
                    glowing(whole, width: lineWidth)
                } else {
                    whole.stroke(Color.black.opacity(0.25), style: StrokeStyle(lineWidth: lineWidth * 0.5 + 2, lineCap: .round, lineJoin: .round))
                    whole.stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: lineWidth * 0.5, lineCap: .round, lineJoin: .round))
                    ForEach(Array(highlights.enumerated()), id: \.offset) { _, r in
                        glowing(line(all.filter { r.contains($0.t) }.map(\.pt)), width: lineWidth * 1.1)
                    }
                }
                if let start = all.first {
                    Circle().fill(Color.white)
                        .frame(width: lineWidth * 1.9, height: lineWidth * 1.9)
                        .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
                        .position(start.pt)
                }
            }
        }
    }
}
