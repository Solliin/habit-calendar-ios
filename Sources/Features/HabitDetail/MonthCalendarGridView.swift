import SwiftUI

/// Интерактивная 7-колоночная сетка календарного месяца в карточке «Тёплого мягкого минимализма»
/// с навигацией стрелками и горизонтальным свайпом.
struct MonthCalendarGridView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGFloat = 0
    @State private var didFireBoundaryHaptic = false
    @State private var boundaryNudgeX: CGFloat = 0
    @State private var nudgeTrigger = 0

    let summary: HabitMonthSummary
    let palette: HabitPalette
    let selectedDay: DayKey?
    let monthTitle: String?
    let canGoNextMonth: Bool
    let navigationDirection: MonthNavigationDirection
    let onPreviousMonth: (() -> Void)?
    let onNextMonth: (() -> Void)?
    let onSwipeMonth: ((CGFloat) -> Void)?
    let onBoundaryHit: (() -> Void)?
    let onTapDay: (DayKey) -> Void

    private let cellHeight: CGFloat = 44
    private static let maxDragFeedbackOffset: CGFloat = 42

    init(
        summary: HabitMonthSummary,
        palette: HabitPalette,
        selectedDay: DayKey? = nil,
        monthTitle: String? = nil,
        canGoNextMonth: Bool = false,
        navigationDirection: MonthNavigationDirection = .forward,
        onPreviousMonth: (() -> Void)? = nil,
        onNextMonth: (() -> Void)? = nil,
        onSwipeMonth: ((CGFloat) -> Void)? = nil,
        onBoundaryHit: (() -> Void)? = nil,
        onTapDay: @escaping (DayKey) -> Void
    ) {
        self.summary = summary
        self.palette = palette
        self.selectedDay = selectedDay
        self.monthTitle = monthTitle
        self.canGoNextMonth = canGoNextMonth
        self.navigationDirection = navigationDirection
        self.onPreviousMonth = onPreviousMonth
        self.onNextMonth = onNextMonth
        self.onSwipeMonth = onSwipeMonth
        self.onBoundaryHit = onBoundaryHit
        self.onTapDay = onTapDay
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    private var showsHeader: Bool {
        monthTitle != nil || onPreviousMonth != nil || onNextMonth != nil
    }

    private var supportsMonthSwipe: Bool {
        onSwipeMonth != nil || onPreviousMonth != nil || onNextMonth != nil
    }

    private var monthKey: String {
        "\(summary.year)-\(summary.month)"
    }

    private var monthTransition: AnyTransition {
        guard AppMotion.shouldAnimate(reduceMotion: reduceMotion) else {
            return .opacity
        }
        let insertionEdge: Edge = navigationDirection == .forward ? .trailing : .leading
        let removalEdge: Edge = navigationDirection == .forward ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge).combined(with: .opacity),
            removal: .move(edge: removalEdge).combined(with: .opacity)
        )
    }

    var body: some View {
        VStack(spacing: 14) {
            if showsHeader {
                headerRow
            }

            weekdayHeaderRow

            ZStack {
                daysGrid
                    .compositingGroup()
                    .id(monthKey)
                    .transition(monthTransition)
                    .offset(x: dragOffset + boundaryNudgeX)
            }
            .clipped()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(surface.surface)
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.045),
                    radius: colorScheme == .dark ? 14 : 16,
                    x: 0,
                    y: colorScheme == .dark ? 6 : 8
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(surface.divider, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .simultaneousGesture(horizontalMonthSwipeGesture, including: supportsMonthSwipe ? .all : .none)
        .animation(
            AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.20),
            value: selectedDay
        )
        .task(id: nudgeTrigger) {
            guard nudgeTrigger > 0 else { return }
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.26, dampingFraction: 0.55)) {
                boundaryNudgeX = 0
            }
        }
    }

    // MARK: - Subviews

    private var headerRow: some View {
        HStack(spacing: 12) {
            if let monthTitle {
                Text(monthTitle)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .conditionalNumericTransition(reduceMotion: reduceMotion)
            }

            Spacer(minLength: 8)

            if onPreviousMonth != nil || onNextMonth != nil {
                HStack(spacing: 8) {
                    if let onPreviousMonth {
                        Button {
                            withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.30, dampingFraction: 0.88)) {
                                onPreviousMonth()
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(surface.primaryText.opacity(0.84))
                                .frame(width: 36, height: 36)
                                .liquidGlassCircle(colorScheme: colorScheme, useMaterial: false)
                                .contentShape(Circle())
                        }
                        .buttonStyle(LiquidGlassPressButtonStyle())
                        .accessibilityLabel("Предыдущий месяц")
                    }

                    if let onNextMonth {
                        Button {
                            withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.30, dampingFraction: 0.88)) {
                                onNextMonth()
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(surface.primaryText.opacity(0.84))
                                .frame(width: 36, height: 36)
                                .liquidGlassCircle(colorScheme: colorScheme, useMaterial: false)
                                .contentShape(Circle())
                        }
                        .buttonStyle(LiquidGlassPressButtonStyle())
                        .disabled(!canGoNextMonth)
                        .opacity(canGoNextMonth ? 1 : 0.32)
                        .accessibilityLabel("Следующий месяц")
                    }
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private var weekdayHeaderRow: some View {
        HStack(spacing: 4) {
            ForEach(Weekday.mondayFirstOrder) { weekday in
                Text(weekday.shortTitle)
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var daysGrid: some View {
        let leadingEmpty = max(0, summary.leadingEmptySlots)
        let totalSlots = leadingEmpty + summary.days.count
        let weekCount = max(1, (totalSlots + 6) / 7)

        return VStack(spacing: 8) {
            ForEach(0..<weekCount, id: \.self) { weekIndex in
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { colIndex in
                        let slot = weekIndex * 7 + colIndex
                        let dayIndex = slot - leadingEmpty
                        if dayIndex >= 0 && dayIndex < summary.days.count {
                            dayCell(for: summary.days[dayIndex])
                        } else {
                            Color.clear
                                .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Horizontal Month Swipe

    private var horizontalMonthSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > 14, abs(dx) > abs(dy) * 1.4 else {
                    if dragOffset != 0 {
                        withAnimation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.20)) {
                            dragOffset = 0
                        }
                    }
                    return
                }

                let isBlockedForward = dx < 0 && !canGoNextMonth
                if isBlockedForward && dx <= -24 && !didFireBoundaryHaptic {
                    didFireBoundaryHaptic = true
                    onBoundaryHit?()
                }

                let damping: CGFloat = isBlockedForward ? 0.16 : 0.42
                let maxLimit: CGFloat = isBlockedForward ? 16 : Self.maxDragFeedbackOffset
                let rawOffset = dx * damping
                dragOffset = max(-maxLimit, min(maxLimit, rawOffset))
            }
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                let isHorizontal = abs(dx) > 14 && abs(dx) > abs(dy) * 1.4
                let shouldResetBoundary = didFireBoundaryHaptic
                didFireBoundaryHaptic = false
                guard dragOffset != 0 || isHorizontal || shouldResetBoundary else { return }

                withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.30, dampingFraction: 0.86)) {
                    dragOffset = 0
                    guard isHorizontal else { return }

                    if let onSwipeMonth {
                        onSwipeMonth(dx)
                    } else if dx <= -48, canGoNextMonth {
                        onNextMonth?()
                    } else if dx >= 48 {
                        onPreviousMonth?()
                    }
                }
            }
    }

    // MARK: - Day Cell

    private func dayCell(for day: HabitMonthDayState) -> some View {
        let isSelected = selectedDay == day.dayKey && !day.isFuture

        return Button {
            if day.isFuture {
                onBoundaryHit?()
                if AppMotion.shouldAnimate(reduceMotion: reduceMotion) {
                    withAnimation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.08)) {
                        boundaryNudgeX = -3.5
                    }
                    nudgeTrigger &+= 1
                }
            } else {
                onTapDay(day.dayKey)
            }
        } label: {
            ZStack {
                DayCircleView(
                    label: day.label,
                    progress: day.progress,
                    isCompleted: day.isCompleted,
                    isToday: day.isToday,
                    isScheduled: day.isScheduled,
                    isFuture: day.isFuture,
                    palette: palette,
                    diameter: 33,
                    showsCheckmarkWhenCompleted: false
                )
                .equatable()

                if isSelected {
                    Circle()
                        .stroke(palette.accent, lineWidth: 2.2)
                        .frame(width: 39, height: 39)
                }
            }
            .frame(maxWidth: .infinity, minHeight: cellHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(DayCirclePressButtonStyle())
        .accessibilityLabel(dayAccessibilityLabel(for: day, isSelected: isSelected))
        .accessibilityValue(dayAccessibilityValue(for: day))
        .accessibilityHint(dayAccessibilityHint(for: day, isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func dayAccessibilityLabel(for day: HabitMonthDayState, isSelected: Bool) -> String {
        var parts = ["День \(day.dayNumber)"]
        if day.isToday {
            parts.append("сегодня")
        } else if day.isFuture {
            parts.append("будущий день")
        }
        if isSelected {
            parts.append("выбран")
        }
        return parts.joined(separator: ", ")
    }

    private func dayAccessibilityValue(for day: HabitMonthDayState) -> String {
        if day.isFuture {
            return "Недоступно"
        }
        if day.isCompleted {
            return "Выполнено"
        }
        if day.targetValue > 1 && day.value > 0 {
            return "\(day.value) из \(day.targetValue)"
        }
        return "Не выполнено"
    }

    private func dayAccessibilityHint(for day: HabitMonthDayState, isSelected: Bool) -> String {
        guard !day.isFuture else { return "" }
        if selectedDay != nil {
            return isSelected
                ? "Нажмите, чтобы увеличить значение"
                : "Нажмите, чтобы выбрать день для редактирования"
        }
        return day.isCompleted
            ? "Нажмите, чтобы снять отметку"
            : "Нажмите, чтобы отметить выполнение"
    }
}

private struct MonthGridPreviewContainer: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let engine = CalendarEngine()
        let calculator = ProgressCalculator(calendarEngine: engine)
        let habit = Habit(
            title: "Чтение",
            emoji: "📖",
            theme: .blue,
            goalType: .counter(target: 20, unit: "стр"),
            schedule: .daily,
            createdAt: DayKey(year: 2026, month: 10, day: 1)
        )
        let referenceDay = DayKey(year: 2026, month: 10, day: 21)
        let selected = DayKey(year: 2026, month: 10, day: 19)
        let summary = calculator.monthSummary(
            habit: habit,
            year: 2026,
            month: 10,
            entriesByDay: [
                DayKey(year: 2026, month: 10, day: 18): 20,
                DayKey(year: 2026, month: 10, day: 19): 10,
                DayKey(year: 2026, month: 10, day: 20): 20,
                DayKey(year: 2026, month: 10, day: 21): 12
            ],
            referenceDay: referenceDay
        )
        let palette = HabitPalette.resolve(habit.theme, colorScheme: colorScheme)

        MonthCalendarGridView(
            summary: summary,
            palette: palette,
            selectedDay: selected,
            monthTitle: "Октябрь 2026",
            canGoNextMonth: false,
            onPreviousMonth: {},
            onNextMonth: {},
            onTapDay: { _ in }
        )
        .padding(20)
        .background(palette.detailBackground)
    }
}

#Preview("Светлая тема") {
    MonthGridPreviewContainer()
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    MonthGridPreviewContainer()
        .preferredColorScheme(.dark)
}
