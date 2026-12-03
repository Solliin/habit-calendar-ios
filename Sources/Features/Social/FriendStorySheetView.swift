import SwiftUI

/// Компактная шторка детального статуса друга из общего круга с кнопкой поддержки.
@MainActor
struct FriendStorySheetView: View {
    let story: CircleFriendStory
    let currentCheersCount: Int?
    let onCheer: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    @State private var localCheerBonus = 0
    @State private var isPulsing = false

    init(
        story: CircleFriendStory,
        currentCheersCount: Int? = nil,
        onCheer: @escaping () -> Void
    ) {
        self.story = story
        self.currentCheersCount = currentCheersCount
        self.onCheer = onCheer
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    private var displayCheers: Int {
        if let currentCheersCount {
            return currentCheersCount
        }
        return story.cheersCount + localCheerBonus
    }

    var body: some View {
        ZStack {
            WarmAmbientBackground(colorScheme: colorScheme)

            VStack(spacing: 16) {
                headerSection
                statusNoteCard
                cheerButton
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 18)
        }
        .presentationDetents([.height(310)])
        .presentationDragIndicator(.visible)
    }

    private var headerSection: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                Text(story.avatarEmoji)
                    .font(.system(size: 30))
                    .frame(width: 60, height: 60)
                    .liquidGlassCircle(colorScheme: colorScheme)
                    .overlay(
                        Circle()
                            .stroke(
                                story.completedToday ? surface.warmAccent : Color.clear,
                                lineWidth: 2
                            )
                    )

                if story.completedToday {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(surface.warmAccent))
                        .overlay(Circle().stroke(surface.canvas, lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(story.displayName)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(surface.primaryText)

                Text("\(story.habitEmoji) \(story.habitTitle) · серия \(story.streakDays) \(HabitFormatting.pluralDays(story.streakDays))")
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
    }

    private var statusNoteCard: some View {
        let trimmedNote = story.statusNote.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 6) {
            Text(story.completedToday ? "✓ Выполнено сегодня" : "⏳ Ещё в процессе")
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .foregroundStyle(story.completedToday ? surface.warmAccent : surface.secondaryText)

            if !trimmedNote.isEmpty {
                Text(trimmedNote)
                    .font(.system(.body, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .liquidGlassCard(cornerRadius: 20, colorScheme: colorScheme)
    }

    private var cheerButton: some View {
        Button {
            if currentCheersCount == nil {
                localCheerBonus += 1
            }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) {
                isPulsing = true
            }
            onCheer()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.easeOut(duration: 0.18)) {
                    isPulsing = false
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text("👏 Поддержать")
                    .font(.system(.headline, design: .rounded, weight: .bold))

                if displayCheers > 0 {
                    Text("\(displayCheers)")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.22))
                        )
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                Capsule()
                    .fill(surface.warmAccent)
                    .shadow(
                        color: surface.warmAccent.opacity(colorScheme == .dark ? 0.34 : 0.30),
                        radius: 12,
                        x: 0,
                        y: 6
                    )
            )
            .scaleEffect(isPulsing ? 1.04 : 1.0)
        }
        .buttonStyle(.plain)
    }
}

@MainActor
private func makeFriendStorySheetPreview() -> some View {
    let story = CircleFriendStory(
        memberID: UUID(),
        circleID: "circle-hc-7k4m-demo",
        habitID: UUID(),
        habitTitle: "Зарядка",
        habitEmoji: "💪",
        displayName: "Анна",
        avatarEmoji: "👩",
        streakDays: 12,
        completedToday: true,
        statusNote: "Сделала 20 минут растяжки утром ☀️",
        cheersCount: 2
    )

    return FriendStorySheetView(
        story: story,
        currentCheersCount: nil,
        onCheer: {}
    )
}

#Preview("Сторис друга") {
    makeFriendStorySheetPreview()
}
