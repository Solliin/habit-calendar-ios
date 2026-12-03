import SwiftUI
import UniformTypeIdentifiers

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
    @State private var isReordering = false
    @State private var draggedHabitID: UUID?
    @State private var swipedHabitID: UUID?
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
        let listSpacing: CGFloat = container.listDensity == .cards ? 14 : 8

        return VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: listSpacing) {
                    headerRows
                    contentSection
                    bottomSpacerRow
                }
                .padding(.top, 4)
            }
        }
        .background {
            WarmAmbientBackground(colorScheme: colorScheme)
        }
        .onDrop(
            of: [.text],
            delegate: HabitReorderFallbackDropDelegate(
                draggedHabitID: $draggedHabitID,
                onFinishDrag: {
                    viewModel.persistManualOrder()
                }
            )
        )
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
        .onDisappear {
            draggedHabitID = nil
            swipedHabitID = nil
            viewModel.persistManualOrder()
        }
        .onChange(of: container.dataRevision) { _, _ in
            viewModel.syncIfNeeded()
        }
        .onChange(of: draggedHabitID) { _, newValue in
            if newValue != nil && swipedHabitID != nil {
                swipedHabitID = nil
            }
        }
        .onChange(of: isReordering) { _, reordering in
            if reordering && swipedHabitID != nil {
                swipedHabitID = nil
            }
        }
        .onChange(of: viewModel.filter) { _, _ in
            if swipedHabitID != nil {
                swipedHabitID = nil
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                viewModel.syncIfNeeded()
            } else {
                draggedHabitID = nil
                swipedHabitID = nil
                viewModel.persistManualOrder()
            }
        }
        .onChange(of: viewModel.canReorderManually) { _, canReorder in
            if !canReorder && isReordering {
                withAnimation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.2)) {
                    isReordering = false
                }
            }
            if !canReorder {
                draggedHabitID = nil
                viewModel.persistManualOrder()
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
                    .conditionalNumericTransition(reduceMotion: reduceMotion)
            }

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        viewModel.toggleSearch()
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(
                            viewModel.isSearchVisible ? surface.warmAccent : surface.primaryText
                        )
                        .frame(width: 44, height: 44)
                        .liquidGlassCircle(colorScheme: colorScheme)
                        .contentShape(Circle())
                }
                .buttonStyle(LiquidGlassPressButtonStyle())
                .accessibilityLabel("Поиск")

                Menu {
                    ForEach(HabitSortOrder.allCases) { order in
                        Button {
                            container.haptics.selectionChanged()
                            withAnimation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.2)) {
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
                            withAnimation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.2)) {
                                isReordering.toggle()
                            }
                        } label: {
                            Label(
                                isReordering ? "Завершить сортировку" : "Изменить порядок",
                                systemImage: isReordering ? "checkmark.circle" : "line.3.horizontal"
                            )
                        }
                    }
                } label: {
                    let isSortActive = viewModel.sortOrder != .manual || isReordering
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isSortActive ? surface.warmAccent : surface.primaryText)
                        .frame(width: 44, height: 44)
                        .liquidGlassCircle(colorScheme: colorScheme)
                        .contentShape(Circle())
                }
                .accessibilityLabel("Сортировка")

                if showsHeaderAddButton {
                    Button {
                        openCreateOrPaywall()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(
                                Circle()
                                    .fill(surface.warmAccent.opacity(0.92))
                            )
                            .liquidGlassCircle(colorScheme: colorScheme)
                            .contentShape(Circle())
                    }
                    .buttonStyle(LiquidGlassPressButtonStyle())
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
            .padding(.horizontal, 16)
        }

        if viewModel.isSearchVisible {
            searchBar
                .padding(.horizontal, 16)
        }

        if !viewModel.friendStories.isEmpty || !viewModel.cards.isEmpty {
            FriendsStoriesStripView(
                stories: viewModel.friendStories,
                onTapStory: { story in
                    localSheet = .friendStory(story.id)
                },
                onTapInvite: {
                    container.haptics.impactLight()
                    if managesRootSheets {
                        pendingJoinCode = container.consumePendingInviteCode()
                    }
                    activeRouter.openJoinCircle()
                }
            )
        }

        if !viewModel.cards.isEmpty {
            filterAndStatusRow
        }

        if let errorMessage = viewModel.errorMessage {
            errorBanner(errorMessage)
                .padding(.horizontal, 16)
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
                .buttonStyle(.plain)
                .accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassChrome(cornerRadius: 18, colorScheme: colorScheme)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var filterAndStatusRow: some View {
        HStack(spacing: 8) {
            LiquidGlassSegmentedControl(
                options: HabitFilter.allCases,
                selected: viewModel.filter,
                titleForOption: \.title,
                colorScheme: colorScheme,
                controlHeight: 34,
                accessibilityLabelText: "Фильтр привычек",
                onHapticTick: { container.haptics.selectionChanged() },
                onSelect: { filterOption in
                    viewModel.filter = filterOption
                }
            )

            if isReordering {
                Button {
                    container.haptics.selectionChanged()
                    withAnimation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.2)) {
                        isReordering = false
                    }
                } label: {
                    Text("Готово")
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .foregroundStyle(surface.warmAccent)
                        .padding(.horizontal, 12)
                        .frame(height: 42)
                        .background(
                            Capsule()
                                .fill(surface.warmAccent.opacity(colorScheme == .dark ? 0.20 : 0.12))
                        )
                        .liquidGlassCapsule(colorScheme: colorScheme)
                }
                .buttonStyle(LiquidGlassPressButtonStyle())
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Content & Empty States

    @ViewBuilder
    private var contentSection: some View {
        let visibleCards = viewModel.filteredCards
        let cardCornerRadius: CGFloat = container.listDensity == .cards ? 26 : 20
        let cardShape = RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)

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
            .padding(.horizontal, 16)

            quickTemplatesSection
                .padding(.horizontal, 16)
        } else if visibleCards.isEmpty {
            filteredEmptyState
                .padding(.horizontal, 16)
        } else {
            ForEach(Array(visibleCards.enumerated()), id: \.element.id) { index, card in
                let cardPalette = card.palette(for: colorScheme)

                HStack(spacing: 10) {
                    SwipeToArchiveRow(
                        isEnabled: !isReordering && draggedHabitID == nil,
                        isOpen: swipeOpenBinding(for: card.id),
                        cornerRadius: cardCornerRadius,
                        accentColor: cardPalette.accent,
                        onFullSwipeThresholdCrossed: { armed in
                            container.haptics.impactRigid(intensity: armed ? 0.85 : 0.45)
                        },
                        onArchive: {
                            Task {
                                await viewModel.archiveHabit(habitID: card.id)
                            }
                        }
                    ) {
                        habitRow(for: card)
                            .contentShape(.contextMenuPreview, cardShape)
                            .contentShape(.dragPreview, cardShape)
                            .contextMenu {
                                cardContextMenu(for: card)
                            }
                            .modifier(
                                HabitCardReorderModifier(
                                    isEnabled: viewModel.canReorderManually,
                                    habitID: card.id,
                                    draggedHabitID: $draggedHabitID,
                                    reduceMotion: reduceMotion,
                                    onReorder: { sourceID, destinationID in
                                        viewModel.reorderInMemory(sourceID: sourceID, destinationID: destinationID)
                                    },
                                    onFinishDrag: {
                                        viewModel.persistManualOrder()
                                    }
                                )
                            )
                    }

                    if isReordering && viewModel.canReorderManually {
                        reorderControlsCapsule(
                            habitID: card.id,
                            canMoveUp: index > 0,
                            canMoveDown: index + 1 < visibleCards.count
                        )
                    }
                }
                .opacity(draggedHabitID == card.id ? 0.55 : 1.0)
                .scaleEffect(draggedHabitID == card.id ? 0.985 : 1.0)
                .padding(.horizontal, 16)
            }
        }
    }

    private func swipeOpenBinding(for habitID: UUID) -> Binding<Bool> {
        Binding(
            get: { swipedHabitID == habitID },
            set: { isOpen in
                if isOpen {
                    swipedHabitID = habitID
                } else if swipedHabitID == habitID {
                    swipedHabitID = nil
                }
            }
        )
    }

    private func reorderControlsCapsule(
        habitID: UUID,
        canMoveUp: Bool,
        canMoveDown: Bool
    ) -> some View {
        VStack(spacing: 2) {
            Button {
                withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.28, dampingFraction: 0.84)) {
                    viewModel.moveHabit(id: habitID, offset: -1)
                }
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(canMoveUp ? surface.warmAccent : surface.secondaryText.opacity(0.35))
                    .frame(width: 34, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canMoveUp)
            .accessibilityLabel("Поднять выше")

            Rectangle()
                .fill(surface.divider)
                .frame(width: 18, height: 1)

            Button {
                withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.28, dampingFraction: 0.84)) {
                    viewModel.moveHabit(id: habitID, offset: 1)
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(canMoveDown ? surface.warmAccent : surface.secondaryText.opacity(0.35))
                    .frame(width: 34, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canMoveDown)
            .accessibilityLabel("Опустить ниже")
        }
        .padding(.vertical, 4)
        .liquidGlassCapsule(colorScheme: colorScheme)
    }

    @ViewBuilder
    private func habitRow(for card: HabitCardPresentation) -> some View {
        switch container.listDensity {
        case .cards:
            HabitCardView(
                card: card,
                onSelectCard: {
                    swipedHabitID = nil
                    activeRouter.openDetail(habitID: card.habit.id)
                },
                onTapDay: { dayKey in
                    swipedHabitID = nil
                    viewModel.tapDay(habitID: card.habit.id, dayKey: dayKey)
                },
                onAdjustTodayCounter: { delta in
                    swipedHabitID = nil
                    viewModel.adjustTodayCounter(habitID: card.habit.id, delta: delta)
                },
                onTapCounterValue: {
                    swipedHabitID = nil
                    localSheet = .counterInput(card)
                }
            )

        case .compact:
            CompactHabitRowView(
                card: card,
                onSelectCard: {
                    swipedHabitID = nil
                    activeRouter.openDetail(habitID: card.habit.id)
                },
                onTapToday: {
                    swipedHabitID = nil
                    viewModel.tapDay(habitID: card.habit.id, dayKey: container.todayDayKey)
                },
                onAdjustTodayCounter: { delta in
                    swipedHabitID = nil
                    viewModel.adjustTodayCounter(habitID: card.habit.id, delta: delta)
                },
                onTapCounterValue: {
                    swipedHabitID = nil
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
                .foregroundStyle(Color.white)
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
                    .foregroundStyle(Color.white.opacity(0.72))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть уведомление")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .fill(Color(red: 0.11, green: 0.10, blue: 0.09).opacity(colorScheme == .dark ? 0.62 : 0.72))
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.44 : 0.18),
                    radius: 14,
                    x: 0,
                    y: 6
                )
        }
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.20 : 0.26), lineWidth: 1)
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

