import Charts
import SwiftUI

/// Runs 0 to 1 once when a view appears. Jumps straight to 1 when Reduce Motion is on.
struct Entrance<Content: View>: View {
    var duration = 0.7
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var progress = 0.0

    var body: some View {
        content(calm ? 1 : progress).onAppear {
            guard progress == 0 else { return }
            withAnimation(.easeOut(duration: duration)) { progress = 1 }
        }
    }
}

extension WeightUnit {
    /// A whole number with grouping, for volumes and other large totals.
    func total(_ kilograms: Double) -> String { (kilograms / kilogramsPerUnit).formatted(.number.precision(.fractionLength(0))) }
    /// A load with its unit, rounded for reading: "226 lb", "102.5 kg".
    func load(_ kilograms: Double) -> String { "\(display(kilograms)) \(rawValue)" }
    func display(_ kilograms: Double) -> String {
        let value = kilograms / kilogramsPerUnit
        let nearest = self == .kg ? (value * 4).rounded() / 4 : (value * 2).rounded() / 2
        // Real plate loads keep their halves and quarters; estimates are rounded.
        let exact = abs(nearest - value) < 0.02
        return (exact ? nearest : value).formatted(.number.precision(.fractionLength(0...(exact ? 2 : self == .kg ? 1 : 0))))
    }
}

struct PlotItem: Identifiable {
    let id: Int
    let label: String
    let value: Double
    let tip: String
    /// A period with nothing to show. It keeps its place, and the line of best fit passes over it.
    var missing = false
    /// Still under way, such as this week's total, so the line of best fit leaves it out.
    var running = false
}

struct PlotTarget { let value: Double; let label: String }

struct PlotPoint {
    let date: WorkoutDate
    let value: Double
    let tip: String
}

extension StatChange.Direction {
    /// How a fitted line runs, for labels and VoiceOver.
    var trend: String { switch self { case .up: "Rising"; case .down: "Falling"; case .same: "Steady" } }
    var tint: Color { switch self { case .up: Palette.good; case .down: Palette.red; case .same: Palette.muted } }
    var arrow: String { switch self { case .up: "arrow.up.right"; case .down: "arrow.down.right"; case .same: "arrow.right" } }
}

/// The line of best fit in every chart: neutral over the purple readings.
private enum FitStyle {
    static let color = Palette.ink.opacity(0.8)
    static let stroke = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
}

/// Says what the smooth line is.
private struct FitKey: View {
    let direction: StatChange.Direction?

    var body: some View {
        HStack(spacing: 6) {
            Capsule().fill(FitStyle.color).frame(width: 16, height: 2)
            Text("Best fit" + (direction.map { ", \($0.trend.lowercased())" } ?? ""))
        }
        .font(.caption2).foregroundStyle(Palette.muted).accessibilityHidden(true)
    }
}

/// Title on the left, the current reading on the right.
struct PlotHeading: View {
    let title: String
    var readout: String? = nil
    var change: StatChange? = nil

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { CardHeading(title: title); Spacer(minLength: 8); reading }
            VStack(alignment: .leading, spacing: 2) { CardHeading(title: title); reading }
        }
    }

    @ViewBuilder private var reading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let readout { Text(readout).font(.footnote.weight(.medium)).foregroundStyle(Palette.text).monospacedDigit().contentTransition(.numericText()) }
            if let change { ChangeBadge(change: change, since: "the start of the chart", font: readout == nil ? .headline : .footnote.weight(.semibold)) }
        }
    }
}

private func compact(_ value: Double) -> String {
    value >= 10_000 ? value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1))) : value.formatted(.number.precision(.fractionLength(0...(value < 10 ? 1 : 0))))
}

private struct PanelAxis: ViewModifier {
    func body(content: Content) -> some View {
        content.chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { mark in
                AxisGridLine().foregroundStyle(Palette.border)
                AxisValueLabel { if let value = mark.as(Double.self) { Text(compact(value)).font(.caption2).foregroundStyle(Palette.muted) } }
            }
        }
        .chartLegend(.hidden)
    }
}

private extension View {
    /// Names the chart and says where its line of best fit is heading.
    func trendSummary(_ title: String, _ direction: StatChange.Direction?) -> some View {
        accessibilityElement(children: .contain).accessibilityLabel(title + (direction.map { ", trend \($0.trend.lowercased())" } ?? ""))
    }

    /// Tap a mark to read it. Tapping it again returns to the default reading.
    func plotSelection(_ select: @escaping (CGPoint, ChartProxy, CGRect) -> Void) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle()).gesture(SpatialTapGesture().onEnded { tap in
                    guard let anchor = proxy.plotFrame else { return }
                    let frame = geometry[anchor]
                    Haptics.play(.select)
                    select(CGPoint(x: tap.location.x - frame.minX, y: tap.location.y - frame.minY), proxy, frame)
                })
            }
        }
    }
}

struct ColumnPlot: View {
    let title: String
    let items: [PlotItem]
    var readout: String? = nil
    /// The item drawn in the brighter accent, such as this week.
    var highlight: Int? = nil
    var target: PlotTarget? = nil
    var note: String? = nil
    var height: CGFloat = 150
    /// Draws a line of best fit. Only for columns that follow each other in time.
    var trend = false
    /// Where the columns start. Above zero for readings that never get near it, such as bodyweight.
    var floor = 0.0
    /// Written on each column.
    var figure: ((Double) -> String)? = nil
    @State private var selected: Int?

