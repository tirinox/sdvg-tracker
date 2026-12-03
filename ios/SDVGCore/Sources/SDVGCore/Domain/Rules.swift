import Foundation

// Normative rules: see the descriptions in shared/domain-fixtures/*.json.

public protocol VersionRef {
    var routineID: String { get }
    var effectiveFrom: LocalDate { get }
    var weekdays: Int { get }
    var archived: Bool { get }
    var hlc: String { get }
}

extension RoutineVersionRecord: VersionRef {}

public enum Rules {
    /// Per routine: the version with max (effective_from, hlc) among effective_from <= date,
    /// kept if not archived and its weekday bit is set.
    public static func routinesForDay<V: VersionRef>(_ date: LocalDate, _ versions: [V]) -> [String: V] {
        var current: [String: V] = [:]
        for v in versions where v.effectiveFrom <= date {
            if let cur = current[v.routineID],
               (cur.effectiveFrom, cur.hlc) >= (v.effectiveFrom, v.hlc) { continue }
            current[v.routineID] = v
        }
        let bit = 1 << Dates.weekdayIndex(date)
        return current.filter { !$0.value.archived && $0.value.weekdays & bit != 0 }
    }

    /// Adherence looks back this many days, today included.
    public static let adherenceDays = 30

    public struct Adherence: Hashable, Sendable {
        /// First day counted: the first scheduled day it was done, at most adherenceDays back; nil while it never was.
        public var from: LocalDate?
        public var done = 0
        /// Scheduled days since `from`: skipped ones are left out, today counts once it is done.
        public var total = 0
        /// Below the routine_warn_below setting: the routine is being skipped.
        public var warning = false
        /// done / total in whole percent, half up; nil while it was never done.
        public var percent: Int? { total > 0 ? (200 * done + total) / (2 * total) : nil }
    }

    public typealias CheckRef = (routineID: String, date: LocalDate, status: CheckStatus?)

    /// Per routine: its marks by day, whether a day is scheduled, and the first scheduled day it was done (up to today).
    private static func routineMarks<V: VersionRef>(
        today: LocalDate, versions: [V], checks: [CheckRef]
    ) -> [(rid: String, status: [LocalDate: CheckStatus], scheduled: (LocalDate) -> Bool, first: LocalDate?)] {
        // A cleared mark (nil status) is the same as no mark.
        var marks: [String: [LocalDate: CheckStatus]] = [:]
        for c in checks { marks[c.routineID, default: [:]][c.date] = c.status }
        return Dictionary(grouping: versions, by: \.routineID).map { rid, own in
            let status = marks[rid] ?? [:]
            let scheduled = { (d: LocalDate) in routinesForDay(d, own)[rid] != nil }
            let first = status.filter { $0.value == .done && $0.key <= today }.keys.sorted().first(where: scheduled)
            return (rid, status, scheduled, first)
        }
    }

    /// How regularly each routine is done over the last adherenceDays, but not before the first day it was done.
    public static func routineAdherence<V: VersionRef>(
        today: LocalDate, versions: [V], checks: [CheckRef], warnBelow: Int
    ) -> [String: Adherence] {
        let windowStart = Dates.addDays(today, 1 - adherenceDays)
        var result: [String: Adherence] = [:]
        for (rid, status, scheduled, first) in routineMarks(today: today, versions: versions, checks: checks) {
            var a = Adherence(from: first.map { max($0, windowStart) })
            var d = a.from
            while let day = d, day <= today {
                if scheduled(day) {
                    switch status[day] {
                    case .done: a.done += 1; a.total += 1
                    case .skipped: break
                    case .missed: a.total += 1
                    case nil: if day < today { a.total += 1 }
                    }
                }
                d = Dates.addDays(day, 1)
            }
            a.warning = a.percent.map { $0 < warnBelow } ?? false
            result[rid] = a
        }
        return result
    }

    /// A day of a routine: done, missed (scheduled, not marked, already past), skipped on purpose,
    /// pending (today, not marked yet) or off (not scheduled, or before the first day it was done).
    public enum DayMark: String, Sendable {
        case done, missed, skipped, pending, off
    }

    public struct RoutineHistory: Hashable, Sendable {
        /// The last adherenceDays days, oldest first; the last one is today.
        public var days: [DayMark] = []
        /// Done days in a row up to today: a miss ends it; skipped, off and pending days neither count nor end it.
        public var streak = 0
        /// The longest such run ever.
        public var best = 0

        public init() {}
    }

