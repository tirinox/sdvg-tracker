import Foundation

/// One morning video shown on this device; the app keeps the log, the achievements read it.
public struct VideoViewing: Codable, Hashable, Sendable {
    public var file: String
    /// When it ended.
    public var at: LocalDateTime
    /// Played by itself in the morning, not from the settings button.
    public var morning: Bool
    public var seconds: Double
    public var toEnd: Bool

    public init(file: String, at: LocalDateTime, morning: Bool, seconds: Double, toEnd: Bool) {
        self.file = file
        self.at = at
        self.morning = morning
        self.seconds = seconds
        self.toEnd = toEnd
    }
}

/// Everything the achievements are counted from: nothing about them is stored.
public struct AchievementFacts: Sendable {
    public struct Task: Sendable {
        public var date: LocalDate?
        public var doneOn: LocalDate?
        /// When it was marked done, from the clock of done_on.
        public var doneAt: LocalDateTime?
        /// First planned day, or the day it was created.
        public var since: LocalDate?
        public var deadline: LocalDate?
        public var priority: Priority = .normal
        public var emoji: String?
        public var color = 0
        public var exactTime: LocalTime?
        public var moves = 0
        public var deleted = false
        public var deletedAt: LocalDateTime?

        public init(date: LocalDate? = nil, doneOn: LocalDate? = nil, doneAt: LocalDateTime? = nil, since: LocalDate? = nil,
                    deadline: LocalDate? = nil, priority: Priority = .normal, emoji: String? = nil, color: Int = 0,
                    exactTime: LocalTime? = nil, moves: Int = 0, deleted: Bool = false, deletedAt: LocalDateTime? = nil) {
            self.date = date
            self.doneOn = doneOn
            self.doneAt = doneAt
            self.since = since
            self.deadline = deadline
            self.priority = priority
            self.emoji = emoji
            self.color = color
            self.exactTime = exactTime
            self.moves = moves
            self.deleted = deleted
            self.deletedAt = deletedAt
        }
    }

    public struct Check: Sendable {
        public var routineID: String
        public var date: LocalDate
        public var status: CheckStatus?
        public var at: LocalDateTime?

        public init(routineID: String, date: LocalDate, status: CheckStatus?, at: LocalDateTime? = nil) {
            self.routineID = routineID
            self.date = date
            self.status = status
            self.at = at
        }
    }

    public var today: LocalDate
    public var settings = Settings()
    public var tasks: [Task] = []
    public var checks: [Check] = []
    public var versions: [RoutineVersionRecord] = []
    /// Days something was postponed from.
    public var movedFrom: Set<LocalDate> = []
    public var videos: [VideoViewing] = []
    /// Videos in the catalog; nil while not known.
    public var videoCatalog: Int?

    public init(today: LocalDate) { self.today = today }
}

public struct Achievement: Identifiable, Sendable {
    public enum Category: String, CaseIterable, Sendable {
        case volume, day, streaks, procrastination, time, video, secret

        public var title: String {
            switch self {
            case .volume: tr("Объём", "Volume")
            case .day: tr("За сутки", "In a day")
            case .streaks: tr("Серии", "Streaks")
            case .procrastination: tr("Против прокрастинации", "Against procrastination")
            case .time: tr("Время суток", "Time of day")
            case .video: tr("Утреннее кино", "Morning movies")
            case .secret: tr("Секретные", "Secret")
            }
        }
    }

    public let id: String
    public let category: Category
    /// SF Symbol.
    public let icon: String
    let ru: String
    let en: String
    /// Own names of the tiers, when they have them.
    let tierNames: [(ru: String, en: String)]
    public internal(set) var thresholds: [Int]
    let condition: @Sendable (Int) -> String

    public var secret: Bool { category == .secret }
    public var name: String { tr(ru, en) }

    /// The name of a tier (1...5): its own, or the achievement's.
    public func name(tier: Int) -> String {
        tierNames.indices.contains(tier - 1) ? tr(tierNames[tier - 1].ru, tierNames[tier - 1].en) : name
    }

    /// What it takes to reach a threshold.
    public func condition(_ n: Int) -> String { condition(n) }

    /// Points for reaching a tier, as in MMOs: 10 more for each step up; a secret one is worth 10.
    public static func points(tier: Int) -> Int { tier * 10 }
}

public struct AchievementProgress: Identifiable, Sendable {
    public var achievement: Achievement
    public var id: String { achievement.id }
    /// Best value so far.
    public var value: Int
    /// The day each tier was reached, oldest first: as many as the tier.
    public var earned: [LocalDate]

