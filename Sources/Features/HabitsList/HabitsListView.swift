import SwiftUI

/// Главный экран со списком привычек, фильтрами, поиском и быстрыми действиями.
@MainActor
struct HabitsListView: View {
    private enum LocalSheet: Identifiable {
        case friendStory(UUID)
        case counterInput(HabitCardPresentation)

        var id: String {
            switch self {
            case .friendStory(let id):
                return "story-\(id.uuidString)"
            case .counterInput(let card):
                return "counter-\(card.id.uuidString)"
            }
        }
    }

    let container: AppContainer
    private let showsHeaderAddButton: Bool
    private let managesRootSheets: Bool
    private let externalRouter: AppRouter?

    @State private var viewModel: HabitsListViewModel
    @State private var ownedRouter: AppRouter
    @State private var editMode: EditMode = .inactive
    @State private var localSheet: LocalSheet?
    @State private var pendingJoinCode: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        container: AppContainer,
        router: AppRouter? = nil,
        showsHeaderAddButton: Bool = true,
        managesRootSheets: Bool = true
    ) {
        self.container = container
        self.externalRouter = router
        self.showsHeaderAddButton = showsHeaderAddButton
        self.managesRootSheets = managesRootSheets
        self._viewModel = State(initialValue: HabitsListViewModel(container: container))
        self._ownedRouter = State(initialValue: router ?? AppRouter())
    }

    private var activeRouter: AppRouter {
        externalRouter ?? ownedRouter
    }

    private var activeSheetBinding: Binding<AppSheetRoute?> {
        Binding(
            get: { activeRouter.activeSheet },
            set: { activeRouter.activeSheet = $0 }
        )
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    var body: some View {
        applyRootPresentationIfNeeded(to: mainContent)
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

            List {
                headerRows
                contentSection
                bottomSpacerRow
            }
            .listStyle(.plain)
            .listSectionSpacing(0)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollIndicators(.hidden)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, $editMode)
        }
        .background {
            WarmAmbientBackground(colorScheme: colorScheme)
        }
        .overlay(alignment: .bottom) {
            bottomOverlay
        }
        .sheet(item: $localSheet) { sheet in
            switch sheet {
            case .friendStory(let storyID):
                if let story = viewModel.friendStories.first(where: { $0.id == storyID }) {
                    FriendStorySheetView(
                        story: story,
                        currentCheersCount: story.cheersCount,
                        onCheer: {
                            viewModel.sendCheer(to: story)
                        }
                    )
                } else {
                    Color.clear
                        .onAppear {
                            localSheet = nil
                        }
                }

            case .counterInput(let card):
                CounterValueInputSheet(
                    title: card.habit.title,
                    subtitle: "Сегодня",
                    currentValue: card.todayValue,
                    targetValue: card.habit.goalType.targetValue,
                    unit: card.habit.goalType.unitTitle,
                    accentColor: card.palette(for: colorScheme).accent,
                    onCommit: { newValue in
                        viewModel.setCounterValue(
                            habitID: card.id,
                            dayKey: container.todayDayKey,
                            value: newValue
                        )
                    }
                )
            }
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
        .onChange(of: viewModel.canReorderManually) { _, canReorder in
            if !canReorder && editMode == .active {
                withAnimation(.snappy(duration: 0.2)) {
                    editMode = .inactive
                }
            }
        }
    }

    @ViewBuilder
    private func applyRootPresentationIfNeeded<Content: View>(to content: Content) -> some View {
        if managesRootSheets {
            content
                .sheet(item: activeSheetBinding, onDismiss: {
                    pendingJoinCode = nil
                }) { route in
                    switch route {
                    case .detail(let habitID):
                        HabitDetailView(habitID: habitID, container: container)
                    case .editor(let mode):
                        HabitEditorView(mode: mode, container: container)
                    case .settings:
                        SettingsView(container: container, showsDismissButton: true)
                    case .paywall(let trigger):
                        PaywallView(trigger: trigger, container: container) {
                            viewModel.load()
                        }
                    case .joinCircle:
                        JoinCircleSheetView(
                            container: container,
                            initialCode: pendingJoinCode,
                            onJoined: { _ in
                                pendingJoinCode = nil
                                viewModel.load()
                            }
                        )
                    }
                }
                .onAppear {
                    handlePendingDeepLinkIfNeeded()
                    handlePendingInviteCodeIfNeeded()
                }
                .onChange(of: container.pendingDeepLinkHabitID) { _, _ in
                    handlePendingDeepLinkIfNeeded()
                }
                .onChange(of: container.pendingInviteCode) { _, _ in
                    handlePendingInviteCodeIfNeeded()
                }
        } else {
            content
        }
    }

    // MARK: - Header & Controls

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Привычки")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(surface.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(viewModel.todayHeaderSubtitle)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .monospacedDigit()
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        viewModel.toggleSearch()
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(
                            viewModel.isSearchVisible ? surface.warmAccent : surface.primaryText
                        )
                        .frame(width: 40, height: 40)
                        .liquidGlassCircle(colorScheme: colorScheme)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Поиск")

                Menu {
                    ForEach(HabitSortOrder.allCases) { order in
                        Button {
                            container.haptics.selectionChanged()
                            withAnimation(.snappy(duration: 0.2)) {
                                viewModel.sortOrder = order
                            }
                        } label: {
                            if viewModel.sortOrder == order {
                                Label(order.title, systemImage: "checkmark")
                            } else {
                                Text(order.title)
                            }
                        }
                    }

                    if viewModel.canReorderManually {
                        Divider()

                        Button {
                            container.haptics.selectionChanged()
                            withAnimation(.snappy(duration: 0.2)) {
                                editMode = editMode == .active ? .inactive : .active
                            }
                        } label: {
                            Label(
                                editMode == .active ? "Завершить сортировку" : "Изменить порядок",
                                systemImage: editMode == .active ? "checkmark.circle" : "line.3.horizontal"
                            )
                        }
                    }
                } label: {
                    let isSortActive = viewModel.sortOrder != .manual || editMode == .active
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isSortActive ? surface.warmAccent : surface.primaryText)
                        .frame(width: 40, height: 40)
                        .liquidGlassCircle(colorScheme: colorScheme)
                        .contentShape(Circle())
                }
                .accessibilityLabel("Сортировка")

                if showsHeaderAddButton {
                    Button {
                        openCreateOrPaywall()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(
                                Circle()
                                    .fill(surface.warmAccent.opacity(0.92))
                            )
                            .liquidGlassCircle(colorScheme: colorScheme)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Добавить привычку")
                }
            }
        }
    }

    @ViewBuilder
    private var headerRows: some View {
        if container.isUsingInMemoryFallback {
            storageFallbackBanner(
                container.storageFallbackMessage
                    ?? "Не удалось открыть локальное хранилище. Данные работают в памяти и не сохранятся после перезапуска."
            )
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .deleteDisabled(true)
        }

        if viewModel.isSearchVisible {
            searchBar
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 10, trailing: 16))
                .deleteDisabled(true)
        }

        if !viewModel.friendStories.isEmpty || !viewModel.cards.isEmpty {
            FriendsStoriesStripView(
                stories: viewModel.friendStories,
                onTapStory: { story in
                    localSheet = .friendStory(story.id)
                },
                onTapInvite: {
                    if managesRootSheets {
                        pendingJoinCode = container.consumePendingInviteCode()
                    }
                    activeRouter.openJoinCircle()
                }
            )
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 10, trailing: 0))
            .deleteDisabled(true)
        }

        if !viewModel.cards.isEmpty {
            filterAndStatusRow
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 10, trailing: 0))
                .deleteDisabled(true)
        }

        if let errorMessage = viewModel.errorMessage {
            errorBanner(errorMessage)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 10, trailing: 16))
                .deleteDisabled(true)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(surface.secondaryText)

            TextField("Поиск привычек", text: $viewModel.searchText)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(surface.primaryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(surface.secondaryText)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassCard(
            cornerRadius: 16,
            tint: surface.secondarySurface.opacity(colorScheme == .dark ? 0.78 : 0.84),
            colorScheme: colorScheme
        )
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var filterAndStatusRow: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(HabitFilter.allCases) { filterOption in
                        let isSelected = viewModel.filter == filterOption
                        Button {
                            container.haptics.selectionChanged()
                            withAnimation(.snappy(duration: 0.2)) {
                                viewModel.filter = filterOption
                            }
                        } label: {
                            Text(filterOption.title)
                                .font(.system(.footnote, design: .rounded, weight: .semibold))
                                .foregroundStyle(isSelected ? surface.canvas : surface.primaryText.opacity(0.82))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? surface.primaryText : surface.secondarySurface)
                                )
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
            }

            if editMode == .active {
                Button {
                    container.haptics.selectionChanged()
                    withAnimation(.snappy(duration: 0.2)) {
                        editMode = .inactive
                    }
                } label: {
                    Text("Готово")
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .foregroundStyle(surface.warmAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(surface.warmAccent.opacity(colorScheme == .dark ? 0.20 : 0.12))
                        )
                }
                .buttonStyle(.borderless)
                .padding(.trailing, 16)
            }
        }
    }

    // MARK: - Content & Empty States

    @ViewBuilder
    private var contentSection: some View {
        let visibleCards = viewModel.filteredCards
        let rowInsets = container.listDensity == .cards
            ? EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16)
            : EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16)

        if viewModel.cards.isEmpty {
            EmptyStateView(
                title: "Пока нет привычек",
                subtitle: "Создайте собственную привычку или добавьте один из популярных шаблонов ниже.",
                systemImage: "calendar.badge.plus",
                primaryButtonTitle: "Создать привычку",
                onPrimaryAction: {
                    openCreateOrPaywall()
                }
            )
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 10, trailing: 16))
            .deleteDisabled(true)

            quickTemplatesSection
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 6, trailing: 16))
                .deleteDisabled(true)
        } else if visibleCards.isEmpty {
            filteredEmptyState
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .deleteDisabled(true)
        } else {
            ForEach(visibleCards) { card in
                habitRow(for: card)
                    .contextMenu {
                        cardContextMenu(for: card)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button {
                            Task {
                                await viewModel.archiveHabit(habitID: card.id)
                            }
                        } label: {
                            Label("В архив", systemImage: "archivebox")
                        }
                        .tint(surface.warmAccent)
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(rowInsets)
                    .deleteDisabled(true)
            }
            .onMove(perform: viewModel.canReorderManually ? { source, destination in
                viewModel.moveHabits(from: source, to: destination)
            } : nil)
        }
    }

    @ViewBuilder
    private func habitRow(for card: HabitCardPresentation) -> some View {
        switch container.listDensity {
        case .cards:
            HabitCardView(
                card: card,
                onSelectCard: {
                    activeRouter.openDetail(habitID: card.habit.id)
                },
                onTapDay: { dayKey in
                    viewModel.tapDay(habitID: card.habit.id, dayKey: dayKey)
                },
                onAdjustTodayCounter: { delta in
                    viewModel.adjustTodayCounter(habitID: card.habit.id, delta: delta)
                },
                onTapCounterValue: {
                    localSheet = .counterInput(card)
                }
            )

        case .compact:
            CompactHabitRowView(
                card: card,
                onSelectCard: {
                    activeRouter.openDetail(habitID: card.habit.id)
                },
                onTapToday: {
                    viewModel.tapDay(habitID: card.habit.id, dayKey: container.todayDayKey)
                },
                onAdjustTodayCounter: { delta in
                    viewModel.adjustTodayCounter(habitID: card.habit.id, delta: delta)
                },
                onTapCounterValue: {
                    localSheet = .counterInput(card)
                }
            )
        }
    }

    @ViewBuilder
    private func cardContextMenu(for card: HabitCardPresentation) -> some View {
        Button {
            activeRouter.openDetail(habitID: card.id)
        } label: {
            Label("Открыть статистику", systemImage: "chart.bar.xaxis")
        }

        Button {
            activeRouter.openEditHabit(card.habit)
        } label: {
            Label("Изменить", systemImage: "pencil")
        }

        if card.habit.goalType.isCounter {
            Button {
                localSheet = .counterInput(card)
            } label: {
                Label("Ввести значение", systemImage: "number")
            }
        }

        if !card.isCompletedToday {
            Button {
                viewModel.completeToday(habitID: card.id)
            } label: {
                Label("Выполнить сегодня", systemImage: "checkmark.circle")
            }
        }

        if card.todayValue > 0 {
            Button {
                viewModel.resetToday(habitID: card.id)
            } label: {
                Label("Сбросить сегодня", systemImage: "arrow.uturn.backward")
            }
        }

        Divider()

        Button(role: .destructive) {
            Task {
                await viewModel.archiveHabit(habitID: card.id)
            }
        } label: {
            Label("В архив", systemImage: "archivebox")
        }
    }

    @ViewBuilder
    private var filteredEmptyState: some View {
        if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            EmptyStateView(
                title: "Ничего не найдено",
                subtitle: "Попробуйте изменить запрос или сбросить фильтр.",
                systemImage: "magnifyingglass",
                primaryButtonTitle: "Сбросить поиск",
                onPrimaryAction: {
                    viewModel.searchText = ""
                    viewModel.filter = .all
                }
            )
        } else if viewModel.filter == .incompleteToday {
            EmptyStateView(
                title: "На сегодня всё выполнено!",
                subtitle: "Все запланированные на сегодня привычки уже отмечены.",
                systemImage: "checkmark.circle",
                primaryButtonTitle: "Показать все",
                onPrimaryAction: {
                    viewModel.filter = .all
                }
            )
        } else {
            EmptyStateView(
                title: "На сегодня привычек нет",
                subtitle: "На этот день недели нет запланированных привычек.",
                systemImage: "calendar",
                primaryButtonTitle: "Показать все",
                onPrimaryAction: {
                    viewModel.filter = .all
                }
            )
        }
    }

    private var quickTemplatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Быстрый старт")
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .foregroundStyle(surface.primaryText)

            VStack(spacing: 10) {
                ForEach(StarterTemplates.quickTemplates) { template in
                    let palette = HabitPalette.resolve(template.theme, colorScheme: colorScheme)
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            if !viewModel.attemptCreateFromTemplate(template) {
                                activeRouter.openPaywall(.habitLimit)
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Text(template.emoji)
                                .font(.system(size: 22))
                                .frame(width: 40, height: 40)
                                .background(
                                    Circle()
                                        .fill(palette.subCardBackground)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.title)
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .foregroundStyle(surface.primaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)

                                Text(template.subtitle)
                                    .font(.system(.caption, design: .rounded))
                                    .foregroundStyle(surface.secondaryText)
                                    .lineLimit(2)
                            }

                            Spacer()

                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(palette.accent)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .liquidGlassCard(
                            cornerRadius: 20,
                            tint: palette.cardBackground.opacity(colorScheme == .dark ? 0.78 : 0.82),
                            colorScheme: colorScheme
                        )
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private var bottomSpacerRow: some View {
        Color.clear
            .frame(height: 112)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .deleteDisabled(true)
    }

    // MARK: - Banners & Bottom Overlay

    private func storageFallbackBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .padding(.top, 2)

            Text(message)
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .foregroundStyle(surface.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.red.opacity(colorScheme == .dark ? 0.22 : 0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.red.opacity(colorScheme == .dark ? 0.40 : 0.24), lineWidth: 1)
                )
        )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .foregroundStyle(surface.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                viewModel.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(surface.secondaryText)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Скрыть ошибку")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(colorScheme == .dark ? 0.22 : 0.12))
        )
    }

    private var bottomOverlay: some View {
        VStack(spacing: 10) {
            if let undoAction = viewModel.undoAction {
                undoToast(undoAction)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: undoAction.id) {
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        guard !Task.isCancelled else { return }
                        if viewModel.undoAction?.id == undoAction.id {
                            viewModel.dismissUndo()
                        }
                    }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, showsHeaderAddButton ? 14 : 78)
        .animation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.24), value: viewModel.undoAction?.id)
    }

    private func undoToast(_ action: HabitUndoAction) -> some View {
        HStack(spacing: 12) {
            Text(action.message)
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .foregroundStyle(surface.canvas)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                viewModel.performUndo()
            } label: {
                Text("Отменить")
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(surface.warmAccent)
            }
            .buttonStyle(.plain)

            Button {
                viewModel.dismissUndo()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(surface.canvas.opacity(0.75))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть уведомление")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            Capsule()
                .fill(surface.primaryText)
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.16),
                    radius: 12,
                    x: 0,
                    y: 4
                )
        )
    }

    // MARK: - Navigation Helpers

    private func openCreateOrPaywall() {
        if viewModel.canCreateNewHabit {
            activeRouter.openCreateHabit()
        } else {
            activeRouter.openPaywall(.habitLimit)
        }
    }

    private func handlePendingDeepLinkIfNeeded() {
        guard let habitID = container.consumePendingDeepLinkHabitID() else { return }
        activeRouter.openDetail(habitID: habitID)
    }

    private func handlePendingInviteCodeIfNeeded() {
        guard let code = container.consumePendingInviteCode() else { return }
        pendingJoinCode = code
        activeRouter.openJoinCircle()
    }
}

#Preview("Светлая тема") {
    HabitsListView(container: AppContainer.makePreview())
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    HabitsListView(container: AppContainer.makePreview())
        .preferredColorScheme(.dark)
}
