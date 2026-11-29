import SceneKit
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
    /// Bumped once per roll: the die tumbles.
    @State private var tosses = 0
    @State private var rolling = false
    @State private var landed = 0
    @State private var checkedAt: Date?
    @State private var doneFrame = CGRect.zero
    /// The last item shown: it keeps the card's size while the dice pick the next one.
    @State private var lastShown: DayItem?

    static let undoSeconds = 5.0

    private var item: DayItem? { day.items.first { $0.id == current && !$0.closed } }

    var body: some View {
        let live = item
        let checking = live.map { model.pendingDone[AppModel.doneKey($0, model.today)] != nil } ?? false
        let item = live ?? lastShown
        Card {
            VStack(spacing: 14) {
                ZStack {
                    EmojiCircle(emoji: item?.emoji, color: item?.color ?? 0, size: 96)
                        .scaleEffect(1 - 0.7 * morph)
                        .opacity(1 - morph)
                    Die3D(tosses: tosses)
                        .frame(width: 100, height: 100)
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
                    Button { if let live { model.cancelDone(AppModel.doneKey(live, model.today)) } } label: {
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
                        Button { if let live { markDone(live) } } label: {
                            Label(tr("Выполнено", "Done"), systemImage: "checkmark").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.ok)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { doneFrame = $0 }
                    }
                    .controlSize(.large)
                    .disabled(rolling || live == nil)
                }
            }
            .padding(.vertical, 6)
        }
        .animation(.snappy(duration: 0.25), value: checking)
        .onChange(of: item, initial: true) { _, new in if let new { lastShown = new } }
        // A new day, or the item was done or went away: the dice pick again.
        // `live`, not the shown `item`: that one falls back to lastShown and is never nil.
        .task(id: live == nil || rollDay != model.today ? "\(model.today)/\(day.items.count)/\(current)" : "") {
            guard !rolling, live == nil || rollDay != model.today else { return }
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
        tosses += 1
        withAnimation(.easeIn(duration: 0.2)) { morph = 1 }
        try? await Task.sleep(for: .seconds(Die3D.tumble))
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

/// A real die (SceneKit): a rounded cube, lit, resting tilted so three faces show. Every new `tosses`
/// tumbles it twice around a random axis and lands it on a random face.
private struct Die3D: UIViewRepresentable {
    var tosses: Int

    static let tumble = 0.9
    private static let pips: [[Int]] = [[4], [0, 8], [0, 4, 8], [0, 2, 6, 8], [0, 2, 4, 6, 8], [0, 2, 3, 5, 6, 8]]

    final class Coordinator {
        var tosses = 0
        let die = SCNNode()
        let spinner = SCNNode()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let c = context.coordinator
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = true
        view.isUserInteractionEnabled = false
        let box = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0.17)
        // SCNBox faces: front, right, back, left, top, bottom; opposite faces add up to 7.
        box.materials = [1, 2, 6, 5, 3, 4].map { n in
            let m = SCNMaterial()
            m.diffuse.contents = Self.face(n)
            m.specular.contents = UIColor(white: 0.35, alpha: 1)
            return m
        }
        c.die.geometry = box
        c.die.simdOrientation = Self.rest(0)
        c.spinner.addChildNode(c.die)
        let scene = SCNScene()
        scene.rootNode.addChildNode(c.spinner)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.position = SCNVector3(0, 0, 2.9)
        scene.rootNode.addChildNode(camera)
        view.scene = scene
        view.pointOfView = camera
        c.tosses = tosses
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let c = context.coordinator
        guard tosses != c.tosses else { return }
        c.tosses = tosses
        c.die.simdOrientation = Self.rest(Int.random(in: 0..<6))
        let axis = simd_normalize(SIMD3<Float>(.random(in: -1...1), .random(in: -1...1), .random(in: -0.5...0.5)) + [0, 0.01, 0])
        let spin = SCNAction.rotate(by: .pi * 4, around: SCNVector3(axis.x, axis.y, axis.z), duration: Self.tumble)
        spin.timingMode = .easeOut
        c.spinner.removeAllActions()
        c.spinner.simdOrientation = simd_quatf(angle: 0, axis: [0, 1, 0])
        c.spinner.runAction(spin)
    }

    /// Face `i` (SCNBox order) towards the camera, tilted so its two neighbours show too.
    private static func rest(_ i: Int) -> simd_quatf {
        let toCamera: [simd_quatf] = [
            simd_quatf(angle: 0, axis: [0, 1, 0]), simd_quatf(angle: -.pi / 2, axis: [0, 1, 0]),
            simd_quatf(angle: .pi, axis: [0, 1, 0]), simd_quatf(angle: .pi / 2, axis: [0, 1, 0]),
            simd_quatf(angle: .pi / 2, axis: [1, 0, 0]), simd_quatf(angle: -.pi / 2, axis: [1, 0, 0]),
        ]
        let tilt = simd_quatf(angle: 0.5, axis: [1, 0, 0]) * simd_quatf(angle: -0.6, axis: [0, 1, 0])
        return tilt * toCamera[i]
    }

    private static func face(_ n: Int) -> UIImage {
        let size = 256.0
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            UIColor(white: 0.12, alpha: 1).setFill()
            for p in pips[n - 1] {
                let x = size * (0.25 + 0.25 * Double(p % 3)), y = size * (0.25 + 0.25 * Double(p / 3))
                ctx.cgContext.fillEllipse(in: CGRect(x: x - 23, y: y - 23, width: 46, height: 46))
            }
        }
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
