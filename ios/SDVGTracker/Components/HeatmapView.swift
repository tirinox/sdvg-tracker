import SDVGCore
import Charts
import SwiftUI

/// GitHub-style activity: 53 Monday-first week columns, opened at the latest week.
struct HeatmapView: View {
    @Environment(AppModel.self) private var model
    var cells: [StatsView.Cell]

    private var weeks: [[StatsView.Cell]] {
        stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 3) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { i, week in
                        VStack(alignment: .leading, spacing: 3) {
                            // The label may overflow into the next columns without widening this one.
                            Color.clear.frame(width: 13, height: 11).overlay(alignment: .leading) {
                                Text(monthLabel(i)).font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
                            }
                            ForEach(week, id: \.date) { cell in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(cell.level < 0 ? Color.clear : Palette.heat[cell.level])
                                    .frame(width: 13, height: 13)
                                    .onTapGesture {
                                        guard cell.level >= 0 else { return }
                                        model.dayDate = cell.date
                                        model.tab = .day
                                    }
                                    .accessibilityLabel("\(Fmt.shortDate(cell.date)): \(cell.count)")
                            }
                        }
                    }
                }
            }
            .defaultScrollAnchor(.trailing)
            HStack(spacing: 3) {
                Text(tr("меньше", "less"))
                ForEach(0..<5) { RoundedRectangle(cornerRadius: 2).fill(Palette.heat[$0]).frame(width: 10, height: 10) }
                Text(tr("больше", "more"))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private func monthLabel(_ i: Int) -> String {
        let m = weeks[i][0].date.dropFirst(5).prefix(2)
        let prev = i > 0 ? weeks[i - 1][0].date.dropFirst(5).prefix(2) : ""
        return m != prev ? Fmt.month(weeks[i][0].date) : ""
    }
}

/// Which chart the Now screen shows; this device only.
enum ActivityChart: String {
    case heatmap, bars
}

/// The same days as stacked bars: done tasks, done routines, skipped routines in grey; opened at the last 5 weeks.
struct ActivityBarsView: View {
    @Environment(AppModel.self) private var model
    /// Monday-first weeks up to the end of this one, as for the heatmap.
    var cells: [StatsView.Cell]
    @State private var picked: Date?

    var body: some View {
        let tasks = tr("Дела", "Tasks"), routines = tr("Рутины", "Routines"), skipped = tr("Пропущено", "Skipped")
        let mondays = stride(from: 0, to: cells.count, by: 7).map { calendarDate(cells[$0].date) }
        Chart(cells, id: \.date) { c in
            let x = PlottableValue.value("Day", calendarDate(c.date), unit: .day)
            BarMark(x: x, y: .value("N", c.tasks)).foregroundStyle(by: .value("Kind", tasks))
            BarMark(x: x, y: .value("N", c.routines)).foregroundStyle(by: .value("Kind", routines))
            BarMark(x: x, y: .value("N", c.skipped)).foregroundStyle(by: .value("Kind", skipped))
        }
        .chartForegroundStyleScale([tasks: Palette.ok, routines: Palette.color(7), skipped: Color.gray.opacity(0.5)])
        .chartXAxis {
            AxisMarks(values: mondays) {
                AxisGridLine()
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartScrollableAxes(.horizontal)
        // Whole weeks from a Monday, so the first label is never cut.
        .chartXVisibleDomain(length: 35 * 24 * 3600)
        .chartScrollPosition(initialX: mondays.suffix(5).first ?? .now)
        .chartXSelection(value: $picked)
        .chartGesture { proxy in SpatialTapGesture().onEnded { proxy.selectXValue(at: $0.location.x) } }
        .onChange(of: picked) {
            guard let picked else { return }
            self.picked = nil
            let d = String(Dates.localNow(picked).prefix(10))
            guard cells.contains(where: { $0.date == d && $0.level >= 0 }) else { return }
            model.dayDate = d
            model.tab = .day
        }
        .frame(height: 180)
    }
}