    var body: some View {
        let known = trend ? items.enumerated().filter { !$0.element.missing && !$0.element.running }.map { TrendLine.Point(x: Double($0.offset), y: $0.element.value) } : []
        // One sample per column, so the line passes through their centres.
        let start = Int(known.first?.x ?? 0)
        let fit = TrendLine.fit(known, samples: Int(known.last?.x ?? 0) - start + 1)
        let top = max((items.map(\.value) + fit.map(\.y)).max() ?? 0, floor)
        let every = max(1, Int((Double(items.count) / (items.count > 12 ? 4 : 6)).rounded(.up)))
        let labelled = items.enumerated().filter { (items.count - 1 - $0.offset) % every == 0 }.map { String($0.element.id) }
        VStack(alignment: .leading, spacing: 10) {
            PlotHeading(title: title, readout: items.first { $0.id == selected }?.tip ?? readout)
            Entrance { progress in
                Chart {
                    ForEach(items) { item in
                        BarMark(x: .value("Period", String(item.id)), yStart: .value("Start", floor), yEnd: .value("Value", item.missing ? floor : floor + (item.value - floor) * progress), width: .ratio(figure == nil ? 0.72 : 0.84))
                            .foregroundStyle(item.id == selected ? Palette.ink : item.id == highlight ? Palette.accent : Palette.mark)
                            .cornerRadius(1)
                            // At the foot of the column, clear of the line of best fit.
                            .annotation(position: .overlay, alignment: .bottom) {
                                if let figure, !item.missing { Text(figure(item.value)).font(.custom("Outfit", fixedSize: 10)).fontWeight(.medium).foregroundStyle(item.id == selected ? Palette.surface : .white).monospacedDigit().fixedSize().padding(.bottom, 4) }
                            }
                            .accessibilityLabel(item.tip).accessibilityValue("")
                    }
                    ForEach(fit.indices, id: \.self) { index in
                        LineMark(x: .value("Period", String(items[start + index].id)), y: .value("Best fit", floor + (fit[index].y - floor) * progress))
                            .interpolationMethod(.monotone).foregroundStyle(FitStyle.color).lineStyle(FitStyle.stroke).accessibilityHidden(true)
                    }
                    if let target {
                        RuleMark(y: .value("Target", target.value)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(Palette.muted)
                            .annotation(position: .top, alignment: .trailing) { Text(target.label).font(.caption2).foregroundStyle(Palette.muted) }
                    }
                }
                .chartXScale(domain: items.map { String($0.id) })
                .chartYScale(domain: floor...max(floor + 1, top + (top - floor) * 0.05, (target?.value ?? 0) * 1.1))
                .chartXAxis {
                    AxisMarks(values: labelled) { mark in
                        // iOS can offer a mark for every column, so the ones without a label are skipped here.
                        AxisValueLabel(anchor: items.count > 12 && mark.as(String.self) == labelled.last ? .topTrailing : .top) { if let id = mark.as(String.self), labelled.contains(id), let item = items.first(where: { String($0.id) == id }) { Text(item.label).font(.caption2).foregroundStyle(Palette.muted).fixedSize() } }
                    }
                }
                .modifier(PanelAxis())
                .plotSelection { point, proxy, _ in
                    let hit = proxy.value(atX: point.x, as: String.self).flatMap(Int.init)
                    selected = hit == selected ? nil : hit
                }
            }
            // Axis labels have a fixed width to share. The heading above still grows.
            .frame(height: height).dynamicTypeSize(...DynamicTypeSize.xLarge)
            .trendSummary(title, TrendLine.direction(fit))
            if !fit.isEmpty { FitKey(direction: TrendLine.direction(fit)) }
            if let note { Hint(note) }
        }
    }
}

struct LinePlot: View {
    let title: String
    let points: [PlotPoint]
    var readout: String? = nil
    var target: PlotTarget? = nil
    /// Unconnected readings behind the line, such as daily weigh-ins.
    var raw: [PlotPoint] = []
    /// The week or month still under way: a hollow dot that the line of best fit leaves out.
    var running: PlotPoint? = nil
    var change: StatChange? = nil
    /// Readings that can go below zero, such as a change in percent.
    var signed = false
    var note: String? = nil
    var height: CGFloat = 150
    @State private var selected: Int?