private struct HabitCardReorderModifier: ViewModifier {
    let isEnabled: Bool
    let habitID: UUID
    @Binding var draggedHabitID: UUID?
    let reduceMotion: Bool
    let onReorder: (UUID, UUID) -> Bool
    let onFinishDrag: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .onDrag {
                    draggedHabitID = habitID
                    return HabitDragItemProvider(habitID: habitID) {
                        if draggedHabitID == habitID {
                            draggedHabitID = nil
                        }
                        onFinishDrag()
                    }
                }
                .onDrop(
                    of: [.text],
                    delegate: HabitReorderDropDelegate(
                        targetHabitID: habitID,
                        draggedHabitID: $draggedHabitID,
                        reduceMotion: reduceMotion,
                        onReorder: onReorder,
                        onFinishDrag: onFinishDrag
                    )
                )
        } else {
            content
        }
    }
}

private struct HabitReorderDropDelegate: DropDelegate {
    let targetHabitID: UUID
    @Binding var draggedHabitID: UUID?
    let reduceMotion: Bool
    let onReorder: (UUID, UUID) -> Bool
    let onFinishDrag: () -> Void

    func validateDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            draggedHabitID != nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropEntered(info: DropInfo) {
        MainActor.assumeIsolated {
            guard let sourceID = draggedHabitID, sourceID != targetHabitID else { return }
            withAnimation(AppMotion.spring(reduceMotion: reduceMotion, response: 0.28, dampingFraction: 0.84)) {
                _ = onReorder(sourceID, targetHabitID)
            }
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            draggedHabitID = nil
            onFinishDrag()
            return true
        }
    }
}

private final class DragEndBox: @unchecked Sendable {
    private let block: @MainActor () -> Void

    init(_ block: @escaping @MainActor () -> Void) {
        self.block = block
    }

    func run() {
        Task { @MainActor in
            block()
        }
    }
}

private final class HabitDragItemProvider: NSItemProvider {
    private let endBox: DragEndBox

    init(habitID: UUID, onEnd: @escaping @MainActor () -> Void) {
        self.endBox = DragEndBox(onEnd)
        super.init()
        registerObject(habitID.uuidString as NSString, visibility: .all)
    }

    deinit {
        endBox.run()
    }
}

private struct HabitReorderFallbackDropDelegate: DropDelegate {
    @Binding var draggedHabitID: UUID?
    let onFinishDrag: () -> Void

    func validateDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            draggedHabitID != nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let isActive = MainActor.assumeIsolated { draggedHabitID != nil }
        return DropProposal(operation: isActive ? .move : .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            draggedHabitID = nil
            onFinishDrag()
            return true
        }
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
