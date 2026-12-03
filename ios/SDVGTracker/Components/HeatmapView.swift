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

/// The same days as stacked bars: done routines at the bottom, done tasks above, skipped routines in grey on top;
/// opened at the last 5 weeks. A tap on a day shows its numbers against the average day.
struct ActivityBarsView: View {
    /// Monday-first weeks up to the end of this one, as for the heatmap.
    var cells: [StatsView.Cell]
    @State private var picked: Date?
    @State private var selected: LocalDate?

    var body: some View {
        let tasks = tr("Дела", "Tasks"), routines = tr("Рутины", "Routines"), skipped = tr("Пропущено", "Skipped")
        let mondays = stride(from: 0, to: cells.count, by: 7).map { calendarDate(cells[$0].date) }
        Chart {
            ForEach(cells, id: \.date) { c in
                let x = PlottableValue.value("Day", calendarDate(c.date), unit: .day)
                // Stacked in mark order, bottom first.
                BarMark(x: x, y: .value("N", c.routines)).foregroundStyle(by: .value("Kind", routines))
                BarMark(x: x, y: .value("N", c.tasks)).foregroundStyle(by: .value("Kind", tasks))
                BarMark(x: x, y: .value("N", c.skipped)).foregroundStyle(by: .value("Kind", skipped))
            }
            if let c = cells.first(where: { $0.date == selected }) {
                RuleMark(x: .value("Day", calendarDate(c.date), unit: .day))
                    .foregroundStyle(Color.secondary.opacity(0.4))
                    .annotation(position: .top, spacing: 0,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { tip(c) }
            }
        }
        .chartForegroundStyleScale([routines: Palette.color(7), tasks: Palette.ok, skipped: Color.gray.opacity(0.5)])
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
            // A second tap on the same day, or a tap on a future one, hides the tip.
            selected = d != selected && cells.contains(where: { $0.date == d && $0.level >= 0 }) ? d : nil
        }
        .frame(height: 180)
    }

    private func tip(_ c: StatsView.Cell) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Fmt.shortDate(c.date)).font(.caption.weight(.semibold))
            row(Palette.ok, tr("Дела", "Tasks"), c.tasks)
            row(Palette.color(7), tr("Рутины", "Routines"), c.routines)
            if c.skipped > 0 { row(Color.gray.opacity(0.5), tr("Пропущено", "Skipped"), c.skipped) }
            row(nil, tr("Всего", "Total"), c.count).fontWeight(.semibold)
            if let verdict = verdict(c) { Text(verdict).foregroundStyle(Color.secondary) }
        }
        .font(.caption2)
        .foregroundStyle(Color.primary)
        .padding(8)
        // Materials render black inside chart annotations.
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
        .frame(maxWidth: 200)
    }

    private func row(_ color: Color?, _ label: String, _ n: Int) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color ?? .clear).frame(width: 6, height: 6)
            Text(label)
            Spacer(minLength: 8)
            Text("\(n)").monospacedDigit()
        }
    }

    /// The day against the others since the first active one, today included.
    private func verdict(_ c: StatsView.Cell) -> String? {
        guard let first = cells.firstIndex(where: { $0.count > 0 }) else { return nil }
        let days = cells[first...].filter { $0.level >= 0 }.map(\.count)
        guard days.count > 1 else { return nil }
        let avg = Double(days.reduce(0, +)) / Double(days.count)
        let avgText = avg.formatted(.number.precision(.fractionLength(0...1)))
        let diff = Int((Double(c.count) / avg * 100 - 100).rounded())
        let vsAvg = abs(diff) < 5
            ? tr("Как в среднем (\(avgText))", "About average (\(avgText))")
            : diff > 0
                ? tr("На \(diff)% выше среднего (\(avgText))", "\(diff)% above average (\(avgText))")
                : tr("На \(-diff)% ниже среднего (\(avgText))", "\(-diff)% below average (\(avgText))")
        let better = Int((Double(days.filter { $0 < c.count }.count) / Double(days.count) * 100).rounded())
        return vsAvg + "\n" + tr("Лучше \(better)% дней", "Better than \(better)% of days")
    }
}

/// Under the activity chart: routines and tasks done this week so far against last week at the same point.
struct WeekPaceView: View {
    var routines: Rules.WeekPace
    var tasks: Rules.WeekPace
    /// Days from Monday to today, both included: 1 on a Monday.
    var days: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(days == 1 ? tr("Сегодня против прошлого понедельника к этому часу", "Today vs last Monday by this hour")
                 : tr("С понедельника против прошлой недели к этому же часу", "Since Monday vs last week by this same hour"))
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 16) {
                kind(Palette.color(7), tr("Рутины", "Routines"), routines)
                kind(Palette.ok, tr("Дела", "Tasks"), tasks)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func kind(_ color: Color, _ label: String, _ pace: Rules.WeekPace) -> some View {
        let (delta, tint) = Self.delta(pace.now, pace.last)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(pace.now)").font(.title3.bold()).monospacedDigit()
                Text(delta).font(.caption.weight(.semibold)).foregroundStyle(tint)
            }
            Text(tr("было \(pace.last)", "was \(pace.last)")).font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// "+33%" / "−20%" against last week; a plain count when last week had none.
    static func delta(_ now: Int, _ last: Int) -> (String, Color) {
        let tint = now > last ? Palette.ok : now < last ? Palette.danger : Color.secondary
        guard last > 0 else { return (now > 0 ? "+\(now)" : "=", tint) }
        let pct = Int((Double(now - last) / Double(last) * 100).rounded())
        return (pct == 0 ? "=" : pct > 0 ? "↑ \(pct)%" : "↓ \(-pct)%", tint)
    }
}