    var body: some View {
        // Fitted to single readings where there are some, not to an average of them.
        let fit = TrendLine.fit((raw.isEmpty ? points : raw).map { TrendLine.Point(x: $0.date.calendarDate.timeIntervalSinceReferenceDate, y: $0.value) }, signed: signed)
        let direction = TrendLine.direction(fit)
        let marks = points + (running.map { [$0] } ?? [])
        let values = (marks + raw).map(\.value) + fit.map(\.y) + (target.map { [$0.value] } ?? [])
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = high > low ? (high - low) * 0.14 : max(1, high * 0.02)
        let base = low < 0 ? low - pad : max(0, low - pad)
        let chosen = selected.flatMap { marks.indices.contains($0) ? marks[$0] : nil }
        let ticks = Self.ticks((marks + raw).map(\.date))
        VStack(alignment: .leading, spacing: 10) {
            PlotHeading(title: title, readout: chosen?.tip ?? readout, change: chosen == nil ? change : nil)
            Entrance(duration: 0.9) { progress in
                Chart {
                    ForEach(raw.indices, id: \.self) { index in
                        PointMark(x: .value("Date", raw[index].date.calendarDate), y: .value("Value", raw[index].value)).symbolSize(16).foregroundStyle(Palette.line).accessibilityHidden(true)
                    }
                    // Two or three readings stay dots. Joining them up would look like a trend.
                    if points.count > 3 {
                        ForEach(points.indices, id: \.self) { index in
                            AreaMark(x: .value("Date", points[index].date.calendarDate), yStart: .value("Base", base), yEnd: .value("Value", points[index].value))
                                .foregroundStyle(LinearGradient(colors: [Palette.mark.opacity(0.28), Palette.mark.opacity(0)], startPoint: .top, endPoint: .bottom))
                                .accessibilityHidden(true)
                        }
                        ForEach(points.indices, id: \.self) { index in
                            LineMark(x: .value("Date", points[index].date.calendarDate), y: .value("Value", points[index].value), series: .value("Line", "Readings"))
                                .foregroundStyle(Palette.accent).lineStyle(StrokeStyle(lineWidth: fit.isEmpty ? 2.2 : 1.6, lineCap: .round, lineJoin: .round))
                                .accessibilityLabel(points[index].tip).accessibilityValue("")
                        }
                        if let running, let last = points.last {
                            ForEach([last, running], id: \.date) { point in
                                LineMark(x: .value("Date", point.date.calendarDate), y: .value("Value", point.value), series: .value("Line", "Running"))
                                    .foregroundStyle(Palette.accent).lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3])).accessibilityHidden(true)
                            }
                        }
                    }
                    if raw.isEmpty, points.count <= 40 {
                        ForEach(points.indices, id: \.self) { index in
                            PointMark(x: .value("Date", points[index].date.calendarDate), y: .value("Value", points[index].value))
                                .symbolSize(points.count > 3 ? 18 : 54).foregroundStyle(Palette.accent)
                                .accessibilityHidden(points.count > 3).accessibilityLabel(points[index].tip).accessibilityValue("")
                        }
                    }
                    ForEach(fit.indices, id: \.self) { index in
                        LineMark(x: .value("Date", Date(timeIntervalSinceReferenceDate: fit[index].x)), y: .value("Best fit", fit[index].y), series: .value("Line", "Best fit"))
                            .foregroundStyle(FitStyle.color).lineStyle(FitStyle.stroke).accessibilityHidden(true)
                    }
                    if let running {
                        PointMark(x: .value("Date", running.date.calendarDate), y: .value("Value", running.value))
                            .symbol { HollowDot(size: 11) }.accessibilityLabel(running.tip).accessibilityValue("")
                    }
                    if let point = chosen ?? (running == nil ? points.last : nil) {
                        PointMark(x: .value("Date", point.date.calendarDate), y: .value("Value", point.value)).symbolSize(54).foregroundStyle(Palette.ink)
                            .accessibilityHidden(true)
                    }
                    if let target {
                        RuleMark(y: .value("Target", target.value)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(Palette.muted)
                            .annotation(position: .bottom, alignment: .leading) { Text(target.label).font(.caption2).foregroundStyle(Palette.muted) }
                    }
                }
                .chartYScale(domain: base...(high + pad))
                .chartXScale(range: .plotDimension(startPadding: 5, endPadding: 7))
                .chartXAxis {
                    // The first, middle and last dates, so labels never run into each other or off the edge.
                    AxisMarks(values: ticks) { mark in
                        if let date = mark.as(Date.self) {
                            AxisValueLabel(anchor: ticks.count > 1 && date == ticks.first ? .topLeading : ticks.count > 1 && date == ticks.last ? .topTrailing : .top) {
                                Text(WorkoutDate(date, timeZone: .gmt).short).font(.caption2).foregroundStyle(Palette.muted).fixedSize()
                            }
                        }
                    }
                }
                .modifier(PanelAxis())
                .plotSelection { tap, proxy, _ in
                    func gap(_ index: Int) -> CGFloat { abs((proxy.position(forX: marks[index].date.calendarDate) ?? 0) - tap.x) }
                    let near = marks.indices.min { gap($0) < gap($1) }
                    selected = near == selected ? nil : near
                }
                .mask(alignment: .leading) { GeometryReader { Rectangle().frame(width: ($0.size.width + 8) * progress).padding(.vertical, -8) } }
            }
            // Axis labels have a fixed width to share. The heading above still grows.
            .frame(height: height).dynamicTypeSize(...DynamicTypeSize.xLarge)
            .trendSummary(title, direction)
            // Small charts in a list would repeat it.
            if !fit.isEmpty, height >= 150 { FitKey(direction: direction) }
            if let note { Hint(note) }
        }
        .onChange(of: marks.count) { selected = nil }
    }

    private static func ticks(_ dates: [WorkoutDate]) -> [Date] {
        guard let first = dates.min(), let last = dates.max() else { return [] }
        let span = first.distance(to: last)
        let days = span == 0 ? [first] : span < 4 ? [first, last] : [first, first.offset(span / 2), last]
        return days.map(\.calendarDate)
    }
}

/// A reading that is still being added to.
private struct HollowDot: View {
    let size: CGFloat
    var body: some View { Circle().fill(Palette.surface).overlay { Circle().strokeBorder(Palette.accent, lineWidth: 2) }.frame(width: size, height: size) }
}