    /// Day by day marks and streaks of each routine (shared/domain-fixtures/routine_history.json).
    public static func routineHistory<V: VersionRef>(today: LocalDate, versions: [V], checks: [CheckRef]) -> [String: RoutineHistory] {
        let windowStart = Dates.addDays(today, 1 - adherenceDays)
        var result: [String: RoutineHistory] = [:]
        for (rid, status, scheduled, first) in routineMarks(today: today, versions: versions, checks: checks) {
            var h = RoutineHistory()
            // ponytail: walks every day since the first done one on each load; cache per routine if years of history get slow.
            var d = min(first ?? windowStart, windowStart)
            while d <= today {
                var mark = DayMark.off
                if scheduled(d) {
                    switch status[d] {
                    case .done: mark = .done
                    case .skipped: mark = .skipped
                    case .missed: mark = .missed
                    case nil: if let first, d >= first { mark = d < today ? .missed : .pending }
                    }
                }
                if mark == .done {
                    h.streak += 1
                    h.best = max(h.best, h.streak)
                } else if mark == .missed {
                    h.streak = 0
                }
                if d >= windowStart { h.days.append(mark) }
                d = Dates.addDays(d, 1)
            }
            result[rid] = h
        }
        return result
    }

    public struct PlannedMove: Hashable, Sendable {
        public var id: String
        public var taskID: String
        public var fromDate: LocalDate
        public var toDate: LocalDate
        public var kind: String
    }

    public struct RolloverTask: Sendable {
        public var id: String
        public var date: LocalDate?
        public var doneOn: LocalDate?
        public var deleted: Bool

        public init(id: String, date: LocalDate?, doneOn: LocalDate?, deleted: Bool) {
            self.id = id
            self.date = date
            self.doneOn = doneOn
            self.deleted = deleted
        }
    }

    /// One auto move per missed day for every open task planned before today.
    public static func planRollover(today: LocalDate, tasks: [RolloverTask]) -> (moves: [PlannedMove], dates: [String: LocalDate]) {
        var moves: [PlannedMove] = []
        var dates: [String: LocalDate] = [:]
        for t in tasks {
            guard t.doneOn == nil, !t.deleted, let start = t.date, start < today else { continue }
            var d = start
            while d < today {
                let next = Dates.addDays(d, 1)
                moves.append(PlannedMove(id: IDs.taskMove(t.id, d), taskID: t.id, fromDate: d, toDate: next, kind: "auto"))
                d = next
            }
            dates[t.id] = today
        }
        return (moves, dates)
    }

    public static func attentionLevel(moves: Int, thresholds: [Int]) -> Int {
        thresholds.filter { moves >= $0 }.count
    }

    /// How loudly to celebrate a task done after `moves` postpones:
    /// 0 just the check, 1 confetti, 2 fireworks, 3 big fireworks with applause.
    public static func celebrationLevel(moves: Int) -> Int {
        moves >= 10 ? 3 : moves >= 5 ? 2 : moves >= 1 ? 1 : 0
    }

    public enum DeadlineStatus: String, Sendable { case none, ok, soon, today, overdue }

    public static func deadlineStatus(
        now: LocalDateTime, dayStartHour: Int, createdOn: LocalDate,
        deadlineDate: LocalDate?, deadlineTime: LocalTime?, done: Bool
    ) -> DeadlineStatus {
        guard !done, let dd = deadlineDate else { return .none }
        let today = Dates.logicalDay(now, dayStartHour: dayStartHour)
        if let dt = deadlineTime, now >= "\(dd)T\(dt)" { return .overdue }
        if today > dd { return .overdue }
        if today == dd { return .today }
        let left = Dates.daysBetween(today, dd)
        let total = Dates.daysBetween(createdOn, dd)
        let elapsed = Dates.daysBetween(createdOn, today)
        if left <= 2 || (total > 0 && Double(elapsed) / Double(total) > 0.8) { return .soon }
        return .ok
    }

    public struct DayStats: Hashable, Sendable {
        public var done = 0
        public var skipped = 0
        public init(done: Int = 0, skipped: Int = 0) {
            self.done = done
            self.skipped = skipped
        }
    }

    /// Deleted tasks still count: the work was done. Cleared checks count as nothing.
    public static func dayStats(date: LocalDate, taskDoneOn: [LocalDate?], checks: [(date: LocalDate, status: CheckStatus?)]) -> DayStats {
        var s = DayStats(done: taskDoneOn.filter { $0 == date }.count)
        for c in checks where c.date == date {
            if c.status == .done { s.done += 1 } else if c.status == .skipped { s.skipped += 1 }
        }
        return s
    }

