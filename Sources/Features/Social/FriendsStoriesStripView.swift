import SwiftUI

/// Горизонтальная лента статусов («сторис») друзей из общих кругов привычек.
@MainActor
struct FriendsStoriesStripView: View {
    let stories: [CircleFriendStory]
    let onTapStory: (CircleFriendStory) -> Void
    let onTapInvite: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(
        stories: [CircleFriendStory],
        onTapStory: @escaping (CircleFriendStory) -> Void,
        onTapInvite: @escaping () -> Void
    ) {
        self.stories = stories
        self.onTapStory = onTapStory
        self.onTapInvite = onTapInvite
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    private var completedCount: Int {
        stories.filter(\.completedToday).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Друзья сегодня")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(surface.primaryText)

                Spacer(minLength: 8)

                if !stories.isEmpty {
                    Text("\(completedCount) из \(stories.count) закрыли")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(surface.secondaryText)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(stories) { story in
                        storyAvatarButton(for: story)
                    }

                    inviteFriendOrbButton
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
        }
    }

    private func storyAvatarButton(for story: CircleFriendStory) -> some View {
        Button {
            onTapStory(story)
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    Text(story.avatarEmoji)
                        .font(.system(size: 24))
                        .frame(width: 52, height: 52)
                        .liquidGlassCircle(colorScheme: colorScheme, useMaterial: false)
                        .overlay(
                            Circle()
                                .stroke(
                                    story.completedToday ? surface.warmAccent : Color.clear,
                                    lineWidth: 2
                                )
                        )

                    if story.completedToday {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(
                                Circle()
                                    .fill(surface.warmAccent)
                            )
                            .overlay(
                                Circle()
                                    .stroke(surface.canvas, lineWidth: 1.5)
                            )
                            .offset(x: 2, y: 2)
                    }
                }

                Text(story.displayName)
                    .font(.system(.caption2, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.primaryText)
                    .lineLimit(1)
                    .frame(maxWidth: 58)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(story.displayName), \(story.habitTitle)")
    }

    private var inviteFriendOrbButton: some View {
        Button(action: onTapInvite) {
            VStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(surface.warmAccent)
                    .frame(width: 52, height: 52)
                    .liquidGlassCircle(colorScheme: colorScheme, useMaterial: true)

                Text("+ Друг")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.warmAccent)
                    .lineLimit(1)
                    .frame(maxWidth: 58)
            }
        }
        .buttonStyle(LiquidGlassPressButtonStyle())
        .accessibilityLabel("Пригласить друга")
    }
}

@MainActor
private func makeFriendsStoriesPreview() -> some View {
    let habitID = UUID()
    let stories: [CircleFriendStory] = [
        CircleFriendStory(
            memberID: UUID(),
            circleID: "circle-1",
            habitID: habitID,
            habitTitle: "Зарядка",
            habitEmoji: "💪",
            displayName: "Анна",
            avatarEmoji: "👩",
            streakDays: 12,
            completedToday: true,
            statusNote: "Сделала 20 минут растяжки утром ☀️",
            cheersCount: 2
        ),
        CircleFriendStory(
            memberID: UUID(),
            circleID: "circle-1",
            habitID: habitID,
            habitTitle: "Зарядка",
            habitEmoji: "💪",
            displayName: "Макс",
            avatarEmoji: "👨",
            streakDays: 9,
            completedToday: true,
            statusNote: "Закрыл зарядку до работы!",
            cheersCount: 1
        ),
        CircleFriendStory(
            memberID: UUID(),
            circleID: "circle-1",
            habitID: habitID,
            habitTitle: "Зарядка",
            habitEmoji: "💪",
            displayName: "Оля",
            avatarEmoji: "🧑",
            streakDays: 5,
            completedToday: false,
            statusNote: "Планирует тренировку вечером",
            cheersCount: 0
        )
    ]

    return FriendsStoriesStripView(
        stories: stories,
        onTapStory: { _ in },
        onTapInvite: {}
    )
    .padding(16)
    .background(WarmAmbientBackground(colorScheme: .light))
}

#Preview("Лента друзей") {
    makeFriendsStoriesPreview()
}