/// One statistic in half a row: title, figure, change, and its course with a line of best fit.
struct StatTile: View {
    let title: String
    let value: String
    var suffix = ""
    let points: [StatPoint]
    let fit: [TrendLine.Point]
    let last: Int
    /// The end of the time axis.
    var until = "Today"
    var change: StatChange? = nil
    /// The change says it all, so it takes the place of the figure.
    var leadsWithChange = false
    var soFar: String? = nil
    /// Turns a stored value into the one on the axis.
    var plotted: (Double) -> Double = { $0 }
    let open: () -> Void

    var body: some View {
        Button { Haptics.play(.select); open() } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
                figure
                status.frame(minHeight: 18, alignment: .leading)
                StatCourse(points: points, fit: fit, last: last, until: until, plotted: plotted).padding(.top, 5)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12).surface().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken).accessibilityHint("Opens the chart")
    }

    @ViewBuilder private var figure: some View {
        if leadsWithChange, let change {
            ChangeBadge(change: change, since: "the start", font: .title3.weight(.semibold))
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit()
                if !suffix.isEmpty { Text(suffix).font(.caption).foregroundStyle(Palette.muted) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    /// Against the period before when there was one, or else where the line is heading.
    @ViewBuilder private var status: some View {
        if let soFar { Text(soFar).font(.caption).foregroundStyle(Palette.muted).lineLimit(1) }
        else if !leadsWithChange, let change { ChangeBadge(change: change, since: "the period before") }
        else if let direction = TrendLine.direction(fit) {
            HStack(spacing: 4) { Image(systemName: direction.arrow).imageScale(.small); Text(direction.trend) }
                .font(.caption.weight(.medium)).foregroundStyle(direction.tint)
        } else { Color.clear.frame(width: 1, height: 1) }
    }

    private var spoken: String {
        var parts = [title, leadsWithChange ? "" : suffix.isEmpty ? value : "\(value) \(suffix)"]
        if let change {
            let since = leadsWithChange ? "since the start" : "since the period before"
            parts.append(change.direction == .same ? "no change \(since)" : "\(change.direction == .up ? "up" : "down") \(change.percentText ?? "") \(since)")
        }
        if let soFar { parts.append(soFar) }
        if let direction = TrendLine.direction(fit) { parts.append("trend \(direction.trend.lowercased())") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The small chart in a tile: dots joined by a line, the best fit over them, and a hollow dot for the period under way.
private struct StatCourse: View {
    let points: [StatPoint]
    let fit: [TrendLine.Point]
    let last: Int
    let until: String
    let plotted: (Double) -> Double

    var body: some View {
        let values = points.map(\.value), all = values + fit.map(\.y)
        let low = all.min() ?? 0, high = all.max() ?? 0, top = values.max() ?? 0, bottom = values.min() ?? 0
        let settled = points.filter { !$0.running }
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                GeometryReader { geometry in
                    let size = geometry.size
                    let place = Self.placement(points, last: last, low: low, high: high, size: size)
                    let path = settled.map { place(Double($0.index), $0.value) }
                    ForEach(Set([top, (top + bottom) / 2, bottom]).sorted(), id: \.self) { value in
                        Path { $0.move(to: CGPoint(x: 0, y: place(0, value).y)); $0.addLine(to: CGPoint(x: size.width, y: place(0, value).y)) }.stroke(Palette.border)
                    }
                    Entrance(duration: 0.9) { progress in
                        ZStack {
                            if settled.count > 3 {
                                Path { $0.addLines(path) }.stroke(Palette.mark.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                                if let last = path.last, let running = points.last, running.running {
                                    Path { $0.move(to: last); $0.addLine(to: place(Double(running.index), running.value)) }
                                        .stroke(Palette.mark.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                                }
                            }
                            let dot: CGFloat = settled.count > 3 ? settled.count > 20 ? 3.5 : 5 : 7
                            Path { shape in for point in path { shape.addEllipse(in: CGRect(x: point.x - dot / 2, y: point.y - dot / 2, width: dot, height: dot)) } }.fill(Palette.accent)
                            Path { $0.addLines(fit.map { place($0.x, $0.y) }) }.stroke(FitStyle.color, style: FitStyle.stroke)
                            if let running = points.last, running.running { HollowDot(size: 9).position(place(Double(running.index), running.value)) }
                        }
                        .mask(alignment: .leading) { Rectangle().frame(width: (size.width + 12) * progress).padding(.vertical, -8).padding(.leading, -6) }
                    }
                }
                Self.scale(top, bottom, low: low, high: high, plotted: plotted)
            }
            .frame(height: 62)
            HStack(spacing: 4) {
                if let first = points.first, first.index < last { Text(first.date.short) }
                Spacer(minLength: 0)
                Text(until)
            }
            .font(.caption2).foregroundStyle(Palette.muted).lineLimit(1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private static func placement(_ points: [StatPoint], last: Int, low: Double, high: Double, size: CGSize) -> (Double, Double) -> CGPoint {
        let first = Double(points.first?.index ?? 0), span = Double(last) - first
        return { x, y in
            CGPoint(x: span > 0 ? 6 + (size.width - 12) * (x - first) / span : size.width - 6,
                    y: high > low ? size.height - 6 - (size.height - 12) * (y - low) / (high - low) : size.height / 2)
        }
    }

    /// The highest and lowest reading, level with their lines.
    private static func scale(_ top: Double, _ bottom: Double, low: Double, high: Double, plotted: @escaping (Double) -> Double) -> some View {
        ZStack(alignment: .leading) {
            Text(compact(plotted(top))).opacity(0)
            Text(compact(plotted(bottom))).opacity(0)
            GeometryReader { geometry in
                ForEach(top > bottom ? [top, bottom] : [top], id: \.self) { value in
                    let share = high > low ? (value - low) / (high - low) : 0.5
                    Text(compact(plotted(value))).fixedSize()
                        .frame(maxHeight: 0).offset(y: high > low ? geometry.size.height - 6 - (geometry.size.height - 12) * share : geometry.size.height / 2)
                }
            }
        }
        .font(.caption2).foregroundStyle(Palette.muted).monospacedDigit().fixedSize(horizontal: true, vertical: false)
    }
}

/// Two tiles across, or one when the text is very large.
struct StatGrid<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: size.isAccessibilitySize ? 1 : 2), spacing: 12, content: content)
    }
}

struct RowPlot: View {
    struct Row: Identifiable {
        let label: String
        let value: Double
        var extra: Double = 0
        let text: String
        /// A usual value, drawn as a tick across the bar.
        var marker: Double? = nil
        var id: String { label }
    }

    let title: String
    let rows: [Row]
    var legend: (String, String)? = nil
    /// What the ticks across the bars stand for.
    var markerLabel: String? = nil
    var note: String? = nil

    var body: some View {
        let top = max(1, rows.map { max($0.value + $0.extra, $0.marker ?? 0) }.max() ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardHeading(title: title)
                Spacer(minLength: 8)
                if let legend { PlotLegend(first: legend.0, second: legend.1) }
                if let markerLabel {
                    HStack(spacing: 5) { Rectangle().fill(Palette.ink).frame(width: 2, height: 12); Text(markerLabel) }
                        .font(.caption2).foregroundStyle(Palette.muted).accessibilityHidden(true)
                }
            }
            Entrance { progress in
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                    ForEach(rows) { row in
                        GridRow {
                            Text(row.label).font(.footnote).foregroundStyle(Palette.text).lineLimit(1)
                            GeometryReader { geometry in
                                HStack(spacing: 1) {
                                    if row.value > 0 { Rectangle().fill(Palette.mark).frame(width: geometry.size.width * row.value / top * progress) }
                                    if row.extra > 0 { Rectangle().fill(Palette.markSoft).frame(width: geometry.size.width * row.extra / top * progress) }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                .background(Palette.soft)
                                .overlay(alignment: .leading) {
                                    if let marker = row.marker { Rectangle().fill(Palette.ink).frame(width: 2, height: 16).offset(x: max(0, geometry.size.width * marker / top - 2)) }
                                }
                            }
                            // Keeps the bar and its track together while the row settles into a lazy list.
                            .frame(height: 12).geometryGroup()
                            Text(row.text).font(.footnote.weight(.medium)).foregroundStyle(Palette.ink).monospacedDigit().gridColumnAlignment(.trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(row.label), \(row.text)" + (row.marker.map { ", \(markerLabel ?? "usual") \(compact($0))" } ?? ""))
                    }
                }
            }
            if let note { Hint(note) }
        }
    }
}

struct PlotLegend: View {
    let first: String
    let second: String
    var outlined = false

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) { Rectangle().fill(Palette.mark).frame(width: 10, height: 10); Text(first) }
            HStack(spacing: 5) {
                if outlined { Rectangle().strokeBorder(Palette.muted, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 12, height: 10) }
                else { Rectangle().fill(Palette.markSoft).frame(width: 10, height: 10) }
                Text(second)
            }
        }
        .font(.caption2).foregroundStyle(Palette.muted).accessibilityHidden(true)
    }
}

struct RadarPlot: View {
    struct Axis: Identifiable {
        let label: String
        let value: Double
        let previous: Double
        var id: String { label }
    }

    let title: String
    let axes: [Axis]
    var legend = ("This period", "Previous")
    var note: String? = nil

    private struct Web: Shape {
        var shares: [Double]
        var scale: Double
        var animatableData: Double { get { scale } set { scale = newValue } }
        func path(in rect: CGRect) -> Path {
            var path = Path()
            for (index, share) in shares.enumerated() {
                let point = RadarPlot.point(index, of: shares.count, share: share * scale, in: rect)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            return path
        }
    }

    private static func point(_ index: Int, of count: Int, share: Double, in rect: CGRect) -> CGPoint {
        let angle = 2 * Double.pi * Double(index) / Double(count) - .pi / 2
        let radius = min(rect.width, rect.height) / 2 * share
        return CGPoint(x: rect.midX + radius * cos(angle), y: rect.midY + radius * sin(angle))
    }

    var body: some View {
        let top = max(1, axes.flatMap { [$0.value, $0.previous] }.max() ?? 1)
        let compares = axes.contains { $0.previous > 0 }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardHeading(title: title)
                Spacer(minLength: 8)
                if compares { PlotLegend(first: legend.0, second: legend.1, outlined: true) }
            }
            GeometryReader { geometry in
                let rect = CGRect(origin: .zero, size: geometry.size).insetBy(dx: 0, dy: 26)
                ZStack {
                    ForEach([1, 0.67, 0.33], id: \.self) { Web(shares: axes.map { _ in 1 }, scale: $0).stroke(Palette.border) }
                    Path { path in
                        for index in axes.indices { path.move(to: CGPoint(x: rect.width / 2, y: rect.height / 2)); path.addLine(to: Self.point(index, of: axes.count, share: 1, in: CGRect(origin: .zero, size: rect.size))) }
                    }.stroke(Palette.border)
                    if compares { Web(shares: axes.map { $0.previous / top }, scale: 1).stroke(Palette.muted, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
                    Entrance { progress in
                        Web(shares: axes.map { $0.value / top }, scale: progress).fill(Palette.mark.opacity(0.3))
                        Web(shares: axes.map { $0.value / top }, scale: progress).stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    }
                }
                .frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                ForEach(Array(axes.enumerated()), id: \.element.id) { index, axis in
                    let point = Self.point(index, of: axes.count, share: 1, in: rect)
                    let side = abs(point.x - rect.midX) < 6 ? 0.0 : point.x > rect.midX ? 1 : -1
                    (Text(axis.label + " ").foregroundStyle(Palette.muted) + Text(compact(axis.value)).foregroundStyle(Palette.ink).fontWeight(.medium))
                        .font(.caption).fixedSize()
                        .position(x: point.x + side * 46, y: point.y + (side == 0 ? (point.y < rect.midY ? -13 : 13) : 0))
                }
            }
            .frame(height: 230)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title + ": " + axes.map { "\($0.label) \(compact($0.value))" }.joined(separator: ", "))
            if let note { Hint(note) }
        }
    }
}

/// Every load and rep pairing. Bigger dots happened more often.
struct BubblePlot: View {
    struct Bubble: Identifiable {
        let load: Double
        let reps: Int
        let count: Int
        var best = false
        let tip: String
        var id: String { "\(load)x\(reps)" }
    }

    let title: String
    let bubbles: [Bubble]
    var readout: String? = nil
    var note: String? = nil
    var height: CGFloat = 190
    @State private var selected: String?

    var body: some View {
        let loads = bubbles.map(\.load), low = loads.min() ?? 0, high = loads.max() ?? 1
        let pad = high > low ? (high - low) * 0.08 : max(1, high * 0.05)
        let most = Double(bubbles.map(\.count).max() ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            PlotHeading(title: title, readout: bubbles.first { $0.id == selected }?.tip ?? readout)
            Entrance { progress in
                Chart(bubbles) { bubble in
                    PointMark(x: .value("Load", bubble.load), y: .value("Reps", bubble.reps))
                        .symbolSize((30 + 260 * Double(bubble.count) / most) * progress)
                        .foregroundStyle(bubble.id == selected ? Palette.ink : bubble.best ? Palette.accent : Palette.mark.opacity(0.7))
                        .accessibilityLabel(bubble.tip).accessibilityValue("")
                }
                .chartXScale(domain: (low - pad)...(high + pad))
                .chartYScale(domain: 0...(Double(bubbles.map(\.reps).max() ?? 1) + 2))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { mark in
                    AxisValueLabel { if let value = mark.as(Double.self) { Text(compact(value)).font(.caption2).foregroundStyle(Palette.muted) } }
                } }
                .modifier(PanelAxis())
                .plotSelection { tap, proxy, _ in
                    func gap(_ bubble: Bubble) -> CGFloat { hypot((proxy.position(forX: bubble.load) ?? 0) - tap.x, (proxy.position(forY: Double(bubble.reps)) ?? 0) - tap.y) }
                    let near = bubbles.min { gap($0) < gap($1) }
                    selected = near?.id == selected ? nil : near?.id
                }
            }
            // Axis labels have a fixed width to share. The heading above still grows.
            .frame(height: height).dynamicTypeSize(...DynamicTypeSize.xLarge)
            if let note { Hint(note) }
        }
    }
}

struct Sparkline: View {
    let values: [Double]
    let label: String

    var body: some View {
        if values.count > 1, let low = values.min(), let high = values.max() {
            GeometryReader { geometry in
                let size = geometry.size, spread = high > low ? high - low : 1
                let points = values.enumerated().map { index, value in
                    CGPoint(x: 3 + (size.width - 6) * Double(index) / Double(values.count - 1), y: size.height - 3 - (size.height - 6) * (value - low) / spread)
                }
                Entrance { progress in
                    Path { $0.addLines(points) }.trim(to: progress).stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                if let last = points.last { Circle().fill(Palette.ink).frame(width: 5, height: 5).position(last) }
            }
            .frame(width: 72, height: 24).accessibilityElement(children: .ignore).accessibilityLabel(label)
        }
    }
}

struct HeatKey: View {
    let low: String
    let high: String
    var from = 0

    var body: some View {
        HStack(spacing: 4) {
            Text(low)
            ForEach(from..<5, id: \.self) { Rectangle().fill(Palette.level($0)).frame(width: 10, height: 10) }
            Text(high)
        }
        .font(.caption2).foregroundStyle(Palette.muted).accessibilityHidden(true)
    }
}

/// The score dial. Shows dashes when there is no score.
struct ScoreGauge: View {
    let value: Int?
    let label: String

    var body: some View {
        Entrance(duration: 0.8) { progress in
            GeometryReader { geometry in
                let width = min(geometry.size.width, geometry.size.height * 120 / 64), scale = width / 120
                ZStack {
                    ForEach(0...40, id: \.self) { index in
                        let share = Double(index) / 40
                        let on = value.map { share <= Double($0) / 100 * progress && $0 > 0 } ?? false
                        Path { path in
                            let angle = Double.pi * (1 - share), inner = index % 10 == 0 ? 41.0 : 45
                            for (radius, first) in [(54.0, true), (inner, false)] {
                                let point = CGPoint(x: (60 + radius * cos(angle)) * scale, y: (58 - radius * sin(angle)) * scale)
                                if first { path.move(to: point) } else { path.addLine(to: point) }
                            }
                        }
                        .stroke(on ? Palette.accent : Palette.line.opacity(0.6), lineWidth: 1.8 * scale)
                    }
                    Text(value.map(String.init) ?? "––").font(.custom("Chakra Petch", fixedSize: 27 * scale)).fontWeight(.semibold).foregroundStyle(Palette.ink)
                        .position(x: 60 * scale, y: 47 * scale)
                }
                .frame(width: width, height: 64 * scale).frame(maxWidth: .infinity)
            }
            .aspectRatio(120 / 64, contentMode: .fit)
        }
        .frame(maxWidth: 190).accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

struct GoalPips: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<max(1, done, total), id: \.self) { Rectangle().fill($0 < done ? Palette.mark : Palette.strong).frame(maxWidth: 40).frame(height: 10) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(done) of \(total) workouts this week")
    }
}

struct GoalTrack: View {
    let fraction: Double

    var body: some View {
        Entrance { progress in
            GeometryReader { geometry in
                Rectangle().fill(Palette.strong).overlay(alignment: .leading) { Rectangle().fill(Palette.mark).frame(width: geometry.size.width * max(0, min(1, fraction)) * progress) }
            }
        }
        .frame(height: 8).accessibilityHidden(true)
    }
}

/// Plates for one side, heaviest first, mirrored to the other sleeve.
struct BarbellView: View {
    let plates: [Double]
    let bar: Double
    let unit: WeightUnit

    var body: some View {
        let heaviest = max(plates.max() ?? 0, unit == .lb ? 45 : 25)
        var inset = 0.0
        let drawn = plates.sorted(by: >).prefix(9).map { weight -> (weight: Double, inset: Double, width: Double, height: Double) in
            let width = weight >= heaviest * 0.35 ? 12.0 : 8
            defer { inset += width + 2 }
            return (weight, inset, width, 26 + 48 * (weight / heaviest).squareRoot())
        }
        Entrance(duration: 0.5) { progress in
            GeometryReader { geometry in
                let scale = geometry.size.width / 320
                ZStack {
                    Rectangle().fill(Palette.line).frame(width: 312 * scale, height: 6 * scale)
                    ForEach([111.0, 209], id: \.self) { Rectangle().fill(Palette.muted).frame(width: 6 * scale, height: 18 * scale).position(x: $0 * scale, y: 42 * scale) }
                    ForEach(drawn.indices, id: \.self) { index in
                        let plate = drawn[index]
                        ForEach([-1.0, 1], id: \.self) { side in
                            RoundedRectangle(cornerRadius: 2 * scale).fill(Palette.mark)
                                .overlay { if scale > 0.6 { Text(LiftingTools.text(plate.weight)).font(.custom("Outfit", fixedSize: 8 * scale)).fontWeight(.semibold).foregroundStyle(.white).fixedSize().rotationEffect(.degrees(-90)) } }
                                .frame(width: plate.width * scale, height: plate.height * scale)
                                .position(x: (160 + side * (52 + plate.inset + plate.width / 2 + (1 - progress) * 60)) * scale, y: 42 * scale)
                                .opacity(progress)
                        }
                    }
                }
                .frame(width: geometry.size.width, height: 84 * scale)
            }
            .aspectRatio(320 / 84, contentMode: .fit)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(plates.isEmpty ? "Empty \(LiftingTools.text(bar)) \(unit.rawValue) bar" :
            "\(LiftingTools.text(bar)) \(unit.rawValue) bar with \(plates.map(LiftingTools.text).joined(separator: ", ")) \(unit.rawValue) on each side")
    }
}

/// A large value with a small unit beside it.
struct HeroNumber: View {
    let value: String
    var unit = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.panel(40, relativeTo: .largeTitle).weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit().contentTransition(.numericText())
            if !unit.isEmpty { Text(unit).font(.callout).foregroundStyle(Palette.muted) }
        }
        .lineLimit(1).minimumScaleFactor(0.6).accessibilityElement(children: .combine)
    }
}

/// A change since last time: green arrow up, red arrow down, the amount and the percentage.
/// Pass the amount without a sign, such as "5 lb". The arrow gives the direction.
struct ChangeBadge: View {
    let change: StatChange
    var amount: String? = nil
    /// What it is measured against, for VoiceOver, such as "last week".
    var since = "last time"
    var font: Font = .caption.weight(.semibold)

    var body: some View {
        let texts = change.direction == .same ? ["Same"] : [amount, change.percentText.map { amount == nil ? $0 : "(\($0))" }].compactMap { $0 }
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
            // The percentage drops to its own line before anything is cut off.
            ViewThatFits(in: .horizontal) {
                Text(texts.joined(separator: " "))
                VStack(alignment: .leading, spacing: 0) { ForEach(texts, id: \.self) { Text($0) } }
            }
        }
        .font(font).monospacedDigit().foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken)
    }

    private var symbol: String {
        switch change.direction { case .up: "arrowtriangle.up.fill"; case .down: "arrowtriangle.down.fill"; case .same: "equal" }
    }

    private var tint: Color {
        switch change.direction { case .up: Palette.good; case .down: Palette.red; case .same: Palette.muted }
    }

    private var spoken: String {
        guard change.direction != .same else { return "Same as \(since)" }
        return ([change.direction == .up ? "Up" : "Down", amount, change.percentText].compactMap { $0 } + ["since \(since)"]).joined(separator: " ")
    }
}