    /// Success days in the unbroken run of success/neutral days ending today; a neutral day keeps
    /// the streak without adding to it; today counts only once it is a success.
    public static func streak(today: LocalDate, days: [LocalDate: DayStats], minDone: Int) -> Int {
        enum Kind { case success, neutral, fail }
        func kind(_ d: LocalDate) -> Kind {
            let s = days[d] ?? DayStats()
            if s.done >= minDone { return .success }
            return s.skipped > 0 ? .neutral : .fail
        }
        var n = 0
        var d = kind(today) == .success ? today : Dates.addDays(today, -1)
        while true {
            switch kind(d) {
            case .fail: return n
            case .success: n += 1
            case .neutral: break
            }
            d = Dates.addDays(d, -1)
        }
    }

    public struct DayRecord: Hashable, Sendable {
        /// Day the previous record was first set; nil when nothing was done before today.
        public var bestDate: LocalDate?
        public var bestDone = 0
        public var todayDone = 0
        /// How many more to do today to beat the record.
        public var toBeat: Int { max(0, bestDone + 1 - todayDone) }
        public var broken: Bool { bestDone > 0 && todayDone > bestDone }
    }

    /// Most done in a day before today (earliest day on a tie) and how today compares to it.
    public static func dayRecord(today: LocalDate, days: [LocalDate: DayStats]) -> DayRecord {
        var r = DayRecord(todayDone: days[today]?.done ?? 0)
        for (d, s) in days where d < today && s.done > 0 {
            if s.done > r.bestDone || (s.done == r.bestDone && d < r.bestDate!) {
                r.bestDate = d
                r.bestDone = s.done
            }
        }
        return r
    }

    /// A done mark and the local moment it was written.
    public struct DoneMark: Hashable, Sendable {
        public var date: LocalDate
        public var at: LocalDateTime
        public init(date: LocalDate, at: LocalDateTime) { self.date = date; self.at = at }
    }

    public struct DayPace: Hashable, Sendable {
        /// Done by this time of day on an average day; nil with fewer than 3 days to go by.
        public var usual: Double?
        public var days = 0
    }

    public static let paceWindow = 28

    /// Minutes from the start of a logical day to a moment in it.
    static func paceOffset(_ date: LocalDate, _ at: LocalDateTime, dayStartHour: Int) -> Int {
        Dates.minutesBetween(Dates.dayEnd(Dates.addDays(date, -1), dayStartHour: dayStartHour), at)
    }

    /// How much is usually done by now's time of day (shared/domain-fixtures/day_pace.json).
    public static func dayPace(now: LocalDateTime, dayStartHour: Int, marks: [DoneMark]) -> DayPace {
        func offset(_ date: LocalDate, _ at: LocalDateTime) -> Int { paceOffset(date, at, dayStartHour: dayStartHour) }
        let today = Dates.logicalDay(now, dayStartHour: dayStartHour)
        let timed = marks.filter { Dates.logicalDay($0.at, dayStartHour: dayStartHour) == $0.date }
        guard let first = timed.map(\.date).min(), first < today else { return DayPace() }
        let from = max(first, Dates.addDays(today, -paceWindow))
        let days = Dates.daysBetween(from, today)
        let by = offset(today, now)
        let n = timed.filter { $0.date >= from && $0.date < today && offset($0.date, $0.at) <= by }.count
        return DayPace(usual: days < 3 ? nil : (Double(n) / Double(days) * 10).rounded() / 10, days: days)
    }

    /// Done so far by a minute of the day (minutes since the day started).
    public struct PacePoint: Hashable, Sendable {
        public var minute: Int
        public var done: Double
    }

    /// Today's done marks so far and the average day of the dayPace window, both counted up through the day.
    public static func paceCurves(now: LocalDateTime, dayStartHour: Int, marks: [DoneMark]) -> (today: [PacePoint], usual: [PacePoint]) {
        func offset(_ m: DoneMark) -> Int { paceOffset(m.date, m.at, dayStartHour: dayStartHour) }
        let today = Dates.logicalDay(now, dayStartHour: dayStartHour)
        let timed = marks.filter { Dates.logicalDay($0.at, dayStartHour: dayStartHour) == $0.date }
        let mine = timed.filter { $0.date == today }.map(offset).sorted()
        let todayCurve = [PacePoint(minute: 0, done: 0)]
            + mine.enumerated().map { PacePoint(minute: $1, done: Double($0 + 1)) }
            + [PacePoint(minute: paceOffset(today, now, dayStartHour: dayStartHour), done: Double(mine.count))]
        guard let first = timed.map(\.date).min(), first < today else { return (todayCurve, []) }
        let from = max(first, Dates.addDays(today, -paceWindow))
        let days = Double(Dates.daysBetween(from, today))
        let past = timed.filter { $0.date >= from && $0.date < today }.map(offset).sorted()
        // Every quarter of an hour: how many past marks came by then, per day.
        let usual = stride(from: 0, through: 24 * 60, by: 15).map { m in
            PacePoint(minute: m, done: Double(past.prefix { $0 <= m }.count) / days)
        }
        return (todayCurve, usual)
    }

