import AVFoundation
import SDVGCore
import SwiftUI

/// A tier just reached, waiting for or on the banner.
struct AchievementBanner: Identifiable, Equatable {
    let id = UUID()
    var progress: AchievementProgress
    var tier: Int

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

enum AchievementStyle {
    /// Frame color of a tier: none, bronze, silver, gold, platinum, diamond.
    static func color(_ tier: Int) -> Color {
        switch tier {
        case 1: Color(red: 0.80, green: 0.54, blue: 0.30)
        case 2: Color(red: 0.79, green: 0.82, blue: 0.85)
        case 3: Color(red: 0.95, green: 0.79, blue: 0.30)
        case 4: Color(red: 0.62, green: 0.90, blue: 0.88)
        case 5: Color(red: 0.56, green: 0.83, blue: 1.00)
        default: Color.gray.opacity(0.6)
        }
    }

    static let plate = Color(red: 0.12, green: 0.10, blue: 0.07)
}

/// The round medal: the achievement's symbol in a ring of its tier's color.
struct AchievementMedal: View {
    var icon: String
    var tier: Int
    var size: CGFloat = 44
    var locked = false

    var body: some View {
        ZStack {
            Circle().fill(AchievementStyle.plate)
            Circle().strokeBorder(AchievementStyle.color(tier), lineWidth: max(1.5, size * 0.06))
            Image(systemName: locked ? "lock.fill" : icon)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(tier > 0 ? AchievementStyle.color(tier) : .gray)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The points shield, rounded on top and pointed below.
struct PointsShield: View {
    var points: Int
    var color: Color
    var width: CGFloat = 38

    var body: some View {
        // No thousands separator, one line, shrunk to fit: 1010 stays inside the shield.
        Text(verbatim: "\(points)")
            .font(.system(size: width * 0.4, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(.horizontal, width * 0.1)
            .frame(width: width, height: width * 1.16)
            .background(UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: width / 2,
                                               bottomTrailingRadius: width / 2, topTrailingRadius: 6)
                .fill(Color(red: 0.23, green: 0.17, blue: 0.07)))
            .overlay(UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: width / 2,
                                            bottomTrailingRadius: width / 2, topTrailingRadius: 6)
                .strokeBorder(color, lineWidth: 1.5))
    }
}

/// The sound of a new achievement: quiet on the mute switch, over any music already playing.
@MainActor
enum AchievementSound {
    private static let player: AVAudioPlayer? = Bundle.main.url(forResource: "achievement", withExtension: "mp3")
        .flatMap { try? AVAudioPlayer(contentsOf: $0) }

    static func play() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        player?.currentTime = 0
        player?.play()
    }
}

/// The banner at the top: rides in with a spring, the medal flashes, the glow pulses twice, a gleam
/// runs along the frame (all the way round for diamond) and rays turn behind the medal; leaves by itself.
struct AchievementBannerView: View {
    var banner: AchievementBanner
    var onClose: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var closing = false
    @State private var medal: CGFloat = 0.6
    @State private var glow = false
    @State private var gleam: CGFloat = -0.6
    @State private var spin = 0.0

    static let shownFor: Duration = .seconds(4.5)

    private var a: Achievement { banner.progress.achievement }
    private var color: Color { AchievementStyle.color(banner.tier) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16) }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if !reduceMotion {
                    ForEach(0..<12, id: \.self) { i in
                        Capsule().fill(color.opacity(0.35)).frame(width: 2.5, height: 15)
                            .offset(y: -30).rotationEffect(.degrees(Double(i) * 30))
                    }
                    .rotationEffect(.degrees(spin))
                }
                AchievementMedal(icon: a.icon, tier: banner.tier, size: 46).scaleEffect(medal)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Достижение получено", "Achievement earned"))
                    .font(.caption.weight(.semibold)).foregroundStyle(color)
                Text("\(a.name(tier: banner.tier)) · \(Achievements.tierName(banner.tier))")
                    .font(.headline).foregroundStyle(.white).lineLimit(2)
                Text(a.condition(a.thresholds[banner.tier - 1]))
                    .font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
            }
            Spacer(minLength: 0)
            PointsShield(points: Achievement.points(tier: banner.tier), color: color)
        }
        .padding(12)
        .background(shape.fill(AchievementStyle.plate))
        .overlay(shape.strokeBorder(color, lineWidth: 1.5))
        .overlay {
            if !reduceMotion {
                if banner.tier >= 5 {
                    shape.strokeBorder(AngularGradient(colors: [.clear, .white, .clear, .clear], center: .center,
                                                       angle: .degrees(spin * 3)), lineWidth: 2.5)
                } else {
                    shape.strokeBorder(LinearGradient(colors: [.clear, .white.opacity(0.95), .clear],
                                                      startPoint: UnitPoint(x: gleam - 0.25, y: 0),
                                                      endPoint: UnitPoint(x: gleam + 0.25, y: 1)), lineWidth: 2.5)
                }
            }
        }
        .shadow(color: color.opacity(glow ? 0.95 : 0.35), radius: glow ? 20 : 6)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .offset(y: shown ? 0 : -180)
        .opacity(shown ? 1 : 0)
        .contentShape(shape)
        .onTapGesture {
            model.tab = .achievements
            close()
        }
        .gesture(DragGesture(minimumDistance: 10).onEnded { if $0.translation.height < -15 { close() } })
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .task {
            AchievementSound.play()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.3)) {
                    shown = true
                    medal = 1
                }
            } else {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) { shown = true }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.4).delay(0.15)) { medal = 1 }
                withAnimation(.easeInOut(duration: 0.55).repeatCount(4, autoreverses: true).delay(0.2)) { glow = true }
                withAnimation(.easeInOut(duration: 1.1).delay(0.5)) { gleam = 1.6 }
                withAnimation(.linear(duration: 10).repeatForever(autoreverses: false)) { spin = 360 }
            }
            try? await Task.sleep(for: Self.shownFor)
            close()
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        withAnimation(.easeIn(duration: 0.3)) { shown = false } completion: { onClose() }
    }
}
