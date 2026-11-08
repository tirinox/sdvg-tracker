import SDVGCore
import SwiftUI

/// Up next on the Now screen: one item, big. "Another" rolls the dice: the icon turns into a die, tumbles
/// and turns into the next item (pickRoll: nothing comes up twice until every item has come up once today).
/// "Done" holds the check for a few seconds with an undo before it is written.
struct RollCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var day: DayView

    @AppStorage("roll_day") private var rollDay = ""
    @AppStorage("roll_seen") private var seenRaw = ""
    @AppStorage("roll_current") private var current = ""

    /// 0 shows the item's icon, 1 the die.
    @State private var morph = 0.0
    @State private var spin = 0.0
    @State private var face = 5
    @State private var rolling = false
    @State private var landed = 0
    @State private var checkedAt: Date?
    @State private var doneFrame = CGRect.zero

    static let undoSeconds = 5.0

    private var item: DayItem? { day.items.first { $0.id == current && !$0.done && !$0.skipped } }

    var body: some View {
        let item = item
        let checking = item.map { model.pendingDone[AppModel.doneKey($0, model.today)] != nil } ?? false
        Card {
            VStack(spacing: 14) {
                ZStack {
                    EmojiCircle(emoji: item?.emoji, color: item?.color ?? 0, size: 96)
                        .scaleEffect(1 - 0.7 * morph)
                        .opacity(1 - morph)
                    Die(face: face)
                        .frame(width: 76, height: 76)
                        .rotation3DEffect(.degrees(spin), axis: (x: 1, y: 0.7, z: 0.3))
                        .scaleEffect(0.3 + 0.7 * morph)
                        .opacity(morph)
                }
                .frame(height: 100)
                .accessibilityHidden(true)
                .sensoryFeedback(.impact(weight: .medium), trigger: landed)

                if let item {
                    VStack(spacing: 8) {
                        Button { edit(item) } label: {
                            Text(item.title)
                                .font(.title2.bold())
                                .multilineTextAlignment(.center)
                                .strikethrough(checking)
                                .foregroundStyle(checking ? .secondary : .primary)
                        }
                        .buttonStyle(.plain)
                        tags(item)
                    }
                    .opacity(1 - morph)
                    .frame(maxWidth: .infinity)
                }

                if checking {
                    Button { if let item { model.cancelDone(AppModel.doneKey(item, model.today)) } } label: {
                        HStack(spacing: 10) {
                            UndoRing(start: checkedAt ?? .now, seconds: Self.undoSeconds)
                            Text(tr("Отменить", "Undo"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else {
                    HStack(spacing: 10) {
                        Button { Task { await roll(animated: true) } } label: {
                            Label(tr("Другая", "Another"), systemImage: "dice").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Button { if let item { markDone(item) } } label: {
                            Label(tr("Выполнено", "Done"), systemImage: "checkmark").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.ok)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { doneFrame = $0 }
                    }
                    .controlSize(.large)
                    .disabled(rolling || item == nil)
                }
            }
            .padding(.vertical, 6)
        }
        .animation(.snappy(duration: 0.25), value: checking)
        // A new day, or the item was done or went away: the dice pick again.
        .task(id: item == nil || rollDay != model.today ? "\(model.today)/\(day.items.count)/\(current)" : "") {
            guard !rolling, item == nil || rollDay != model.today else { return }
            await roll(animated: rollDay == model.today && !current.isEmpty)
        }
    }

    @ViewBuilder private func tags(_ item: DayItem) -> some View {
        let timing = Fmt.timing(item.timing, duration: item.durationMin)
        let deadline = Fmt.deadline(item, today: model.today)
        HStack(spacing: 6) {
            if item.kind == .routine { Image(systemName: "repeat").font(.caption2).foregroundStyle(.tertiary) }
            if !timing.isEmpty { Text(timing).font(.footnote).foregroundStyle(.secondary) }
            if !deadline.isEmpty {
                switch item.deadline {
                case .soon: Tag(text: deadline, fg: Palette.warn, bg: Palette.warn.opacity(0.14))
                case .today, .overdue: Tag(text: deadline, fg: Palette.danger, bg: Palette.danger.opacity(0.14))
                default: Tag(text: deadline, fg: .secondary, bg: Color(.tertiarySystemFill))
                }
            }
            if item.moves > 0 {
                switch item.attention {
                case 3, 4: Tag(text: "↻ \(item.moves)", fg: .white, bg: Palette.danger)
                case 2: Tag(text: "↻ \(item.moves)", fg: Palette.warn, bg: Palette.warn.opacity(0.14))
                default: Tag(text: "↻ \(item.moves)", fg: .secondary, bg: Color(.tertiarySystemFill))
                }
            }
        }
        if let hint = Fmt.nowHint(item, now: model.now, today: model.today) {
            Tag(text: hint, fg: .accentColor, bg: Color.accentColor.opacity(0.13))
        }
    }

    private func roll(animated: Bool) async {
        if rollDay != model.today {
            rollDay = model.today
            seenRaw = ""
            current = ""
        }
        var rng = SystemRandomNumberGenerator()
        let seen = Set(seenRaw.split(separator: "\n").map(String.init))
        guard let next = pickRoll(day, seen: seen, current: current.isEmpty ? nil : current, using: &rng) else {
            current = ""
            return
        }
        guard animated, !reduceMotion else { return apply(next) }
        rolling = true
        withAnimation(.easeIn(duration: 0.2)) { morph = 1 }
        withAnimation(.easeOut(duration: 0.9)) { spin += 720 }
        for _ in 0..<9 {
            try? await Task.sleep(for: .milliseconds(90))
            face = Int.random(in: 1...6)
        }
        apply(next)
        landed += 1
        withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { morph = 0 }
        rolling = false
    }

    private func apply(_ next: (item: DayItem, seen: Set<String>)) {
        current = next.item.id
        seenRaw = next.seen.joined(separator: "\n")
    }

    private func markDone(_ item: DayItem) {
        let level = item.kind == .task ? Rules.celebrationLevel(moves: item.moves) : 0
        if level > 0 {
            model.doneCelebration = DoneCelebration(
                level: level, moves: item.moves, origin: CGPoint(x: doneFrame.midX, y: doneFrame.midY))
        }
        checkedAt = .now
        model.markDone(item, on: model.today, wait: .seconds(Self.undoSeconds), undoBar: false)
    }

    private func edit(_ item: DayItem) {
        item.kind == .task ? model.openTask(item.refID) : model.openRoutine(item.refID)
    }
}

/// A die showing `face` pips.
private struct Die: View {
    var face: Int

    private static let pips: [[Int]] = [[4], [0, 8], [0, 4, 8], [0, 2, 6, 8], [0, 2, 4, 6, 8], [0, 2, 3, 5, 6, 8]]

    var body: some View {
        let on = Self.pips[face - 1]
        RoundedRectangle(cornerRadius: 16)
            .fill(Color(.systemBackground))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.3), lineWidth: 1.5))
            .overlay {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(0..<3, id: \.self) { r in
                        GridRow {
                            ForEach(0..<3, id: \.self) { c in
                                Circle().fill(Color.primary)
                                    .frame(width: 12, height: 12)
                                    .opacity(on.contains(r * 3 + c) ? 1 : 0)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                }
                .padding(10)
            }
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }
}

/// The undo's countdown: a ring running out and the seconds left.
private struct UndoRing: View {
    var start: Date
    var seconds: Double

    var body: some View {
        TimelineView(.animation) { ctx in
            let left = max(0, seconds - ctx.date.timeIntervalSince(start))
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 3)
                Circle().trim(from: 0, to: left / seconds)
                    .stroke(Palette.ok, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(verbatim: "\(Int(left.rounded(.up)))").font(.caption.bold()).monospacedDigit()
            }
            .frame(width: 26, height: 26)
        }
    }
}