    public var tier: Int { earned.count }
    public var maxTier: Int { achievement.thresholds.count }
    public var next: Int? { tier < maxTier ? achievement.thresholds[tier] : nil }
    public var points: Int { (0..<tier).reduce(0) { $0 + Achievement.points(tier: $1 + 1) } }
}

public enum Achievements {
    public static let tiers = [(ru: "Бронза", en: "Bronze"), (ru: "Серебро", en: "Silver"), (ru: "Золото", en: "Gold"),
                               (ru: "Платина", en: "Platinum"), (ru: "Алмаз", en: "Diamond")]

    public static func tierName(_ tier: Int) -> String {
        tiers.indices.contains(tier - 1) ? tr(tiers[tier - 1].ru, tiers[tier - 1].en) : ""
    }

    private static func a(_ id: String, _ category: Achievement.Category, _ icon: String, _ ru: String, _ en: String,
                          _ thresholds: [Int], names: [(ru: String, en: String)] = [],
                          _ condition: @escaping @Sendable (Int) -> String) -> Achievement {
        Achievement(id: id, category: category, icon: icon, ru: ru, en: en, tierNames: names, thresholds: thresholds, condition: condition)
    }

    private static let ladder = [5, 25, 100, 250, 500]
    private static let days = [1, 7, 30, 100, 365]

    private static func tasksN(_ n: Int) -> String { trn(n, ru: ("дело", "дела", "дел"), en: ("task", "tasks")) }
    private static func daysN(_ n: Int) -> String { trn(n, ru: ("день", "дня", "дней"), en: ("day", "days")) }
    private static func timesN(_ n: Int) -> String { trn(n, ru: ("раз", "раза", "раз"), en: ("time", "times")) }