    public struct WeekPace: Hashable, Sendable {
        public var now: Int
        public var last: Int
    }

    /// Done since Monday against last week at the same point: whole days by date, and on the same weekday
    /// only what was marked by now's time of day, so an unfinished today is not compared with a finished day.
    public static func weekPace(now: LocalDateTime, dayStartHour: Int, marks: [DoneMark]) -> WeekPace {
        let today = Dates.logicalDay(now, dayStartHour: dayStartHour)
        let monday = Dates.addDays(today, -Dates.weekdayIndex(today))
        let lastMonday = Dates.addDays(monday, -7), lastToday = Dates.addDays(today, -7)
        let cut = paceOffset(today, now, dayStartHour: dayStartHour)
        return WeekPace(
            now: marks.filter { $0.date >= monday && $0.date <= today }.count,
            last: marks.filter {
                $0.date >= lastMonday && ($0.date < lastToday
                    || $0.date == lastToday && paceOffset($0.date, $0.at, dayStartHour: dayStartHour) <= cut)
            }.count)
    }

    /// Levels 0...4 relative to personal history: quartiles of the non-zero counts.
    public static func heatmapLevels(_ counts: [Int]) -> [Int] {
        let v = counts.filter { $0 > 0 }.sorted()
        guard !v.isEmpty else { return counts.map { _ in 0 } }
        let q = [0.25, 0.5, 0.75].map { v[Int((Double(v.count) * $0).rounded(.up)) - 1] }
        return counts.map { c in c == 0 ? 0 : 1 + q.filter { c > $0 }.count }
    }

    public static let heatmapWeeks = 53

    /// Monday-first week columns; the last column is the week containing today.
    public static func heatmapGrid(today: LocalDate) -> [LocalDate] {
        let monday = Dates.addDays(today, -Dates.weekdayIndex(today))
        let first = Dates.addDays(monday, -7 * (heatmapWeeks - 1))
        return (0..<(heatmapWeeks * 7)).map { Dates.addDays(first, $0) }
    }

    public enum ScoreReason: String, Sendable { case now, deadline, postponed }

    /// Ranking for the "Now" screen: now + deadline + postpone components.
    /// Minutes from an exact start to now; the start lies on the logical day, so times before
    /// day_start_hour are after midnight.
    static func minutesSinceStart(now: LocalDateTime, settings s: Settings, time: LocalTime) -> Int {
        var day = Dates.logicalDay(now, dayStartHour: s.dayStartHour)
        if (Int(time.prefix(2)) ?? 0) < s.dayStartHour { day = Dates.addDays(day, 1) }
        return Dates.minutesBetween("\(day)T\(time)", now)
    }

    /// Whether an item's time has come today: without a time always; a part of the day from its start;
    /// an exact time from 30 minutes before it (shared/domain-fixtures/time_started.json).
    public static func hasStarted(now: LocalDateTime, settings s: Settings, timing: Timing) -> Bool {
        switch timing.kind {
        case .exact: return timing.time.map { minutesSinceStart(now: now, settings: s, time: $0) >= -30 } ?? true
        case .part:
            guard let part = timing.part else { return true }
            let order = PartOfDay.allCases
            return order.firstIndex(of: Dates.partOfDay(now, s))! >= order.firstIndex(of: part)!
        case .none: return true
        }
    }

    public static func nowScore(
        now: LocalDateTime, settings s: Settings, timing: Timing, deadline: DeadlineStatus, moves: Int
    ) -> (score: Int, reasons: [ScoreReason]) {
        var reasons: [ScoreReason] = []
        var nowPart = 0
        if timing.kind == .exact, let time = timing.time {
            let mins = minutesSinceStart(now: now, settings: s, time: time)
            if mins >= -30 && mins <= 60 { nowPart = 100 }
        } else if timing.kind == .part, timing.part == Dates.partOfDay(now, s) {
            nowPart = 50
        }
        if nowPart > 0 { reasons.append(.now) }
        let dl = [DeadlineStatus.overdue: 90, .today: 80, .soon: 60][deadline] ?? 0
        if dl > 0 { reasons.append(.deadline) }
        let postponed = min(moves * 8, 70)
        if postponed > 0 { reasons.append(.postponed) }
        return (nowPart + dl + postponed, reasons)
    }
}
