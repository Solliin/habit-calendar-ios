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
    @State private var dragX: CGFloat?
    @State private var isScrubbingTabs = false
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

        return HStack(spacing: 10) {
            GeometryReader { proxy in
                let tabCount = max(1, tabs.count)
                let slotWidth = max(1, proxy.size.width / CGFloat(tabCount))
                let selectedIndex = tabs.firstIndex(of: selectedTab) ?? 0
                let restingCenterX = (CGFloat(selectedIndex) + 0.5) * slotWidth
                let rawCenterX = dragX ?? restingCenterX
                let clampedCenterX = min(
                    max(rawCenterX, slotWidth * 0.5),
                    max(slotWidth * 0.5, proxy.size.width - slotWidth * 0.5)
                )

                ZStack(alignment: .leading) {
                    LiquidGlassSelectionLens(
                        colorScheme: colorScheme,
                        tint: surface.warmAccent,
                        isLifted: isScrubbingTabs
                    )
                    .frame(width: slotWidth, height: proxy.size.height)
                    .scaleEffect(x: isScrubbingTabs ? 1.05 : 1.0, y: isScrubbingTabs ? 1.07 : 1.0)
                    .position(x: clampedCenterX, y: proxy.size.height * 0.5)
                    .animation(
                        AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.16),
                        value: isScrubbingTabs
                    )

                    HStack(spacing: 0) {
                        ForEach(tabs) { tab in
                            tabSlotLabel(for: tab, surface: surface)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            let hoveredIndex = min(
                                tabCount - 1,
                                max(0, Int(value.location.x / slotWidth))
                            )
                            let hoveredTab = tabs[hoveredIndex]

                            if abs(value.translation.width) > 6 {
                                if !isScrubbingTabs {
                                    isScrubbingTabs = true
                                }
                                dragX = value.location.x
                                if hoveredTab != selectedTab {
                                    container.haptics.selectionChanged()
                                    selectedTab = hoveredTab
                                }
                            }
                        }
                        .onEnded { value in
                            let targetIndex = min(
                                tabCount - 1,
                                max(0, Int(value.location.x / slotWidth))
                            )
                            let targetTab = tabs[targetIndex]
                            if targetTab != selectedTab {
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
                                dragX = nil
                                isScrubbingTabs = false
                            }
                        }
                )
            }
            .frame(height: 48)
            .padding(4)
            .liquidGlassCapsule(colorScheme: colorScheme)

            if selectedTab == .habits {
                addHabitOrbButton(surface: surface)
                    .transition(
                        AppMotion.shouldAnimate(reduceMotion: reduceMotion)
                            ? .scale(scale: 0.85).combined(with: .opacity)
                            : .opacity
                    )
            }
        }
        .animation(AppMotion.snappy(reduceMotion: reduceMotion, duration: 0.22), value: selectedTab)
    }

    private func tabSlotLabel(for tab: AppTab, surface: AppSurfacePalette) -> some View {
        let isSelected = selectedTab == tab

        return VStack(spacing: 3) {
            Image(systemName: isSelected ? tab.selectedSystemImage : tab.systemImage)
                .font(.system(size: 16, weight: .semibold))
                .scaleEffect(isSelected ? 1.06 : 1.0)

            Text(tab.title)
                .font(.system(size: 10, weight: isSelected ? .bold : .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .foregroundStyle(isSelected ? surface.warmAccent : surface.secondaryText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .animation(AppMotion.fastFade(reduceMotion: reduceMotion), value: isSelected)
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
            dragX = nil
            isScrubbingTabs = false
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
