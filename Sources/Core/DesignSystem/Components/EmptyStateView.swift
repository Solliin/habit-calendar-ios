import SwiftUI

/// Универсальное пустое состояние для списка привычек, статистики, поиска и архива.
struct EmptyStateView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .title2) private var iconBadgeSize: CGFloat = 68

    let title: String
    let subtitle: String
    let systemImage: String
    let primaryButtonTitle: String?
    let onPrimaryAction: (() -> Void)?

    init(
        title: String,
        subtitle: String,
        systemImage: String,
        primaryButtonTitle: String? = nil,
        onPrimaryAction: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.primaryButtonTitle = primaryButtonTitle
        self.onPrimaryAction = onPrimaryAction
    }

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)
        let badgeSize = min(iconBadgeSize, 96)

        VStack(spacing: 16) {
            Image(systemName: systemImage)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .foregroundStyle(surface.warmAccent)
                .frame(width: badgeSize, height: badgeSize)
                .background(
                    Circle()
                        .fill(surface.secondarySurface)
                        .overlay(
                            Circle()
                                .stroke(surface.divider, lineWidth: 1)
                        )
                )
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(title)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Text(subtitle)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(surface.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let primaryButtonTitle,
               !primaryButtonTitle.isEmpty,
               let onPrimaryAction {
                Button(action: onPrimaryAction) {
                    Text(primaryButtonTitle)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(
                            Capsule()
                                .fill(surface.warmAccent)
                        )
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
    }
}

private struct EmptyStatePreviewGallery: View {
    @Environment(\.colorScheme) private var colorScheme
    let showsAction: Bool

    var body: some View {
        let surface = AppSurfacePalette.resolve(colorScheme: colorScheme)

        EmptyStateView(
            title: showsAction ? "Пока нет привычек" : "Ничего не найдено",
            subtitle: showsAction
                ? "Добавьте первую привычку, чтобы отслеживать прогресс каждый день."
                : "Попробуйте изменить поисковый запрос.",
            systemImage: showsAction ? "calendar.badge.plus" : "magnifyingglass",
            primaryButtonTitle: showsAction ? "Создать привычку" : nil,
            onPrimaryAction: showsAction ? {} : nil
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(surface.canvas)
    }
}

#Preview("Светлая тема") {
    EmptyStatePreviewGallery(showsAction: true)
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    EmptyStatePreviewGallery(showsAction: true)
        .preferredColorScheme(.dark)
}

#Preview("Без кнопки") {
    EmptyStatePreviewGallery(showsAction: false)
        .preferredColorScheme(.light)
}
