import SwiftUI

/// Карточка привычки в основном списке с 7-дневной лентой отметок и быстрым счётчиком.
@MainActor
struct HabitCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let card: HabitCardPresentation
    let onSelectCard: () -> Void
    let onTapDay: (DayKey) -> Void
    let onAdjustTodayCounter: (Int) -> Void
    let onTapCounterValue: () -> Void

    init(
        card: HabitCardPresentation,
        onSelectCard: @escaping () -> Void,
        onTapDay: @escaping (DayKey) -> Void,
        onAdjustTodayCounter: @escaping (Int) -> Void,
        onTapCounterValue: @escaping () -> Void = {}
    ) {
        self.card = card
        self.onSelectCard = onSelectCard
        self.onTapDay = onTapDay
        self.onAdjustTodayCounter = onAdjustTodayCounter
        self.onTapCounterValue = onTapCounterValue
    }

    var body: some View {
        let palette = card.palette(for: colorScheme)
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let trimmedEmoji = card.habit.emoji.trimmingCharacters(in: .whitespacesAndNewlines)

        VStack(alignment: .leading, spacing: 14) {
            // Заголовок и правая пилюля (серия или кликабельный прогресс счётчика).
            HStack(alignment: .center, spacing: 8) {
                Button(action: onSelectCard) {
                    HStack(spacing: 8) {
                        if !trimmedEmoji.isEmpty {
                            Text(trimmedEmoji)
                                .font(.system(size: 20))
                        }

                        Text(card.habit.title)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(surface.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SubtleCardPressButtonStyle())
                .layoutPriority(1)

                if card.sharedMembersCount > 0 {
                    Button(action: onSelectCard) {
                        sharedMembersBadge(palette: palette)
                    }
                    .buttonStyle(SubtleCardPressButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                }

                if let counterText = card.counterProgressText {
                    Button(action: onTapCounterValue) {
                        HStack(spacing: 5) {
                            Text(counterText)
                                .font(.system(.caption, design: .rounded, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .conditionalNumericTransition(reduceMotion: reduceMotion)

                            Image(systemName: "pencil")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.accent.opacity(0.75))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.95 : 0.9))
                                .overlay(
                                    Capsule()
                                        .stroke(
                                            palette.accent.opacity(colorScheme == .dark ? 0.24 : 0.14),
                                            lineWidth: 1
                                        )
                                )
                        )
                    }
                    .buttonStyle(CompactControlPressButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Прогресс на сегодня: \(counterText)")
                    .accessibilityHint("Нажмите, чтобы ввести точное значение")
                } else {
                    Button(action: onSelectCard) {
                        Text(card.streakText)
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(
                                card.streakSummary.current > 0 ? palette.accent : surface.secondaryText
                            )
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .conditionalNumericTransition(reduceMotion: reduceMotion)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.92 : 0.85))
                            )
                    }
                    .buttonStyle(CompactControlPressButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                }
            }

            // 7-дневная лента с независимыми borderless-кнопками для каждого дня.
            HStack(spacing: 0) {
                ForEach(card.weekDays) { day in
                    Button {
                        onTapDay(day.dayKey)
                    } label: {
                        VStack(spacing: 6) {
                            Text(day.weekday.shortTitle)
                                .font(.system(.caption2, design: .rounded, weight: day.isToday ? .bold : .medium))
                                .foregroundStyle(
                                    day.isToday
                                        ? palette.accent
                                        : surface.secondaryText.opacity(day.isScheduled ? 0.95 : 0.50)
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            DayCircleView(
                                label: day.dayNumberText,
                                progress: day.progress,
                                isCompleted: day.isCompleted,
                                isToday: day.isToday,
                                isScheduled: day.isScheduled,
                                isFuture: false,
                                palette: palette,
                                diameter: 32
                            )
                            .equatable()
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(DayCirclePressButtonStyle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.weekday.shortTitle), \(day.dayNumberText)")
                    .accessibilityValue(dayAccessibilityValue(for: day))
                }
            }

            if card.habit.goalType.isCounter {
                HStack(alignment: .center, spacing: 10) {
                    Button(action: onSelectCard) {
                        Text("\(card.streakText) · \(card.monthSummary.completionPercent)%")
                            .font(.system(.caption, design: .rounded, weight: .medium))
                            .foregroundStyle(surface.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .conditionalNumericTransition(reduceMotion: reduceMotion)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SubtleCardPressButtonStyle())

                    counterStepperCapsule(palette: palette, surface: surface)
                }
            } else {
                Button(action: onSelectCard) {
                    Text(card.summaryText)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(surface.secondaryText)
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .conditionalNumericTransition(reduceMotion: reduceMotion)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SubtleCardPressButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .liquidGlassCard(
            cornerRadius: 26,
            tint: palette.cardBackground.opacity(colorScheme == .dark ? 0.78 : 0.82),
            colorScheme: colorScheme
        )
    }

    // MARK: - Subviews & Helpers

    private func sharedMembersBadge(palette: HabitPalette) -> some View {
        Text("👥 \(card.sharedMembersCount)")
            .font(.system(.caption2, design: .rounded, weight: .semibold))
            .foregroundStyle(palette.accent)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.92 : 0.88))
                    .overlay(
                        Capsule()
                            .stroke(
                                palette.accent.opacity(colorScheme == .dark ? 0.24 : 0.14),
                                lineWidth: 1
                            )
                    )
            )
            .accessibilityLabel("Участников в круге: \(card.sharedMembersCount)")
    }

    private func counterStepperCapsule(palette: HabitPalette, surface: AppSurfacePalette) -> some View {
        HStack(spacing: 0) {
            Button {
                onAdjustTodayCounter(-1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(
                        card.todayValue > 0
                            ? palette.accent
                            : surface.secondaryText.opacity(0.42)
                    )
                    .frame(width: 34, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CompactControlPressButtonStyle())
            .disabled(card.todayValue <= 0)
            .accessibilityLabel("Уменьшить значение на сегодня")

            Rectangle()
                .fill(surface.divider)
                .frame(width: 1, height: 16)

            Button {
                onAdjustTodayCounter(1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 34, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CompactControlPressButtonStyle())
            .accessibilityLabel("Увеличить значение на сегодня")
        }
        .background(
            Capsule()
                .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.95 : 0.92))
                .overlay(
                    Capsule()
                        .stroke(surface.divider, lineWidth: 1)
                )
        )
    }

    private func dayAccessibilityValue(for day: HabitWeekDayState) -> String {
        if card.habit.goalType.isCounter {
            return "\(day.value) из \(day.targetValue)"
        }
        return day.isCompleted ? "Выполнено" : "Не выполнено"
    }
}

/// Компактная строка привычки для плотного режима списка (`HabitListDensity.compact`).
@MainActor
struct CompactHabitRowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let card: HabitCardPresentation
    let onSelectCard: () -> Void
    let onTapToday: () -> Void
    let onAdjustTodayCounter: (Int) -> Void
    let onTapCounterValue: () -> Void

    init(
        card: HabitCardPresentation,
        onSelectCard: @escaping () -> Void,
        onTapToday: @escaping () -> Void,
        onAdjustTodayCounter: @escaping (Int) -> Void,
        onTapCounterValue: @escaping () -> Void = {}
    ) {
        self.card = card
        self.onSelectCard = onSelectCard
        self.onTapToday = onTapToday
        self.onAdjustTodayCounter = onAdjustTodayCounter
        self.onTapCounterValue = onTapCounterValue
    }

    var body: some View {
        let palette = card.palette(for: colorScheme)
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let trimmedEmoji = card.habit.emoji.trimmingCharacters(in: .whitespacesAndNewlines)

        HStack(spacing: 12) {
            Button(action: onSelectCard) {
                HStack(spacing: 10) {
                    if !trimmedEmoji.isEmpty {
                        Text(trimmedEmoji)
                            .font(.system(size: 19))
                            .frame(width: 34, height: 34)
                            .background(
                                Circle()
                                    .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.95 : 0.88))
                            )
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(card.habit.title)
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .foregroundStyle(surface.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)

                            if card.sharedMembersCount > 0 {
                                Text("👥 \(card.sharedMembersCount)")
                                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule()
                                            .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.92 : 0.88))
                                    )
                                    .accessibilityLabel("Участников в круге: \(card.sharedMembersCount)")
                            }
                        }

                        Text("\(card.streakText) · \(card.monthSummary.completionPercent)%")
                            .font(.system(.caption, design: .rounded, weight: .medium))
                            .foregroundStyle(surface.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(SubtleCardPressButtonStyle())

            if card.habit.goalType.isCounter {
                compactCounterControls(palette: palette, surface: surface)
            } else {
                compactBinaryButton(palette: palette)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassCard(
            cornerRadius: 20,
            tint: palette.cardBackground.opacity(colorScheme == .dark ? 0.78 : 0.82),
            colorScheme: colorScheme
        )
    }

    // MARK: - Compact Controls

    private func compactBinaryButton(palette: HabitPalette) -> some View {
        Button(action: onTapToday) {
            ZStack {
                Circle()
                    .fill(card.isCompletedToday ? palette.accent : palette.mutedCircle)
                    .frame(width: 34, height: 34)

                if card.isCompletedToday {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.accentContrastForeground)
                } else {
                    Circle()
                        .stroke(
                            palette.accent.opacity(colorScheme == .dark ? 0.45 : 0.35),
                            lineWidth: 1.5
                        )
                        .frame(width: 34, height: 34)
                }
            }
            .frame(width: 38, height: 38)
            .contentShape(Circle())
            .animation(AppMotion.fastFade(reduceMotion: reduceMotion), value: card.isCompletedToday)
        }
        .buttonStyle(DayCirclePressButtonStyle())
        .accessibilityLabel("\(card.habit.title), сегодня")
        .accessibilityValue(card.isCompletedToday ? "Выполнено" : "Не выполнено")
    }

    private func compactCounterControls(palette: HabitPalette, surface: AppSurfacePalette) -> some View {
        let compactProgress = "\(card.todayValue)/\(card.habit.goalType.targetValue)"

        return HStack(spacing: 6) {
            Button(action: onTapCounterValue) {
                Text(compactProgress)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .monospacedDigit()
                    .lineLimit(1)
                    .conditionalNumericTransition(reduceMotion: reduceMotion)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.95 : 0.92))
                            .overlay(
                                Capsule()
                                    .stroke(
                                        palette.accent.opacity(colorScheme == .dark ? 0.24 : 0.14),
                                        lineWidth: 1
                                    )
                            )
                    )
            }
            .buttonStyle(CompactControlPressButtonStyle())
            .accessibilityLabel("Прогресс на сегодня: \(card.counterProgressText ?? compactProgress)")
            .accessibilityHint("Нажмите, чтобы ввести точное значение")

            HStack(spacing: 0) {
                Button {
                    onAdjustTodayCounter(-1)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(
                            card.todayValue > 0
                                ? palette.accent
                                : surface.secondaryText.opacity(0.42)
                        )
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CompactControlPressButtonStyle())
                .disabled(card.todayValue <= 0)
                .accessibilityLabel("Уменьшить значение на сегодня")

                Rectangle()
                    .fill(surface.divider)
                    .frame(width: 1, height: 14)

                Button {
                    onAdjustTodayCounter(1)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CompactControlPressButtonStyle())
                .accessibilityLabel("Увеличить значение на сегодня")
            }
            .background(
                Capsule()
                    .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.95 : 0.92))
                    .overlay(
                        Capsule()
                            .stroke(surface.divider, lineWidth: 1)
                    )
            )
        }
    }
}

