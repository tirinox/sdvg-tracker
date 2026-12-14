import XCTest

@testable import SDVGCore

final class AchievementsTests: XCTestCase {
    func progress(_ f: AchievementFacts, _ id: String) -> AchievementProgress {
        Achievements.compute(f).first { $0.id == id }!
    }

    func done(_ date: LocalDate, at time: String = "12:00", _ t: AchievementFacts.Task = .init()) -> AchievementFacts.Task {
        var t = t
        t.date = date
        t.doneOn = date
        t.doneAt = "\(date)T\(time)"
        return t
    }

    func testTierDatesAreWhenThresholdsWereReached() {
        var f = AchievementFacts(today: "2026-03-10")
        f.tasks = (1...12).map { done(Dates.addDays("2026-03-01", $0 / 2)) }
        let p = progress(f, "doer")
        XCTAssertEqual(p.value, 12)
        XCTAssertEqual(p.earned, ["2026-03-06"])  // the tenth task
        XCTAssertEqual(p.next, 50)
        XCTAssertEqual(p.points, 10)
    }

    func testStreakKeepsThroughSkippedDayAndBreaksOnEmpty() {
        var f = AchievementFacts(today: "2026-03-10")
        f.tasks = ["2026-03-01", "2026-03-02", "2026-03-04", "2026-03-06"].map { done($0) }
        // The 3rd is skipped on purpose: neutral. The 5th is empty: the run ends.
        f.checks = [.init(routineID: "r", date: "2026-03-03", status: .skipped)]
        XCTAssertEqual(progress(f, "fire").value, 3)
        XCTAssertEqual(progress(f, "fire").earned, ["2026-03-04"])
    }

    func testRecordBeatenAndPhoenix() {
        var f = AchievementFacts(today: "2026-03-20")
        f.tasks = [done("2026-03-01"), done("2026-03-02"), done("2026-03-02"), done("2026-03-10")]
        XCTAssertEqual(progress(f, "rival").value, 1)
        XCTAssertEqual(progress(f, "phoenix").value, 1)  // seven empty days before the 10th
        XCTAssertEqual(progress(f, "storm").value, 2)
    }

    func testAfterMidnightIsNightAndCountsForTheDayBefore() {
        var f = AchievementFacts(today: "2026-03-10")
        var late = done("2026-03-05")
        late.doneAt = "2026-03-06T01:30"  // day starts at 4: still the 5th
        var stale = done("2026-03-05")
        stale.doneAt = "2026-03-07T01:30"  // marked two days later: no time counts
        f.tasks = [late, stale]
        XCTAssertEqual(progress(f, "night").value, 1)
        XCTAssertEqual(progress(f, "lark").value, 0)
    }

    func testPunctualWithinFifteenMinutes() {
        var f = AchievementFacts(today: "2026-03-10")
        f.tasks = [done("2026-03-05", at: "09:14", .init(exactTime: "09:00")),
                   done("2026-03-05", at: "09:16", .init(exactTime: "09:00"))]
        XCTAssertEqual(progress(f, "punctual").value, 1)
    }

    func testPostponedAndDeadlines() {
        var f = AchievementFacts(today: "2026-03-10")
        f.tasks = [done("2026-03-05", .init(deadline: "2026-03-06", moves: 3)),
                   done("2026-03-05", .init(deadline: "2026-03-05", moves: 10))]
        XCTAssertEqual(progress(f, "necro").value, 2)
        XCTAssertEqual(progress(f, "tamer").value, 1)
        XCTAssertEqual(progress(f, "early").value, 1)
        XCTAssertEqual(progress(f, "adrenaline").value, 1)
    }

    func testCleanSlateNeedsNothingPostponed() {
        var f = AchievementFacts(today: "2026-03-10")
        f.tasks = [done("2026-03-05"), done("2026-03-06"), done("2026-03-10"), .init(date: "2026-03-10")]
        f.movedFrom = ["2026-03-06"]
        XCTAssertEqual(progress(f, "clean").value, 1)  // the 6th left one behind, today is still open
    }

    func testVideos() {
        var f = AchievementFacts(today: "2026-03-10")
        f.videoCatalog = 3
        f.videos = [
            VideoViewing(file: "goodmorning-001.mp4", at: "2026-03-08T08:00", morning: true, seconds: 9, toEnd: true),
            VideoViewing(file: "goodmorning-002.mp4", at: "2026-03-09T08:00", morning: true, seconds: 1, toEnd: false),
            VideoViewing(file: "goodmorning-001.mp4", at: "2026-03-10T02:00", morning: false, seconds: 9, toEnd: true),
        ]
        f.tasks = [done("2026-03-08", at: "08:10")]
        XCTAssertEqual(progress(f, "collector").value, 2)
        XCTAssertEqual(progress(f, "collector").achievement.thresholds.last, 46)  // past the 45 before it
        XCTAssertEqual(progress(f, "goodmorning").value, 2)
        XCTAssertEqual(progress(f, "moviegoer").value, 2)
        XCTAssertEqual(progress(f, "quickstart").value, 1)
        XCTAssertEqual(progress(f, "impatient").tier, 1)
        XCTAssertEqual(progress(f, "numberone").tier, 1)
        XCTAssertEqual(progress(f, "nightshow").tier, 1)
    }

    func testLoadsFactsFromStore() throws {
        let s = try Store.open(path: nil)
        let id = try s.createTask(TaskDraft(title: "a", date: today))
        try s.updateTask(id, ["done_on": .string(today)])
        let f = try s.loadAchievementFacts(today: today)
        XCTAssertEqual(f.tasks.count, 1)
        XCTAssertNotNil(f.tasks[0].doneAt)
        XCTAssertEqual(progress(f, "doer").value, 1)
    }
}
