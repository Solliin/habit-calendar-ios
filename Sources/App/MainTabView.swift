import SwiftUI

/// Основные вкладки нижней панели навигации приложения.
enum AppTab: Hashable, CaseIterable, Identifiable, Sendable {
    case habits
    case stats
    case settings

    var id: Self { self }

    var title: String {
        switch self {
        case .habits:
            return "Привычки"
        case .stats:
            return "Статистика"
        case .settings:
            return "Настройки"
        }
    }

    var systemImage: String {
        switch self {
        case .habits:
            return "checkmark.circle"
        case .stats:
            return "chart.bar.xaxis"
        case .settings:
            return "gearshape"
        }
    }

    var selectedSystemImage: String {
        switch self {
        case .habits:
            return "checkmark.circle.fill"
        case .stats:
            return "chart.bar.xaxis"
        case .settings:
            return "gearshape.fill"
        }
    }
}

/// Корневая оболочка приложения с плавающим Liquid Glass таб-баром и кнопкой создания привычки.
@MainActor
struct MainTabView: View {
    let container: AppContainer

    @State private var selectedTab: AppTab = .habits
    @State private var router = AppRouter()
    @State private var pendingJoinCode: String?
    @State private var dragCenterX: CGFloat?
    @State private var dragAnchorX: CGFloat?
    @State private var scrubbingTab: AppTab?
    @State private var dragStartShowsAddOrb: Bool?
    @State private var isScrubbingTabs = false
    @State private var lastDragX: CGFloat?
    @State private var lensSpeed: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)

        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .habits:
                    HabitsListView(
                        container: container,
                        router: router,
                        showsHeaderAddButton: false,
                        managesRootSheets: false
                    )
                case .stats:
                    StatsView(
                        container: container,
                        onSelectHabit: { id in
                            router.openDetail(habitID: id)
                        }
                    )
                case .settings:
                    SettingsView(container: container, showsDismissButton: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            floatingTabOverlay(surface: surface)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .tint(surface.warmAccent)
        .sheet(item: $router.activeSheet, onDismiss: {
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
                    container.notifyDataChanged()
                }
            case .joinCircle:
                JoinCircleSheetView(
                    container: container,
                    initialCode: pendingJoinCode,
                    onJoined: { _ in
                        pendingJoinCode = nil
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
    }

    // MARK: - Floating Liquid Glass Navigation

    private func floatingTabOverlay(surface: AppSurfacePalette) -> some View {
        let tabs = AppTab.allCases
        let displayedTab = scrubbingTab ?? selectedTab
        let showsAddOrb = isScrubbingTabs
            ? (dragStartShowsAddOrb ?? (selectedTab == .habits))
            : (selectedTab == .habits)
        let shouldAnimate = AppMotion.shouldAnimate(reduceMotion: reduceMotion)

        return HStack(spacing: 10) {
            GeometryReader { proxy in
                let tabCount = max(1, tabs.count)
                let slotWidth = max(1, proxy.size.width / CGFloat(tabCount))
                let selectedIndex = tabs.firstIndex(of: selectedTab) ?? 0
                let restingCenterX = (CGFloat(selectedIndex) + 0.5) * slotWidth
                let minCenterX = slotWidth * 0.5
                let maxCenterX = max(minCenterX, proxy.size.width - slotWidth * 0.5)
                let clampedCenterX = min(max(dragCenterX ?? restingCenterX, minCenterX), maxCenterX)
                let normalizedShift = (clampedCenterX / max(1, proxy.size.width)) * 2 - 1
                let scaleX: CGFloat = (shouldAnimate && isScrubbingTabs) ? (1.04 + 0.06 * lensSpeed) : 1.0
                let scaleY: CGFloat = (shouldAnimate && isScrubbingTabs) ? (1.05 - 0.04 * lensSpeed) : 1.0

                ZStack(alignment: .leading) {
                    LiquidGlassSelectionLens(
                        colorScheme: colorScheme,
                        tint: surface.warmAccent,
                        isLifted: isScrubbingTabs,
                        specularShift: normalizedShift
                    )
                    .frame(width: slotWidth, height: proxy.size.height)
                    .scaleEffect(x: scaleX, y: scaleY)
                    .position(x: clampedCenterX, y: proxy.size.height * 0.5)
                    .animation(
                        AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.16),
                        value: isScrubbingTabs
                    )

                    HStack(spacing: 0) {
                        ForEach(tabs) { tab in
                            tabSlotLabel(
                                for: tab,
                                isHighlighted: displayedTab == tab,
                                surface: surface
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            if abs(value.translation.width) > 5 {
                                let startIndex = min(tabCount - 1, max(0, Int(value.startLocation.x / slotWidth)))
                                let startedOnSelected = startIndex == selectedIndex

                                if !isScrubbingTabs {
                                    isScrubbingTabs = true
                                    dragStartShowsAddOrb = (selectedTab == .habits)
                                    scrubbingTab = selectedTab
                                    let initialAnchor = startedOnSelected ? restingCenterX : value.startLocation.x
                                    dragAnchorX = initialAnchor
                                    lastDragX = initialAnchor
                                }

                                let rawCenter = startedOnSelected
                                    ? ((dragAnchorX ?? restingCenterX) + value.translation.width)
                                    : value.location.x
                                let clampedCenter = min(max(rawCenter, minCenterX), maxCenterX)

                                let delta = abs(clampedCenter - (lastDragX ?? clampedCenter))
                                let instantSpeed = min(1.0, delta / 14.0)
                                lensSpeed = lensSpeed * 0.6 + instantSpeed * 0.4
                                lastDragX = clampedCenter

                                if startedOnSelected || dragCenterX != nil {
                                    dragCenterX = clampedCenter
                                } else {
                                    withAnimation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.12)) {
                                        dragCenterX = clampedCenter
                                    }
                                }

                                let currentDisplayed = scrubbingTab ?? selectedTab
                                let currentIndex = tabs.firstIndex(of: currentDisplayed) ?? selectedIndex
                                let deadband = slotWidth * 0.10
                                var nextIndex = currentIndex

                                if clampedCenter > CGFloat(currentIndex + 1) * slotWidth + deadband {
                                    nextIndex = min(tabCount - 1, Int(clampedCenter / slotWidth))
                                } else if clampedCenter < CGFloat(currentIndex) * slotWidth - deadband {
                                    nextIndex = max(0, min(tabCount - 1, Int(clampedCenter / slotWidth)))
                                }

                                if nextIndex != currentIndex {
                                    scrubbingTab = tabs[nextIndex]
                                    container.haptics.selectionChanged()
                                }
                            }
                        }
                        .onEnded { value in
                            let targetIndex: Int
                            if isScrubbingTabs {
                                let clampedCenter = min(max(dragCenterX ?? restingCenterX, minCenterX), maxCenterX)
                                targetIndex = min(tabCount - 1, max(0, Int(clampedCenter / slotWidth)))
                            } else {
                                targetIndex = min(tabCount - 1, max(0, Int(value.location.x / slotWidth)))
                            }

                            let targetTab = tabs[targetIndex]
                            let currentDisplayed = scrubbingTab ?? selectedTab
                            if targetTab != currentDisplayed {
                                container.haptics.selectionChanged()
                            }

                            withAnimation(
                                AppMotion.spring(
                                    reduceMotion: reduceMotion,
                                    response: 0.34,
                                    dampingFraction: 0.78
                                )
                            ) {
                                selectedTab = targetTab
                                dragCenterX = nil
                                dragAnchorX = nil
                                scrubbingTab = nil
                                dragStartShowsAddOrb = nil
                                isScrubbingTabs = false
                                lastDragX = nil
                                lensSpeed = 0
                            }
                        }
                )
            }
            .frame(height: 48)
            .padding(4)
            .liquidGlassCapsule(colorScheme: colorScheme)

            if showsAddOrb {
                addHabitOrbButton(surface: surface)
                    .transition(
                        shouldAnimate
                            ? .scale(scale: 0.85).combined(with: .opacity)
                            : .opacity
                    )
            }
        }
        .animation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.22), value: showsAddOrb)
    }

    private func tabSlotLabel(
        for tab: AppTab,
        isHighlighted: Bool,
        surface: AppSurfacePalette
    ) -> some View {
        let isSelected = selectedTab == tab

        return VStack(spacing: 3) {
            Image(systemName: isHighlighted ? tab.selectedSystemImage : tab.systemImage)
                .font(.system(size: 16, weight: .semibold))
                .scaleEffect(isHighlighted ? 1.06 : 1.0)

            Text(tab.title)
                .font(.system(size: 10, weight: isHighlighted ? .bold : .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .foregroundStyle(isHighlighted ? surface.warmAccent : surface.secondaryText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .animation(AppMotion.fastFade(reduceMotion: reduceMotion), value: isHighlighted)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            selectTab(tab)
        }
    }

    private func selectTab(_ tab: AppTab) {
        guard selectedTab != tab else { return }
        container.haptics.selectionChanged()
        withAnimation(
            AppMotion.spring(
                reduceMotion: reduceMotion,
                response: 0.34,
                dampingFraction: 0.78
            )
        ) {
            selectedTab = tab
            dragCenterX = nil
            dragAnchorX = nil
            scrubbingTab = nil
            dragStartShowsAddOrb = nil
            isScrubbingTabs = false
            lastDragX = nil
            lensSpeed = 0
        }
    }

    private func addHabitOrbButton(surface: AppSurfacePalette) -> some View {
        Button {
            handleAddHabitTap()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(surface.warmAccent)
                .frame(width: 54, height: 54)
                .liquidGlassCircle(colorScheme: colorScheme)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidGlassPressButtonStyle())
        .accessibilityLabel("Добавить привычку")
    }

    // MARK: - Actions

    private func handleAddHabitTap() {
        container.haptics.impactLight()
        let activeCount = (try? container.repository.fetchHabits(includeArchived: false).count) ?? 0
        if ProAccessPolicy.canCreateHabit(
            activeCount: activeCount,
            isPro: container.subscriptionManager.isPro
        ) {
            router.openCreateHabit()
        } else {
            router.openPaywall(.habitLimit)
        }
    }

    private func handlePendingDeepLinkIfNeeded() {
        guard let habitID = container.consumePendingDeepLinkHabitID() else { return }
        selectedTab = .habits
        router.openDetail(habitID: habitID)
    }

    private func handlePendingInviteCodeIfNeeded() {
        guard let code = container.consumePendingInviteCode() else { return }
        pendingJoinCode = code
        selectedTab = .habits
        router.openJoinCircle()
    }
}

#Preview("Светлая тема") {
    MainTabView(container: AppContainer.makePreview())
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    MainTabView(container: AppContainer.makePreview())
        .preferredColorScheme(.dark)
}
