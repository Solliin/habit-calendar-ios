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
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(AppTab.allCases) { tab in
                    tabButton(for: tab, surface: surface)
                }
            }
            .padding(5)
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

    private func tabButton(for tab: AppTab, surface: AppSurfacePalette) -> some View {
        let isSelected = selectedTab == tab

        return Button {
            if selectedTab != tab {
                container.haptics.selectionChanged()
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: isSelected ? tab.selectedSystemImage : tab.systemImage)
                    .font(.system(size: 16, weight: .semibold))

                Text(tab.title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .foregroundStyle(isSelected ? surface.warmAccent : surface.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .background {
                if isSelected {
                    Capsule()
                        .fill(surface.warmAccent.opacity(colorScheme == .dark ? 0.22 : 0.14))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func addHabitOrbButton(surface: AppSurfacePalette) -> some View {
        Button {
            handleAddHabitTap()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(surface.warmAccent)
                .frame(width: 52, height: 52)
                .liquidGlassCircle(colorScheme: colorScheme)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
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
