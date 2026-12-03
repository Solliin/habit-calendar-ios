import SwiftUI

/// Экран просмотра, восстановления и окончательного удаления архивных привычек.
@MainActor
struct ArchivedHabitsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var viewModel: SettingsViewModel
    @State private var habitPendingDeletion: Habit?
    private let presentsStatusAlert: Bool

    init(viewModel: SettingsViewModel) {
        _viewModel = State(initialValue: viewModel)
        self.presentsStatusAlert = false
    }

    init(container: AppContainer) {
        _viewModel = State(initialValue: SettingsViewModel(container: container))
        self.presentsStatusAlert = true
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    var body: some View {
        Group {
            if viewModel.archivedHabits.isEmpty {
                emptyState
            } else {
                archivedList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            WarmAmbientBackground(colorScheme: colorScheme)
        }
        .navigationTitle("Архив")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: viewModel.container.dataRevision) {
            await viewModel.syncIfNeeded()
        }
        .confirmationDialog(
            "Удалить привычку навсегда?",
            isPresented: Binding(
                get: { habitPendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        habitPendingDeletion = nil
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: habitPendingDeletion
        ) { habit in
            Button("Удалить навсегда", role: .destructive) {
                habitPendingDeletion = nil
                Task {
                    await viewModel.deleteHabitPermanently(id: habit.id)
                }
            }
            Button("Отмена", role: .cancel) {
                habitPendingDeletion = nil
            }
        } message: { habit in
            Text("Привычка «\(habit.displayTitle)» и вся её история отметок будут удалены без возможности восстановления.")
        }
        .alert(
            viewModel.statusAlertTitle ?? "",
            isPresented: Binding(
                get: { presentsStatusAlert && viewModel.statusAlertTitle != nil },
                set: { isPresented in
                    if !isPresented {
                        viewModel.clearStatusAlert()
                    }
                }
            )
        ) {
            Button("ОК", role: .cancel) {
                viewModel.clearStatusAlert()
            }
        } message: {
            if let message = viewModel.statusAlertMessage {
                Text(message)
            }
        }
    }

    private var emptyState: some View {
        VStack {
            Spacer()
            EmptyStateView(
                title: "Архив пуст",
                subtitle: "Архивированные привычки появятся здесь. Вы сможете вернуть любую из них обратно в список.",
                systemImage: "archivebox"
            )
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 76)
    }

    private var archivedList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 14) {
                ForEach(viewModel.archivedHabits) { habit in
                    ArchivedHabitRow(
                        habit: habit,
                        onRestore: {
                            Task {
                                await viewModel.restoreHabit(habit)
                            }
                        },
                        onDelete: {
                            habitPendingDeletion = habit
                        }
                    )
                }

                Text("Вы можете вернуть любую привычку в основной список или удалить её навсегда вместе с историей отметок.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(surface.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                    .padding(.horizontal, 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 106)
        }
    }
}

/// Карточка архивной привычки в стиле Warm Liquid Glass с кнопками восстановления и удаления.
@MainActor
private struct ArchivedHabitRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 44

    let habit: Habit
    let onRestore: () -> Void
    let onDelete: () -> Void

    private var palette: HabitPalette {
        HabitPalette.resolve(habit.theme, colorScheme: colorScheme)
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    private var resolvedBadgeSize: CGFloat {
        min(max(badgeSize, 40), 56)
    }

    private var trimmedEmoji: String {
        habit.emoji.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var scheduleSubtitle: String {
        switch habit.goalType {
        case .binary:
            return habit.schedule.summaryTitle
        case .counter(let target, let unit):
            let trimmedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
            let goalPart = trimmedUnit.isEmpty ? "Цель: \(target)" : "Цель: \(target) \(trimmedUnit)"
            return "\(habit.schedule.summaryTitle) • \(goalPart)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                paletteBadge
                habitInfo
                Spacer(minLength: 0)
            }

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    restoreButton
                    deleteButton
                }
            } else {
                HStack(spacing: 10) {
                    restoreButton
                    deleteButton
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(
            cornerRadius: 24,
            tint: palette.cardBackground.opacity(colorScheme == .dark ? 0.78 : 0.84),
            colorScheme: colorScheme
        )
    }

    private var habitInfo: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(habit.title)
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .foregroundStyle(surface.primaryText)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)

            Text(scheduleSubtitle)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(surface.secondaryText)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
        }
    }

    private var restoreButton: some View {
        Button(action: onRestore) {
            Text("Вернуть в список")
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(palette.accent)
                )
        }
        .buttonStyle(.plain)
    }

    private var deleteButton: some View {
        Button(role: .destructive, action: onDelete) {
            Text("Удалить")
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(.red)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(Color.red.opacity(colorScheme == .dark ? 0.22 : 0.12))
                        .overlay(
                            Capsule()
                                .stroke(Color.red.opacity(0.24), lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private var paletteBadge: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(palette.subCardBackground)
                .frame(width: resolvedBadgeSize, height: resolvedBadgeSize)
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(palette.accent.opacity(colorScheme == .dark ? 0.5 : 0.35), lineWidth: 1)
                )
                .overlay {
                    if trimmedEmoji.isEmpty {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(palette.accent)
                    } else {
                        Text(trimmedEmoji)
                            .font(.title3)
                    }
                }

            Circle()
                .fill(palette.accent)
                .frame(width: 10, height: 10)
                .overlay(
                    Circle()
                        .stroke(surface.surface, lineWidth: 1.5)
                )
                .offset(x: 2, y: 2)
        }
        .accessibilityHidden(true)
    }
}

@MainActor
private func makeArchivedPreviewContainer() -> AppContainer {
    let container = AppContainer.makePreview()
    let archived = Habit(
        title: "Вечерняя прогулка",
        emoji: "🚶",
        theme: .mint,
        goalType: .counter(target: 30, unit: "мин"),
        schedule: .weekdays([.monday, .wednesday, .friday]),
        createdAt: container.todayDayKey,
        isArchived: true
    )
    try? container.repository.saveHabit(archived)
    return container
}

#Preview("С архивом · Светлая") {
    NavigationStack {
        ArchivedHabitsView(container: makeArchivedPreviewContainer())
    }
    .preferredColorScheme(.light)
}

#Preview("С архивом · Тёмная") {
    NavigationStack {
        ArchivedHabitsView(container: makeArchivedPreviewContainer())
    }
    .preferredColorScheme(.dark)
}

#Preview("Пустой архив") {
    NavigationStack {
        ArchivedHabitsView(container: AppContainer.makePreview())
    }
}