    public static let catalog: [Achievement] = [
        // Volume
        a("doer", .volume, "checkmark.seal", "Делатель", "Doer", [10, 50, 200, 1000, 5000],
          names: [("Разогрев", "Warm-up"), ("Делатель", "Doer"), ("Машина", "Machine"), ("Тысячник", "Thousander"),
                  ("Бульдозер реальности", "Reality bulldozer")]) { tr("Сделать \(tasksN($0))", "Finish \(tasksN($0))") },
        a("clockwork", .volume, "gearshape.2", "Часовой механизм", "Clockwork", [30, 100, 365, 1000, 3000],
          names: [("Привычка проклюнулась", "A habit sprouts"), ("На автопилоте", "On autopilot"), ("Часовой механизм", "Clockwork"),
                  ("Швейцарские часы", "Swiss watch"), ("Вечный двигатель", "Perpetual motion")]) {
            tr("Отметить \(trn($0, ru: ("рутину", "рутины", "рутин"), en: ("routine", "routines")))", "Check off \($0) routines")
        },
        a("emoji", .volume, "face.smiling", "Эмодзи-коллекционер", "Emoji collector", [10, 25, 50, 100, 200]) {
            tr("Сделать дела с \($0) разными эмодзи", "Finish tasks with \($0) different emoji")
        },
        // In a day
        a("storm", .day, "bolt", "Дофаминовый шторм", "Dopamine storm", [5, 10, 15, 20, 30],
          names: [("Разгон", "Revving up"), ("Турбо", "Turbo"), ("Гиперфокус", "Hyperfocus"), ("Шторм", "Storm"),
                  ("Режим бога", "God mode")]) { tr("Сделать \($0) за один день", "Get \($0) done in one day") },
        a("rival", .day, "figure.fencing", "Сам себе соперник", "Your own rival", [1, 3, 10, 25, 50]) {
            tr("Побить рекорд дня \(timesN($0))", "Beat your day record \(timesN($0))")
        },
        a("clean", .day, "sparkles", "Чистый лист", "Clean slate", days) {
            tr("\(daysN($0)), когда все дела дня сделаны", "\(daysN($0)) with every task of the day done")
        },
        a("nored", .day, "checkmark.circle", "Без единой красной", "Not a single red", days) {
            tr("\(daysN($0)), когда все рутины дня сделаны", "\(daysN($0)) with every routine of the day done")
        },
        // Streaks
        a("fire", .streaks, "flame", "Огонёк", "Spark", [3, 7, 30, 100, 365],
          names: [("Искра", "Spark"), ("Огонёк", "Flame"), ("Костёр", "Bonfire"), ("Сотка", "Hundred"), ("Вечный огонь", "Eternal flame")]) {
            tr("Серия \(trn($0, ru: ("день", "дня", "дней"), en: ("day", "days"))) подряд", "A \($0)-day streak")
        },
        a("ritual", .streaks, "repeat", "Ритуал", "Ritual", [7, 21, 66, 180, 365]) {
            tr("Одна рутина \(daysN($0)) подряд без пропусков", "One routine \($0) days in a row")
        },
        a("trend", .streaks, "chart.line.uptrend.xyaxis", "Восходящий тренд", "Uptrend", [2, 4, 8, 16, 26]) {
            tr("\(trn($0, ru: ("неделя", "недели", "недель"), en: ("week", "weeks"))) подряд лучше прошлой",
               "\($0) weeks in a row better than the one before")
        },
        a("phoenix", .streaks, "bird", "Феникс", "Phoenix", [1, 3, 10, 25, 50]) {
            tr("Вернуться после трёх пустых дней \(timesN($0))", "Come back after three empty days \(timesN($0))")
        },
        // Against procrastination
        a("necro", .procrastination, "wand.and.stars", "Некромант", "Necromancer", [1, 5, 20, 50, 100]) {
            tr("Сделать \(tasksN($0)), перенесённых 3 раза и больше", "Finish \(tasksN($0)) postponed 3 times or more")
        },
        a("tamer", .procrastination, "tortoise", "Укротитель долгостроя", "Slowpoke tamer", [1, 3, 10, 25, 50]) {
            tr("Сделать \(tasksN($0)), перенесённых 10 раз и больше", "Finish \(tasksN($0)) postponed 10 times or more")
        },
        a("backlog", .procrastination, "archivebox", "Из глубин бэклога", "From the depths of the backlog", [1, 5, 20, 50, 100]) {
            tr("Закрыть \(tasksN($0)) через месяц и больше", "Close \(tasksN($0)) a month or more after planning")
        },
        a("frog", .procrastination, "leaf", "Съешь лягушку", "Eat the frog", ladder) {
            tr("Сделать важное до полудня \(timesN($0))", "Do something important before noon \(timesN($0))")
        },
        a("early", .procrastination, "hourglass.bottomhalf.filled", "Раньше срока", "Ahead of time", ladder) {
            tr("Сделать \(tasksN($0)) раньше дня дедлайна", "Finish \(tasksN($0)) before the deadline day")
        },
        a("adrenaline", .procrastination, "exclamationmark.triangle", "Адреналинщик", "Adrenaline junkie", ladder) {
            tr("Сделать \(tasksN($0)) в день дедлайна", "Finish \(tasksN($0)) on the deadline day")
        },
        // Time of day
        a("lark", .time, "sunrise", "Жаворонок", "Early bird", ladder) { tr("Сделать \(tasksN($0)) до 8:00", "Get \($0) done before 8:00") },
        a("night", .time, "moon.stars", "Ночной дозор", "Night watch", ladder) {
            tr("Сделать \(tasksN($0)) после полуночи", "Get \($0) done after midnight")
        },
        a("morning", .time, "sun.max", "Утро удалось", "Good morning indeed", [3, 15, 50, 150, 365]) {
            tr("\(daysN($0)), когда всё утреннее сделано до начала дня", "\(daysN($0)) with every morning routine done by midday")
        },
        a("punctual", .time, "clock", "Пунктуальность", "Punctual", ladder) {
            tr("Сделать \(tasksN($0)) в пределах 15 минут от их времени", "Finish \(tasksN($0)) within 15 minutes of their time")
        },
        // Morning movies
        a("collector", .video, "film.stack", "Коллекционер рассветов", "Sunrise collector", [5, 15, 30, 45, 50],
          names: [("Зритель", "Viewer"), ("Завсегдатай", "Regular"), ("Киноклуб", "Film club"), ("Синефил", "Cinephile"),
                  ("Полная коллекция", "Full collection")]) { tr("Посмотреть \($0) разных заставок", "Watch \($0) different videos") },
        a("goodmorning", .video, "sun.horizon", "Доброе утро, страна", "Good morning, world", [3, 7, 30, 100, 365]) {
            tr("Утренняя заставка \(daysN($0)) подряд", "A morning video \($0) days in a row")
        },
        a("moviegoer", .video, "popcorn", "Киноман", "Moviegoer", ladder) {
            tr("Досмотреть заставку до конца \(timesN($0))", "Watch a video to the end \(timesN($0))")
        },
        a("quickstart", .video, "hare", "С места в карьер", "Off to a flying start", [3, 15, 50, 150, 365]) {
            tr("Сделать первое дело за 15 минут после заставки: \(daysN($0))", "First thing done within 15 minutes of the video: \(daysN($0))")
        },
        a("asplanned", .video, "list.bullet.clipboard", "Всё по плану", "All according to plan", days) {
            tr("\(daysN($0)): к вечеру закрыто всё из утренней сводки", "\(daysN($0)) closing everything from the morning summary")
        },
        // Secret
        a("rainbow", .secret, "rainbow", "Радуга", "Rainbow", [1]) { _ in tr("За день сделаны дела всех цветов", "Tasks of every color done in one day") },
        a("kondo", .secret, "trash", "Мари Кондо", "Marie Kondo", [1]) { _ in tr("Удалить 10 дел за день", "Delete 10 tasks in one day") },
        a("honest", .secret, "hand.raised", "Честный человек", "Honest soul", [1]) { _ in
            tr("10 раз отметить рутину «Не сделано»", "Mark a routine “Not done” 10 times")
        },
        a("newyear", .secret, "gift", "Новогодний подвиг", "New Year’s feat", [1]) { _ in
            tr("Сделать дело 31 декабря после 23:00", "Get something done on December 31 after 23:00")
        },
        a("impatient", .secret, "forward", "Нетерпеливый", "Impatient", [1]) { _ in tr("Закрыть заставку быстрее 2 секунд", "Close a video within 2 seconds") },
        a("dejavu", .secret, "arrow.triangle.2.circlepath", "Дежавю", "Déjà vu", [1]) { _ in
            tr("Одна заставка выпала в третий раз", "The same video for the third time")
        },
        a("numberone", .secret, "1.circle", "Номер один", "Number one", [1]) { _ in tr("Увидеть самую первую заставку", "See the very first video") },
        a("nightshow", .secret, "moon.zzz", "Ночной сеанс", "Midnight show", [1]) { _ in
            tr("Включить заставку после полуночи", "Play a video after midnight")
        },
    ]

