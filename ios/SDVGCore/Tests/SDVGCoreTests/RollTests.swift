@testable import SDVGCore
import XCTest

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private func item(_ id: String, started: Bool = true, done: Bool = false, moves: Int = 0,
                  deadline: Rules.DeadlineStatus = .none) -> DayItem {
    DayItem(kind: .task, refID: id, title: id, emoji: nil, color: 0, timing: Timing(kind: .none), durationMin: nil,
            section: .anytime, done: done, skipped: false, moves: moves, attention: 0, deadline: deadline,
            deadlineDate: nil, deadlineTime: nil, score: 0, reasons: [], started: started, sortKey: id)
}

final class RollTests: XCTestCase {
    func testFullRoundBeforeRepeatsAndNeverTwiceInARow() {
        let day = DayView(date: "", items: [item("a", deadline: .today), item("b", moves: 6), item("c"), item("d"),
                                            item("later", started: false), item("closed", done: true)])
        var rng = SplitMix(state: 7)
        var seen = Set<String>(), current: String?
        var order: [String] = []
        for _ in 0..<40 {
            let r = pickRoll(day, seen: seen, current: current, using: &rng)!
            XCTAssertNotEqual(r.item.id, current)
            (seen, current) = (r.seen, r.item.id)
            order.append(r.item.refID)
        }
        XCTAssertFalse(order.contains("later"))
        XCTAssertFalse(order.contains("closed"))
        // Each round of four shows every item once.
        for k in 0..<10 { XCTAssertEqual(Set(order[k * 4..<k * 4 + 4]), ["a", "b", "c", "d"]) }
    }

    func testUrgentComesFirstMoreOftenButNotAlways() {
        let day = DayView(date: "", items: [item("urgent", moves: 6, deadline: .overdue), item("x"), item("y"), item("z")])
        var rng = SplitMix(state: 1)
        let firsts = (0..<1000).map { _ in pickRoll(day, seen: [], current: nil, using: &rng)!.item.refID }
        let urgent = firsts.filter { $0 == "urgent" }.count
        XCTAssert((450...700).contains(urgent), "\(urgent)")  // 4 / (4 + 3) ≈ 57 %
        XCTAssert(firsts.contains("x"))
    }

    func testFallsBackToAllOpenWhenNothingHasStarted() {
        let day = DayView(date: "", items: [item("evening", started: false)])
        var rng = SplitMix(state: 3)
        let r = pickRoll(day, seen: ["task:evening"], current: "task:evening", using: &rng)
        XCTAssertEqual(r?.item.refID, "evening")
    }
}