extension ChangeBadge {
    /// Loads are in kilograms. A change too small to show counts as the same.
    init(_ measure: ForecastDimension, now: Double, before: Double, unit: WeightUnit, since: String = "last time") {
        let change = StatChange(now: now, before: before, ignoring: measure.isMass ? 0.05 * unit.kilogramsPerUnit : measure == .reps ? 0 : 0.5)
        let size = abs(change.difference)
        self.init(change: change, amount: measure == .reps && size == 1 ? "1 rep" : measure.value(size, unit: unit), since: since)
    }

    init(_ set: SetChange, unit: WeightUnit, since: String = "last time") {
        self.init(set.measure, now: set.now, before: set.before, unit: unit, since: since)
    }

    init(volume: StatChange, unit: WeightUnit, since: String = "last time") {
        self.init(change: StatChange(now: volume.now, before: volume.before, ignoring: 0.5 * unit.kilogramsPerUnit),
            amount: "\(unit.total(abs(volume.difference))) \(unit.rawValue)", since: since)
    }

    /// Averages of scale readings, always to one decimal.
    init(bodyweight now: Double, before: Double, unit: WeightUnit, since: String) {
        self.init(change: StatChange(now: now, before: before, ignoring: 0.05 * unit.kilogramsPerUnit), amount: unit.bodyText(abs(now - before)), since: since)
    }

