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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)

        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                HabitsListView(container: container, router: router, showsHeaderAddButton: false)
                    .tag(AppTab.habits)
                    .toolbar(.hidden, for: .tabBar)

                StatsView(
                    container: container,
                    onSelectHabit: { id in
                        selectedTab = .habits
                        router.openDetail(habitID: id)
                    }
                )
                .tag(AppTab.stats)
                .toolbar(.hidden, for: .tabBar)

                SettingsView(container: container, showsDismissButton: false)
                    .tag(AppTab.settings)
                    .toolbar(.hidden, for: .tabBar)
            }

            floatingTabOverlay(surface: surface)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .tint(surface.warmAccent)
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
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.24), value: selectedTab)
    }

    private func tabButton(for tab: AppTab, surface: AppSurfacePalette) -> some View {
        let isSelected = selectedTab == tab

        return Button {
            if selectedTab != tab {
                container.haptics.selectionChanged()
                withAnimation(.snappy(duration: 0.24)) {
                    selectedTab = tab
                }
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: isSelected ? tab.selectedSystemImage : tab.systemImage)
                    .font(.system(size: 16, weight: .semibold))

                Text(tab.title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? surface.warmAccent : surface.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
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
        guard container.pendingInviteCode != nil else { return }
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