private struct HabitCardPreviewGallery: View {
    @Environment(\.colorScheme) private var colorScheme

    private var cards: [HabitCardPresentation] {
        let engine = CalendarEngine()
        let today = engine.dayKey(for: Date())
        let seed = StarterTemplates.starterSeed(referenceDay: today, calendarEngine: engine)
        let progress = ProgressCalculator(calendarEngine: engine)
        let streak = StreakCalculator(calendarEngine: engine)

        return seed.habits.map { habit in
            let entries = Dictionary(
                seed.entries.filter { $0.habitID == habit.id }.map { ($0.dayKey, $0.value) },
                uniquingKeysWith: { max($0, $1) }
            )
            let weekDays = progress.weekStrip(habit: habit, entriesByDay: entries, referenceDay: today)
            let streakSummary = streak.calculate(habit: habit, entriesByDay: entries, referenceDay: today)
            let monthSummary = progress.monthSummary(
                habit: habit,
                year: today.year,
                month: today.month,
                entriesByDay: entries,
                referenceDay: today
            )
            let todayValue = entries[today] ?? 0
            return HabitCardPresentation(
                habit: habit,
                weekDays: weekDays,
                streakSummary: streakSummary,
                monthSummary: monthSummary,
                todayValue: todayValue,
                isScheduledToday: habit.schedule.isScheduled(on: engine.weekday(for: today)),
                streakText: HabitFormatting.streakText(for: streakSummary),
                summaryText: HabitFormatting.monthSummarySentence(for: monthSummary),
                counterProgressText: HabitFormatting.counterProgressText(value: todayValue, goalType: habit.goalType),
                sharedMembersCount: habit.title.localizedCaseInsensitiveContains("Зарядка") ? 4 : 0
            )
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForEach(cards) { card in
                    HabitCardView(
                        card: card,
                        onSelectCard: {},
                        onTapDay: { _ in },
                        onAdjustTodayCounter: { _ in },
                        onTapCounterValue: {}
                    )
                }

                Divider()
                    .padding(.vertical, 6)

                ForEach(cards) { card in
                    CompactHabitRowView(
                        card: card,
                        onSelectCard: {},
                        onTapToday: {},
                        onAdjustTodayCounter: { _ in },
                        onTapCounterValue: {}
                    )
                }
            }
            .padding(16)
        }
        .background(WarmAmbientBackground(colorScheme: colorScheme))
    }
}

#Preview("Светлая тема") {
    HabitCardPreviewGallery()
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    HabitCardPreviewGallery()
        .preferredColorScheme(.dark)
}
