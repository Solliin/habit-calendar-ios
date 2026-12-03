import SwiftUI
import UIKit

/// Детальный экран привычки с месячным календарём, прогрессом, серией и редактированием отметок.
@MainActor
struct HabitDetailView: View {
    private enum DetailSheet: Identifiable {
        case edit(Habit)
        case counterInput
        case paywall

        var id: String {
            switch self {
            case .edit(let habit):
                return "edit-\(habit.id.uuidString)"
            case .counterInput:
                return "counter-input"
            case .paywall:
                return "paywall"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: HabitDetailViewModel
    @State private var activeSheet: DetailSheet?
    @State private var didCopyInviteCode = false
    @State private var shouldDismissAfterEdit = false

    private let container: AppContainer

    init(habitID: UUID, container: AppContainer) {
        self.container = container
        _viewModel = State(
            initialValue: HabitDetailViewModel(habitID: habitID, container: container)
        )
    }

    var body: some View {
        let palette = viewModel.palette(for: colorScheme)
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let isCounter = viewModel.habit?.goalType.isCounter == true

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 18) {
                topBar(surface: surface)

                if viewModel.hasLoaded && viewModel.habit == nil {
                    EmptyStateView(
                        title: "Привычка не найдена",
                        subtitle: "Возможно, она была удалена или перенесена.",
                        systemImage: "calendar.badge.exclamationmark"
                    )
                    .padding(.top, 24)
                } else {
                    habitHeader(surface: surface)

                    if let summary = viewModel.monthSummary {
                        MonthCalendarGridView(
                            summary: summary,
                            palette: palette,
                            selectedDay: isCounter ? viewModel.activeSelectedDay : nil,
                            monthTitle: viewModel.monthTitle,
                            canGoNextMonth: viewModel.canGoNextMonth,
                            navigationDirection: viewModel.lastMonthDirection,
                            onPreviousMonth: {
                                viewModel.previousMonth()
                            },
                            onNextMonth: {
                                viewModel.nextMonth()
                            },
                            onSwipeMonth: { translationWidth in
                                _ = viewModel.handleMonthSwipe(translationWidth: translationWidth)
                            },
                            onBoundaryHit: {
                                container.haptics.notifyBoundary()
                            },
                            onTapDay: { dayKey in
                                viewModel.handleDayTap(dayKey)
                            }
                        )
                    }

                    statsRow(palette: palette, surface: surface)

                    if isCounter {
                        counterEditorSection(palette: palette, surface: surface)
                    } else {
                        bottomControlPill(palette: palette, surface: surface)
                            .padding(.top, 2)
                    }

                    friendsCircleSection(palette: palette, surface: surface)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background {
            WarmAmbientBackground(colorScheme: colorScheme, tint: palette.detailBackground)
        }
        .onAppear {
            viewModel.syncIfNeeded()
        }
        .onChange(of: container.dataRevision) { _, _ in
            viewModel.syncIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                viewModel.syncIfNeeded()
            }
        }
        .sheet(item: $activeSheet, onDismiss: {
            if shouldDismissAfterEdit {
                shouldDismissAfterEdit = false
                dismiss()
            }
        }) { sheet in
            switch sheet {
            case .edit(let habit):
                HabitEditorView(
                    mode: .edit(habit),
                    container: container,
                    onDismissParentAfterDeleteOrArchive: {
                        shouldDismissAfterEdit = true
                    }
                )

            case .counterInput:
                if let habit = viewModel.habit, case .counter(let target, let unit) = habit.goalType {
                    CounterValueInputSheet(
                        title: habit.displayTitle,
                        subtitle: viewModel.selectedDayHeaderText,
                        currentValue: viewModel.selectedDayValue,
                        targetValue: target,
                        unit: unit,
                        accentColor: palette.accent,
                        onCommit: { newValue in
                            viewModel.setSelectedDayValue(newValue)
                        }
                    )
                }

            case .paywall:
                PaywallView(trigger: .sharedCircles, container: container) {
                    _ = viewModel.createSharingCircle()
                }
            }
        }
        .alert("Ошибка", isPresented: isErrorPresented) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - Subviews

    private func topBar(surface: AppSurfacePalette) -> some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
                    .frame(width: 42, height: 42)
                    .liquidGlassCircle(colorScheme: colorScheme)
                    .contentShape(Circle())
            }
            .buttonStyle(LiquidGlassPressButtonStyle())
            .accessibilityLabel("Закрыть")

            Spacer()

            Button {
                if let habit = viewModel.habit {
                    activeSheet = .edit(habit)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
                    .frame(width: 42, height: 42)
                    .liquidGlassCircle(colorScheme: colorScheme)
                    .contentShape(Circle())
            }
            .buttonStyle(LiquidGlassPressButtonStyle())
            .disabled(viewModel.habit == nil)
            .opacity(viewModel.habit == nil ? 0.4 : 1)
            .accessibilityLabel("Изменить привычку")
        }
        .padding(.top, 4)
    }

    private func habitHeader(surface: AppSurfacePalette) -> some View {
        let trimmedEmoji = viewModel.habit?.emoji.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = viewModel.habit?.title ?? ""

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if !trimmedEmoji.isEmpty {
                    Text(trimmedEmoji)
                        .font(.system(size: 30))
                }

                Text(title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(surface.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }

            if let habit = viewModel.habit {
                Text(headerSubtitle(for: habit))
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func headerSubtitle(for habit: Habit) -> String {
        switch habit.goalType {
        case .binary:
            return habit.schedule.summaryTitle
        case .counter(let target, let unit):
            let trimmedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
            let goalPart = trimmedUnit.isEmpty ? "Цель: \(target)" : "Цель: \(target) \(trimmedUnit)"
            return "\(habit.schedule.summaryTitle) · \(goalPart)"
        }
    }

    private func statsRow(palette: HabitPalette, surface: AppSurfacePalette) -> some View {
        let percent = viewModel.monthSummary?.completionPercent ?? 0
        let fractionText = viewModel.monthSummary.map(HabitFormatting.monthFractionText(for:)) ?? "0 из 0 за месяц"
        let currentStreak = viewModel.streakSummary?.current ?? 0
        let streakUnit = viewModel.streakSummary?.unit ?? .days
        let streakCaption: String = {
            switch streakUnit {
            case .days:
                return "\(HabitFormatting.pluralDays(currentStreak)) подряд"
            case .weeks:
                return "\(HabitFormatting.pluralWeeks(currentStreak)) подряд"
            }
        }()

        return HStack(spacing: 12) {
            // Левая карточка: текущая серия и рекорд
            VStack(alignment: .leading, spacing: 6) {
                Text("\(currentStreak)")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(surface.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .conditionalNumericTransition(reduceMotion: reduceMotion)

                Text(streakCaption)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 8)

                if let bestStreakText = viewModel.bestStreakText {
                    Text(bestStreakText)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(surface.secondaryText)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 148, maxHeight: .infinity, alignment: .topLeading)
            .liquidGlassCard(
                cornerRadius: 24,
                tint: palette.subCardBackground.opacity(colorScheme == .dark ? 0.78 : 0.80),
                colorScheme: colorScheme
            )

            // Правая карточка: тонкое кольцо прогресса за месяц
            VStack(spacing: 8) {
                ZStack {
                    ProgressRingView(
                        progress: Double(percent) / 100.0,
                        lineWidth: 6.5,
                        accentColor: palette.accent,
                        size: 92
                    )
                    .equatable()

                    Text("\(percent)%")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(surface.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .conditionalNumericTransition(reduceMotion: reduceMotion)
                }

                Text("за месяц")
                    .font(.system(.footnote, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 148, maxHeight: .infinity, alignment: .center)
            .liquidGlassCard(
                cornerRadius: 24,
                tint: palette.subCardBackground.opacity(colorScheme == .dark ? 0.78 : 0.80),
                colorScheme: colorScheme
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Прогресс за месяц")
            .accessibilityValue("\(percent)%, \(fractionText)")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func counterEditorSection(palette: HabitPalette, surface: AppSurfacePalette) -> some View {
        let canDecrement = viewModel.selectedDayValue > 0
        let canIncrement = viewModel.selectedDayValue < 9999
        let neutralButtonFill = surface.secondarySurface
        let accentPillFill = palette.accent.opacity(colorScheme == .dark ? 0.22 : 0.14)

        return VStack(spacing: 10) {
            VStack(spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(viewModel.selectedDayHeaderText)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(surface.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        if let counterText = viewModel.selectedDayCounterText {
                            Button {
                                activeSheet = .counterInput
                            } label: {
                                HStack(spacing: 6) {
                                    Text(counterText)
                                        .font(.system(.headline, design: .rounded, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(
                                            viewModel.selectedDayValue > 0 ? palette.accent : surface.primaryText
                                        )
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                        .conditionalNumericTransition(reduceMotion: reduceMotion)

                                    Image(systemName: "pencil")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.accent.opacity(0.85))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(accentPillFill)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Изменить точное значение: \(counterText)")
                            .accessibilityHint("Нажмите, чтобы ввести число вручную")
                        }
                    }

                    Spacer(minLength: 8)

                    if !viewModel.isSelectedDayToday {
                        Button {
                            viewModel.selectToday()
                        } label: {
                            Text("К сегодня")
                                .font(.system(.caption, design: .rounded, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(accentPillFill)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Вернуться к сегодняшнему дню")
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        viewModel.adjustSelectedDay(delta: -1)
                    } label: {
                        Text("−1")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(surface.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(
                                Capsule()
                                    .fill(neutralButtonFill)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canDecrement)
                    .opacity(canDecrement ? 1 : 0.35)
                    .accessibilityLabel("Уменьшить на 1")

                    ForEach(viewModel.quickCounterIncrements, id: \.self) { step in
                        Button {
                            viewModel.adjustSelectedDay(delta: step)
                        } label: {
                            Text("+\(step)")
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(palette.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(
                                    Capsule()
                                        .fill(accentPillFill)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canIncrement)
                        .opacity(canIncrement ? 1 : 0.35)
                        .accessibilityLabel("Увеличить на \(step)")
                    }
                }

                if !viewModel.isSelectedDayCompleted || viewModel.selectedDayValue > 0 {
                    HStack(spacing: 10) {
                        if !viewModel.isSelectedDayCompleted {
                            Button {
                                viewModel.completeSelectedDay()
                            } label: {
                                Label("Выполнить", systemImage: "checkmark.circle.fill")
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .foregroundStyle(palette.accentContrastForeground)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .padding(.horizontal, 10)
                                    .background(
                                        Capsule()
                                            .fill(palette.accent)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Отметить день выполненным")
                        }

                        if viewModel.selectedDayValue > 0 {
                            Button {
                                viewModel.resetSelectedDay()
                            } label: {
                                Label("Сбросить", systemImage: "arrow.counterclockwise")
                                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                                    .foregroundStyle(surface.secondaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .padding(.horizontal, 10)
                                    .background(
                                        Capsule()
                                            .fill(neutralButtonFill)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Сбросить значение за выбранный день")
                        }
                    }
                }
            }
            .padding(16)
            .liquidGlassCard(
                cornerRadius: 24,
                tint: surface.surface.opacity(colorScheme == .dark ? 0.76 : 0.82),
                colorScheme: colorScheme
            )

            Text("Нажмите на день в календаре или на значение, чтобы изменить число")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(surface.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
        }
    }

    private func bottomControlPill(palette: HabitPalette, surface: AppSurfacePalette) -> some View {
        let canDecrement = viewModel.habit != nil && viewModel.todayValue > 0
        let canIncrement: Bool = {
            guard let habit = viewModel.habit else { return false }
            if case .binary = habit.goalType {
                return viewModel.todayValue == 0
            }
            return true
        }()

        return HStack(spacing: 16) {
            Button {
                viewModel.adjustToday(delta: -1)
            } label: {
                Image(systemName: "minus")
                    .frame(width: 32, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canDecrement)
            .opacity(canDecrement ? 0.88 : 0.28)
            .accessibilityLabel("Уменьшить значение за сегодня")

            Divider()
                .frame(height: 18)

            Text(viewModel.todayValue > 0 ? "Сегодня выполнено" : "Сегодня")
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(viewModel.todayValue > 0 ? palette.accent : surface.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .conditionalNumericTransition(reduceMotion: reduceMotion)

            Divider()
                .frame(height: 18)

            Button {
                viewModel.adjustToday(delta: 1)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 32, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canIncrement)
            .opacity(canIncrement ? 0.88 : 0.28)
            .accessibilityLabel("Увеличить значение за сегодня")
        }
        .font(.system(.callout, weight: .medium))
        .foregroundStyle(surface.primaryText)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .liquidGlassCapsule(colorScheme: colorScheme)
    }

    @ViewBuilder
    private func friendsCircleSection(palette: HabitPalette, surface: AppSurfacePalette) -> some View {
        if let circle = viewModel.circle {
            let inviteURL = HabitCircleInviteParser.makeInviteURL(code: circle.inviteCode)
            let sharePayload = "Присоединяйся к привычке «\(circle.habitTitle)» в HabitCalendar! Код: \(circle.inviteCode) — \(inviteURL)"
            let accentPillFill = palette.accent.opacity(colorScheme == .dark ? 0.22 : 0.14)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Круг друзей · \(circle.members.count)")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(surface.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 8)

                    Text(circle.inviteCode)
                        .font(.system(.caption, design: .monospaced, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(accentPillFill)
                        )
                        .fixedSize(horizontal: true, vertical: false)
                }

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = circle.inviteCode
                        container.haptics.selectionChanged()
                        withAnimation(.snappy(duration: 0.2)) {
                            didCopyInviteCode = true
                        }
                    } label: {
                        Label(
                            didCopyInviteCode ? "Скопировано" : "Копировать код",
                            systemImage: didCopyInviteCode ? "checkmark" : "doc.on.doc"
                        )
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(surface.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .padding(.horizontal, 10)
                        .background(
                            Capsule()
                                .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.92 : 0.88))
                        )
                    }
                    .buttonStyle(.plain)
                    .task(id: didCopyInviteCode) {
                        guard didCopyInviteCode else { return }
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        guard !Task.isCancelled else { return }
                        withAnimation(.snappy(duration: 0.2)) {
                            didCopyInviteCode = false
                        }
                    }

                    ShareLink(item: sharePayload) {
                        Label("Пригласить", systemImage: "square.and.arrow.up")
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .padding(.horizontal, 10)
                            .background(
                                Capsule()
                                    .fill(accentPillFill)
                            )
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 10) {
                    ForEach(circle.members) { member in
                        circleMemberRow(
                            member: member,
                            palette: palette,
                            surface: surface
                        )
                    }
                }
            }
            .padding(16)
            .liquidGlassCard(
                cornerRadius: 24,
                tint: surface.surface.opacity(colorScheme == .dark ? 0.76 : 0.82),
                colorScheme: colorScheme
            )
        } else if viewModel.habit != nil {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .frame(width: 38, height: 38)
                        .background(
                            Circle()
                                .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.92 : 0.88))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Совместная привычка")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(surface.primaryText)

                        Text("Пригласите друзей и поддерживайте ритм вместе")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(surface.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button {
                    if container.subscriptionManager.isPro {
                        _ = viewModel.createSharingCircle()
                    } else {
                        activeSheet = .paywall
                    }
                } label: {
                    Label("Пригласить друзей", systemImage: "person.badge.plus")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(palette.accentContrastForeground)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(
                            Capsule()
                                .fill(palette.accent)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .liquidGlassCard(
                cornerRadius: 24,
                tint: surface.surface.opacity(colorScheme == .dark ? 0.76 : 0.82),
                colorScheme: colorScheme
            )
        }
    }

    private func circleMemberRow(
        member: CircleMember,
        palette: HabitPalette,
        surface: AppSurfacePalette
    ) -> some View {
        HStack(spacing: 10) {
            Text(member.avatarEmoji)
                .font(.system(size: 18))
                .frame(width: 34, height: 34)
                .background(
                    Circle()
                        .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.92 : 0.88))
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(member.displayName)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(surface.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    if member.isCurrentUser && member.displayName != "Вы" {
                        Text("(Вы)")
                            .font(.system(.caption2, design: .rounded, weight: .medium))
                            .foregroundStyle(surface.secondaryText)
                    }
                }

                Text("\(member.streakDays) дн.")
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .monospacedDigit()
            }

            Spacer(minLength: 6)

            Text(member.completedToday ? "сегодня ✓" : "ждём")
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(member.completedToday ? palette.accent : surface.secondaryText)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(
                            member.completedToday
                                ? palette.accent.opacity(colorScheme == .dark ? 0.22 : 0.14)
                                : surface.secondarySurface
                        )
                )

            if !member.isCurrentUser {
                Button {
                    viewModel.cheerMember(member.id)
                } label: {
                    Text(member.cheersCount > 0 ? "👏 \(member.cheersCount)" : "👏")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .monospacedDigit()
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(palette.subCardBackground.opacity(colorScheme == .dark ? 0.92 : 0.88))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Поддержать \(member.displayName)")
            } else if member.cheersCount > 0 {
                Text("👏 \(member.cheersCount)")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.secondaryText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(surface.secondarySurface)
                    )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(surface.secondarySurface.opacity(colorScheme == .dark ? 0.55 : 0.65))
        )
    }

    private var isErrorPresented: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.errorMessage = nil
                }
            }
        )
    }
}

@MainActor
private func makeHabitDetailPreview() -> some View {
    let container = AppContainer.makePreview()
    let habitID = (try? container.repository.fetchHabits(includeArchived: false).first?.id) ?? UUID()
    return HabitDetailView(habitID: habitID, container: container)
}

#Preview("Светлая тема") {
    makeHabitDetailPreview()
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    makeHabitDetailPreview()
        .preferredColorScheme(.dark)
}
