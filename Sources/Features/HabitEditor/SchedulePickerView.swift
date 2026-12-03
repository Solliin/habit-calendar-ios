import SwiftUI

/// Компонент выбора расписания привычки: ежедневно, по дням недели или N раз в неделю.
struct SchedulePickerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .footnote) private var weekdayChipSize: CGFloat = 36

    @Binding var scheduleKind: EditorScheduleKind
    @Binding var selectedWeekdays: Set<Weekday>
    @Binding var weeklyTarget: Int
    let palette: HabitPalette
    var onSelectionChanged: (() -> Void)? = nil

    private var resolvedWeekdayChipSize: CGFloat {
        min(42, max(34, weekdayChipSize))
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            scheduleKindSelector

            switch scheduleKind {
            case .daily:
                Text("Выполнять привычку каждый день")
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(surface.secondaryText)

            case .weekdays:
                weekdaySelector

            case .weeklyTarget:
                weeklyTargetSelector
            }
        }
        .padding(.vertical, 4)
        .animation(.easeInOut(duration: 0.2), value: scheduleKind)
    }

    // MARK: - Subviews

    private var scheduleKindSelector: some View {
        HStack(spacing: 6) {
            ForEach(EditorScheduleKind.allCases) { kind in
                let isSelected = scheduleKind == kind
                Button {
                    scheduleKind = kind
                    onSelectionChanged?()
                } label: {
                    Text(kind.title)
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                        .foregroundStyle(
                            isSelected
                                ? palette.accentContrastForeground
                                : surface.primaryText.opacity(0.84)
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? palette.accent : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(surface.secondarySurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(surface.divider, lineWidth: 1)
        )
    }

    private var weekdaySelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(Weekday.mondayFirstOrder) { weekday in
                    let isSelected = selectedWeekdays.contains(weekday)
                    Button {
                        toggleWeekday(weekday)
                    } label: {
                        Text(weekday.shortTitle)
                            .font(.system(.footnote, design: .rounded).weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(isSelected ? palette.accentContrastForeground : palette.accent)
                            .frame(width: resolvedWeekdayChipSize, height: resolvedWeekdayChipSize)
                            .background(
                                Circle()
                                    .fill(isSelected ? palette.accent : palette.mutedCircle)
                            )
                            .overlay(
                                Circle()
                                    .stroke(
                                        palette.accent.opacity(isSelected ? 0 : (colorScheme == .dark ? 0.35 : 0.18)),
                                        lineWidth: 1
                                    )
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(weekday.shortTitle)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            if selectedWeekdays.isEmpty {
                Text("Выберите хотя бы один день недели")
                    .font(.system(.caption, design: .rounded).weight(.medium))
                    .foregroundStyle(.red)
            } else {
                Text(HabitSchedule.weekdays(selectedWeekdays).summaryTitle)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(surface.secondaryText)
            }
        }
    }

    private var weeklyTargetSelector: some View {
        Stepper(value: $weeklyTarget, in: 1...7) {
            HStack(spacing: 6) {
                Text("Цель:")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(surface.secondaryText)
                Text(HabitSchedule.weeklyTarget(daysPerWeek: weeklyTarget).summaryTitle)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(surface.primaryText)
            }
        }
        .onChange(of: weeklyTarget) { _, _ in
            onSelectionChanged?()
        }
    }

    // MARK: - Actions

    private func toggleWeekday(_ weekday: Weekday) {
        if selectedWeekdays.contains(weekday) {
            selectedWeekdays.remove(weekday)
        } else {
            selectedWeekdays.insert(weekday)
        }
        onSelectionChanged?()
    }
}

private struct SchedulePreviewContainer: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var kind: EditorScheduleKind = .weekdays
    @State private var weekdays: Set<Weekday> = [.monday, .wednesday, .friday]
    @State private var target = 3

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        Form {
            Section("Расписание") {
                SchedulePickerView(
                    scheduleKind: $kind,
                    selectedWeekdays: $weekdays,
                    weeklyTarget: $target,
                    palette: HabitPalette.resolve(.amber, colorScheme: colorScheme)
                )
            }
            .listRowBackground(surface.surface)
        }
        .scrollContentBackground(.hidden)
        .background(surface.canvas)
    }
}

#Preview {
    SchedulePreviewContainer()
}