    init(metric: AnalyticsMetric, now: Double, before: Double, unit: WeightUnit, since: String = "last time") {
        switch metric {
        case .load, .estimate: self.init(.weight, now: now, before: before, unit: unit, since: since)
        case .volume: self.init(volume: StatChange(now: now, before: before), unit: unit, since: since)
        case .reps: self.init(.reps, now: now, before: before, unit: unit, since: since)
        case .duration: self.init(.duration, now: now, before: before, unit: unit, since: since)
        case .distance: self.init(.distance, now: now, before: before, unit: unit, since: since)
        }
    }
}

/// The latest reading against the last workout and a week, month and year ago. Spans without a reading are left out.
struct ProgressBadges: View {
    let points: [DatedValue]
    var spans = ProgressSpan.allCases
    /// Adds the change since this reading, such as the first in a chosen range.
    var first: DatedValue? = nil
    let badge: (_ now: Double, _ before: Double, _ since: String) -> ChangeBadge
    @ScaledMetric(relativeTo: .caption) private var width = 100.0

    var body: some View {
        let items = items
        if let now = points.last, !items.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: min(items.count == 4 ? width * 1.3 : width, 280)), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 10) {
                ForEach(items, id: \.0) { label, before in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).font(.caption2).foregroundStyle(Palette.muted)
                        badge(now.value, before.value, before.date.short)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var items: [(String, DatedValue)] {
        let found = spans.compactMap { span in span.baseline(in: points).map { (span.rawValue, $0) } }
        guard let first, first.date != points.last?.date, !found.contains(where: { $0.1.date == first.date }) else { return found }
        return found + [("Since \(first.date.short)", first)]
    }
}

