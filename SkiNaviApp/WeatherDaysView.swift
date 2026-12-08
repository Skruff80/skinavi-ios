import Charts
import SwiftUI
import SkiNaviCore

/// Wetter heute und morgen für das Gebiet der Tour, mit Einschätzung pro Tag und Stundenverlauf.
struct WeatherDaysView: View {
    @Environment(AppModel.self) private var model
    var tour: Tour
    @State private var showHours = false

    private struct Day: Identifiable {
        let id: Int
        let window: DateInterval
        let conditions: WeatherConditions?
        let risk: WeatherRisk?
    }

    private var days: [Day] {
        [0, 1].map { d in
            let w = model.weather(area: tour.area, dayOffset: d)
            return Day(id: d, window: w.window, conditions: w.conditions,
                       risk: AssessmentEngine.weatherRisk(tour: tour, weather: w.conditions))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Wetter für diese Tour").font(.headline)
                Text("07 bis 14 Uhr").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(days) { day in tile(day) }
            DisclosureGroup("Stundenverlauf", isExpanded: $showHours) {
                ForEach(days.filter { $0.conditions != nil }) { day in
                    hourCharts(day)
                }
            }
            .font(.subheadline.weight(.semibold))
            if let p = tour.area.flatMap({ AppModel.weatherPoints[$0] }) {
                Text("Prognose für das Gebiet \(tour.area ?? "") (\(p.label)), Open Meteo.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func label(_ day: Day) -> String {
        let name = day.id == 0 ? "Heute" : "Morgen"
        return "\(name) \(day.window.start.formatted(.dateTime.weekday(.abbreviated).day().month(.defaultDigits)))"
    }

    private func temp(_ v: Double?) -> String {
        guard let v else { return "–" }
        return "\(Int(v.rounded()))"
    }

    @ViewBuilder
    private func tile(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label(day)).font(.subheadline.weight(.semibold))
                if day.id == 0 && Date() > day.window.end {
                    Text("(vorbei)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let risk = day.risk {
                    Text(risk.verdict.german)
                        .font(.caption.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(risk.verdict.color, in: Capsule())
                }
            }
            if let w = day.conditions, let risk = day.risk {
                let dir = w.windFromDeg.map { " aus \(AssessmentEngine.compass($0).shortGerman)" } ?? ""
                let vis = w.minVisibilityM >= 1000 ? "\(Int(w.minVisibilityM / 1000)) km" : "\(Int(w.minVisibilityM)) m"
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 2) {
                    row("Böen", "\(Int(w.maxGustKmh)) km/h\(dir)")
                    row("Temperatur", "\(temp(w.minTemperatureC)) bis \(temp(w.maxTemperatureC)) °C")
                    row("Neuschnee 72 h", "\(Int(w.newSnow72hCm)) cm")
                    row("Sicht", vis)
                    row("0° Grenze", "\(Int(w.maxFreezingLevelM)) m")
                }
                .font(.footnote)
                Text(risk.summary).font(.footnote)
                ForEach(Array(risk.reasons.dropFirst().enumerated()), id: \.offset) { _, r in
                    Text(r.text).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Keine Prognose").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func row(_ l: String, _ v: String) -> some View {
        GridRow {
            Text(l).foregroundStyle(.secondary)
            Text(v).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private struct Point: Identifiable {
        let id: Date
        let value: Double
    }

    @ViewBuilder
    private func hourCharts(_ day: Day) -> some View {
        if let w = day.conditions {
            VStack(alignment: .leading, spacing: 6) {
                Text(label(day)).font(.caption.weight(.semibold)).padding(.top, 6)
                chart("Böen km/h", w.hours.compactMap { h in h.gustKmh.map { Point(id: h.date, value: $0) } }, .blue,
                      refs: [(45, Verdict.caution.color), (70, Verdict.avoid.color)])
                chart("0° Grenze m", w.hours.compactMap { h in h.freezingLevelM.map { Point(id: h.date, value: $0) } }, .purple,
                      refs: [(Double(tour.summitAltitude), Color.primary)])
                chart("Temperatur °C", w.hours.compactMap { h in h.temperatureC.map { Point(id: h.date, value: $0) } }, .red,
                      refs: [(0, Color.secondary)])
            }
        }
    }

    private func chart(_ title: String, _ points: [Point], _ color: Color, refs: [(Double, Color)]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Chart {
                ForEach(points) { p in
                    LineMark(x: .value("Zeit", p.id), y: .value(title, p.value))
                        .foregroundStyle(color)
                        .interpolationMethod(.monotone)
                }
                ForEach(Array(refs.enumerated()), id: \.offset) { _, r in
                    RuleMark(y: .value("Grenze", r.0))
                        .foregroundStyle(r.1.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 2)) { _ in AxisValueLabel(format: .dateTime.hour()) } }
            .frame(height: 64)
        }
    }
}
