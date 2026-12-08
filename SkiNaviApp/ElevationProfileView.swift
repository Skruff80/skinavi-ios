import SwiftUI
import SkiNaviCore

/// Höhenprofil der Tour, Abschnitte in Ampelfarben.
struct ElevationProfileView: View {
    var tour: Tour
    var assessment: TourAssessment

    var body: some View {
        let samples = tour.samples
        let cum = RouteProgress.cumulativeDistances(samples)
        let total = max(cum.last ?? 1, 1)
        let lo = Double(samples.map(\.h).min() ?? 0)
        let hi = Double(samples.map(\.h).max() ?? 1)
        let span = max(50, hi - lo)

        Canvas { ctx, size in
            let bottom = size.height - 14
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: cum[i] / total * size.width,
                        y: bottom - (Double(samples[i].h) - lo) / span * (bottom - 14))
            }
            guard samples.count > 1 else { return }
            var area = Path()
            area.move(to: CGPoint(x: 0, y: bottom))
            for i in samples.indices { area.addLine(to: pt(i)) }
            area.addLine(to: CGPoint(x: pt(samples.count - 1).x, y: bottom))
            area.closeSubpath()
            ctx.fill(area, with: .color(Color(.secondarySystemBackground)))
            for i in 1..<samples.count where cum[i] > cum[i - 1] {
                var seg = Path()
                seg.move(to: pt(i - 1))
                seg.addLine(to: pt(i))
                let v = assessment.samples.indices.contains(i) ? assessment.samples[i].verdict : .good
                ctx.stroke(seg, with: .color(v.color), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            }
            ctx.draw(Text("\(Int(hi)) m").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: 2, y: 2), anchor: .topLeading)
            ctx.draw(Text("\(Int(lo)) m").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: 2, y: size.height), anchor: .bottomLeading)
            ctx.draw(Text(String(format: "%.1f km", total / 1000)).font(.caption2).foregroundStyle(.secondary),
                     at: CGPoint(x: size.width - 2, y: size.height), anchor: .bottomTrailing)
        }
        .frame(height: 96)
        .accessibilityLabel("Höhenprofil von \(Int(lo)) bis \(Int(hi)) m")
    }
}