struct ReadingTile: View {
    let label: String
    let value: String
    var suffix = ""
    var note: String? = nil
    var change: ChangeBadge? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption).foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title.weight(.semibold)).foregroundStyle(Palette.ink).monospacedDigit()
                if !suffix.isEmpty { Text(suffix).font(.footnote).foregroundStyle(Palette.muted) }
            }.lineLimit(1).minimumScaleFactor(0.6)
            if let change { change }
            if let note { Text(note).font(.caption2).foregroundStyle(Palette.muted) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(12).background(Palette.surface)
        .accessibilityElement(children: .combine)
    }
}

/// Tiles two across with hairlines between them.
struct ReadingGrid<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 1), GridItem(.flexible(), spacing: 1)], spacing: 1, content: content)
            .background(Palette.border).surface()
    }
}

extension PersonalRecord {
    func text(_ value: Double, unit: WeightUnit) -> String {
        switch metric {
        case .duration: "\(value.formatted(.number.precision(.fractionLength(0)))) s"
        case .distance: "\(value.formatted(.number.precision(.fractionLength(0)))) m"
        case .reps: "\(Int(value)) reps"
        default: unit.load(value)
        }
    }

    /// The new best against the one it beat.
    func badge(_ unit: WeightUnit) -> ChangeBadge { ChangeBadge(metric: metric, now: value, before: previous, unit: unit, since: "the previous best") }

    var kind: String {
        switch metric {
        case .estimate: "Estimated 1RM"
        case .load: "Heaviest load"
        case .duration: "Longest total time"
        case .distance: "Longest distance"
        default: "Most reps in a day"
        }
    }
}

struct RecordList: View {
    let records: [PersonalRecord]
    let unit: WeightUnit
    var limit = 3
    /// Drops the exercise name when every record belongs to one lift.
    var single = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(records.prefix(limit)) { record in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(single ? record.kind : record.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                        Text(record.date.short).font(.caption).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(record.text(record.value, unit: unit)).font(.headline).foregroundStyle(Palette.ink).monospacedDigit()
                        record.badge(unit)
                    }
                }
                .padding(.vertical, 9)
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension WorkoutDate {
    var short: String { formatted(.dateTime.month(.abbreviated).day()) }
    var long: String { formatted(.dateTime.weekday(.wide).month(.wide).day()) }
}
