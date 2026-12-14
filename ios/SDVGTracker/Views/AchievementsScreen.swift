import SDVGCore
import SwiftUI

struct AchievementsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let all = model.achievements
        let earned = all.filter { $0.tier > 0 }
        List {
            SwiftUI.Section {
                HStack(spacing: 14) {
                    PointsShield(points: all.reduce(0) { $0 + $1.points }, color: AchievementStyle.color(3), width: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trn(all.reduce(0) { $0 + $1.points }, ru: ("очко", "очка", "очков"), en: ("point", "points")))
                            .font(.title3.weight(.semibold))
                        Text(tr("Получено \(earned.count) из \(all.count)", "\(earned.count) of \(all.count) earned"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let n = model.achievementsWelcome {
                    Label(tr("За всё, что сделано раньше, у тебя уже ", "For everything done before, you already have ")
                          + trn(n, ru: ("достижение", "достижения", "достижений"), en: ("achievement", "achievements")),
                          systemImage: "gift")
                        .font(.subheadline)
                }
            }
            ForEach(Achievement.Category.allCases, id: \.self) { category in
                let items = all.filter { $0.achievement.category == category }
                if !items.isEmpty {
                    SwiftUI.Section(category.title) {
                        ForEach(items) { p in
                            NavigationLink { AchievementDetail(progress: p) } label: { AchievementRow(progress: p) }
                        }
                    }
                }
            }
        }
        .navigationTitle(tr("Достижения", "Achievements"))
        .overlay { if all.isEmpty { ProgressView() } }
        .onDisappear { model.achievementsWelcome = nil }
    }
}

private struct AchievementRow: View {
    let progress: AchievementProgress

    var body: some View {
        let a = progress.achievement
        let locked = a.secret && progress.tier == 0
        HStack(spacing: 12) {
            AchievementMedal(icon: a.icon, tier: progress.tier, size: 40, locked: locked)
            VStack(alignment: .leading, spacing: 4) {
                Text(locked ? "???" : a.name).font(.body.weight(.medium))
                if locked {
                    Text(tr("Секретное достижение", "Secret achievement")).font(.footnote).foregroundStyle(.secondary)
                } else if a.secret {
                    Text(a.condition(1)).font(.footnote).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 6) {
                        TierDots(tier: progress.tier, max: progress.maxTier)
                        if progress.tier > 0 {
                            Text(a.name(tier: progress.tier) == a.name ? Achievements.tierName(progress.tier)
                                 : "\(Achievements.tierName(progress.tier)) · \(a.name(tier: progress.tier))")
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    if let next = progress.next {
                        HStack(spacing: 8) {
                            ProgressView(value: min(1, Double(progress.value) / Double(next)))
                                .tint(AchievementStyle.color(progress.tier + 1))
                            Text("\(progress.value) / \(next)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct TierDots: View {
    var tier: Int
    var max: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...max, id: \.self) { i in
                Circle()
                    .fill(i <= tier ? AchievementStyle.color(i) : .clear)
                    .overlay(Circle().strokeBorder(AchievementStyle.color(i).opacity(i <= tier ? 0 : 0.6), lineWidth: 1))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityLabel(tr("Ступень \(tier) из \(max)", "Tier \(tier) of \(max)"))
    }
}

/// Every tier of one achievement: what it takes and the day it was reached.
private struct AchievementDetail: View {
    let progress: AchievementProgress

    var body: some View {
        let a = progress.achievement
        let locked = a.secret && progress.tier == 0
        List {
            SwiftUI.Section {
                VStack(spacing: 8) {
                    AchievementMedal(icon: a.icon, tier: progress.tier, size: 84, locked: locked)
                    Text(locked ? "???" : a.name).font(.title2.weight(.semibold))
                    if !a.secret { Text(tr("Сейчас: \(progress.value)", "Now: \(progress.value)")).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            SwiftUI.Section {
                ForEach(1...progress.maxTier, id: \.self) { tier in
                    let reached = tier <= progress.tier
                    HStack(spacing: 12) {
                        AchievementMedal(icon: a.icon, tier: reached ? tier : 0, size: 34, locked: locked)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.secret ? (locked ? tr("Секретное достижение", "Secret achievement") : a.name)
                                 : "\(Achievements.tierName(tier)) · \(a.name(tier: tier))")
                                .font(.body.weight(.medium))
                            if !locked { Text(a.condition(a.thresholds[tier - 1])).font(.footnote).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 0)
                        if reached {
                            Text(Fmt.shortDate(progress.earned[tier - 1])).font(.footnote).foregroundStyle(.secondary)
                        } else if !a.secret {
                            Text("\(min(progress.value, a.thresholds[tier - 1])) / \(a.thresholds[tier - 1])")
                                .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        }
                        if !a.secret || reached {
                            PointsShield(points: Achievement.points(tier: tier), color: AchievementStyle.color(reached ? tier : 0), width: 26)
                        }
                    }
                }
            }
        }
        .navigationTitle(locked ? "???" : a.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