    typealias Point = (date: LocalDate, value: Int)
    typealias Points = [Point]

    /// Each date one more: the count reached on that day.
    static func counted(_ dates: [LocalDate]) -> Points {
        dates.sorted().enumerated().map { Point($1, $0 + 1) }
    }

    /// Tiers reached by the best value over time.
    static func progress(_ a: Achievement, _ points: Points) -> AchievementProgress {
        var best = 0
        var earned: [LocalDate] = []
        for p in points.sorted(by: { $0.date < $1.date }) {
            best = max(best, p.value)
            while earned.count < a.thresholds.count, best >= a.thresholds[earned.count] { earned.append(p.date) }
        }
        return AchievementProgress(achievement: a, value: best, earned: earned)
    }

    /// Every achievement with its progress, in catalog order.
    public static func compute(_ f: AchievementFacts) -> [AchievementProgress] {
        let s = f.settings, h = s.dayStartHour, today = f.today
        let doneTasks = f.tasks.filter { $0.doneOn != nil }
        let doneChecks = f.checks.filter { $0.status == .done }
        /// A moment counts only on the logical day it was marked for (late marks of past days don't).
        func onDay(_ at: LocalDateTime?, _ date: LocalDate) -> LocalDateTime? {
            at.flatMap { Dates.logicalDay($0, dayStartHour: h) == date ? $0 : nil }
        }
        let marks: [(date: LocalDate, at: LocalDateTime?)] =
            doneTasks.map { ($0.doneOn!, $0.doneAt) } + doneChecks.map { ($0.date, $0.at) }

        var doneByDay: [LocalDate: Int] = [:], skippedByDay: [LocalDate: Int] = [:], tasksByDay: [LocalDate: Int] = [:]
        for m in marks { doneByDay[m.date, default: 0] += 1 }
        for t in doneTasks { tasksByDay[t.doneOn!, default: 0] += 1 }
        for c in f.checks where c.status == .skipped { skippedByDay[c.date, default: 0] += 1 }
        let activeDays = doneByDay.keys.filter { $0 <= today }.sorted()
        let firstDay = ([activeDays.first] + [f.versions.map(\.effectiveFrom).min()]).compactMap { $0 }.min() ?? today
        let allDays = stride(from: 0, through: max(0, Dates.daysBetween(firstDay, today)), by: 1).map { Dates.addDays(firstDay, $0) }

        var status: [String: [LocalDate: CheckStatus]] = [:], doneAt: [String: [LocalDate: LocalDateTime]] = [:]
        for c in f.checks {
            status[c.routineID, default: [:]][c.date] = c.status
            if c.status == .done, let at = c.at { doneAt[c.routineID, default: [:]][c.date] = at }
        }
        let scheduledByDay = Dictionary(uniqueKeysWithValues: allDays.map { ($0, Rules.routinesForDay($0, f.versions)) })

        // Every scheduled routine of a day done or skipped (true with none scheduled).
        func routinesClosed(_ d: LocalDate) -> Bool {
            (scheduledByDay[d] ?? [:]).keys.allSatisfy { let st = status[$0]?[d]; return st == .done || st == .skipped }
        }
        let openToday = f.tasks.contains { $0.date == today && $0.doneOn == nil && !$0.deleted }
        // Nothing left undone among the tasks of a day.
        func tasksClosed(_ d: LocalDate) -> Bool { !f.movedFrom.contains(d) && (d < today || !openToday) }

        var p: [String: Points] = [:]
        p["doer"] = counted(doneTasks.map { $0.doneOn! })
        p["clockwork"] = counted(doneChecks.map(\.date))
        var emojis = Set<String>()
        p["emoji"] = doneTasks.sorted { $0.doneOn! < $1.doneOn! }.compactMap { t -> Point? in
            guard let e = t.emoji, !e.isEmpty else { return nil }
            emojis.insert(e)
            return (t.doneOn!, emojis.count)
        }
        p["storm"] = doneByDay.map { Point($0.key, $0.value) }
        var record = 0, beaten = 0
        p["rival"] = activeDays.compactMap { d -> Point? in
            let n = doneByDay[d]!
            defer { record = max(record, n) }
            guard record > 0, n > record else { return nil }
            beaten += 1
            return (d, beaten)
        }
        p["clean"] = counted(activeDays.filter { (tasksByDay[$0] ?? 0) > 0 && tasksClosed($0) })
        p["nored"] = counted(allDays.filter { d in
            !(scheduledByDay[d] ?? [:]).isEmpty && routinesClosed(d) && (scheduledByDay[d]!.keys.contains { status[$0]?[d] == .done })
        })

        var run = 0
        p["fire"] = allDays.compactMap { d -> Point? in
            if (doneByDay[d] ?? 0) >= s.streakMinDone {
                run += 1
                return (d, run)
            }
            // Today is not over yet; a skipped day keeps the streak without adding to it.
            if d < today && (skippedByDay[d] ?? 0) == 0 { run = 0 }
            return nil
        }
        var ritual: Points = []
        for rid in Set(f.versions.map(\.routineID)) {
            var r = 0
            for d in allDays where scheduledByDay[d]?[rid] != nil {
                switch status[rid]?[d] {
                case .done: r += 1; ritual.append((d, r))
                case .missed: r = 0
                case nil: if d < today { r = 0 }
                case .skipped: break
                }
            }
        }
        p["ritual"] = ritual
        // Whole weeks only, Monday to Sunday.
        let thisMonday = Dates.addDays(today, -Dates.weekdayIndex(today))
        var trend: Points = []
        var week = Dates.addDays(firstDay, -Dates.weekdayIndex(firstDay)), last: Int?, up = 0
        while week < thisMonday {
            let n = (0..<7).reduce(0) { $0 + (doneByDay[Dates.addDays(week, $1)] ?? 0) }
            up = last.map { n > $0 } == true ? up + 1 : 0
            if up > 0 { trend.append((Dates.addDays(week, 6), up)) }
            last = n
            week = Dates.addDays(week, 7)
        }
        p["trend"] = trend
        p["phoenix"] = counted(zip(activeDays, activeDays.dropFirst()).filter { Dates.daysBetween($0, $1) > 3 }.map(\.1))

        p["necro"] = counted(doneTasks.filter { $0.moves >= 3 }.map { $0.doneOn! })
        p["tamer"] = counted(doneTasks.filter { $0.moves >= 10 }.map { $0.doneOn! })
        p["backlog"] = counted(doneTasks.filter { Dates.daysBetween($0.since ?? $0.doneOn!, $0.doneOn!) >= 30 }.map { $0.doneOn! })
        func beforeNoon(_ at: LocalDateTime?, _ d: LocalDate) -> Bool { onDay(at, d).map { (h..<12).contains(Dates.hour(of: $0)) } ?? false }
        p["frog"] = counted(
            doneTasks.filter { $0.priority == .high && beforeNoon($0.doneAt, $0.doneOn!) }.map { $0.doneOn! }
            + doneChecks.filter { scheduledByDay[$0.date]?[$0.routineID]?.priority == .high && beforeNoon($0.at, $0.date) }.map(\.date))
        p["early"] = counted(doneTasks.filter { t in t.deadline.map { t.doneOn! < $0 } ?? false }.map { $0.doneOn! })
        p["adrenaline"] = counted(doneTasks.filter { $0.deadline == $0.doneOn }.map { $0.doneOn! })

        p["lark"] = counted(marks.filter { m in onDay(m.at, m.date).map { (h..<8).contains(Dates.hour(of: $0)) } ?? false }.map(\.date))
        p["night"] = counted(marks.filter { m in onDay(m.at, m.date).map { !$0.hasPrefix(m.date) } ?? false }.map(\.date))
        p["morning"] = counted(allDays.filter { d in
            let morning = (scheduledByDay[d] ?? [:]).filter { sectionOf($0.value.timing, s) == .morning }.keys
            return !morning.isEmpty && morning.allSatisfy { rid in
                onDay(doneAt[rid]?[d], d).map { Dates.hour(of: $0) < s.partDayFrom } ?? false
            }
        })
        p["punctual"] = counted(doneTasks.filter { t in
            guard let time = t.exactTime, let at = onDay(t.doneAt, t.doneOn!) else { return false }
            // A time before the day starts belongs to the next calendar date.
            let date = (Int(time.prefix(2)) ?? 0) < h ? Dates.addDays(t.doneOn!, 1) : t.doneOn!
            return abs(Dates.minutesBetween("\(date)T\(time)", at)) <= 15
        }.map { $0.doneOn! })

        let videos = f.videos.sorted { $0.at < $1.at }
        func vday(_ v: VideoViewing) -> LocalDate { Dates.logicalDay(v.at, dayStartHour: h) }
        var seen: [String: Int] = [:]
        var collector: Points = [], dejavu: [LocalDate] = []
        for v in videos {
            seen[v.file, default: 0] += 1
            collector.append((vday(v), seen.count))
            if seen[v.file] == 3 { dejavu.append(vday(v)) }
        }
        p["collector"] = collector
        let morningDays = Set(videos.filter(\.morning).map(vday)).sorted()
        run = 0
        p["goodmorning"] = morningDays.enumerated().map { i, d -> Point in
            run = i > 0 && Dates.daysBetween(morningDays[i - 1], d) == 1 ? run + 1 : 1
            return (d, run)
        }
        p["moviegoer"] = counted(videos.filter(\.toEnd).map(vday))
        let markMoments = marks.compactMap(\.at)
        p["quickstart"] = counted(Set(videos.filter { v in
            v.morning && markMoments.contains { (0...15).contains(Dates.minutesBetween(v.at, $0)) }
        }.map(vday)).sorted())
        p["asplanned"] = counted(morningDays.filter { $0 <= today && tasksClosed($0) && routinesClosed($0) })

        var colors: [LocalDate: Set<Int>] = [:]
        for t in doneTasks { colors[t.doneOn!, default: []].insert((t.color % 12 + 12) % 12) }
        p["rainbow"] = counted(colors.filter { $0.value.count == 12 }.map(\.key))
        var deletions: [LocalDate: Int] = [:]
        for t in f.tasks where t.deleted { if let at = t.deletedAt { deletions[Dates.logicalDay(at, dayStartHour: h), default: 0] += 1 } }
        p["kondo"] = counted(deletions.filter { $0.value >= 10 }.map(\.key))
        p["honest"] = counted(f.checks.filter { $0.status == .missed }.map(\.date)).dropFirst(9).map { Point($0.date, 1) }
        p["newyear"] = counted(markMoments.filter { $0.dropFirst(4).hasPrefix("-12-31T") && Dates.hour(of: $0) >= 23 }.map { String($0.prefix(10)) })
        p["impatient"] = counted(videos.filter { !$0.toEnd && $0.seconds < 2 }.map(vday))
        p["dejavu"] = counted(dejavu)
        p["numberone"] = counted(videos.filter { $0.file == "goodmorning-001.mp4" }.map(vday))
        p["nightshow"] = counted(videos.filter { !$0.morning && Dates.hour(of: $0.at) < h }.map(vday))

        return catalog.map { def in
            var a = def
            if a.id == "collector", let n = f.videoCatalog { a.thresholds[4] = max(a.thresholds[3] + 1, n) }
            return progress(a, p[a.id] ?? [])
        }
    }
}
