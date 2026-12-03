import SwiftUI

/// Экран подписки HabitCalendar Pro с тёплой эстетикой Liquid Glass.
@MainActor
struct PaywallView: View {
    let trigger: ProPaywallTrigger
    let container: AppContainer
    let onUnlocked: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedPlan: SubscriptionPlanKind = .yearly
    @State private var isRestoring = false

    init(
        trigger: ProPaywallTrigger,
        container: AppContainer,
        onUnlocked: (() -> Void)? = nil
    ) {
        self.trigger = trigger
        self.container = container
        self.onUnlocked = onUnlocked
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    private var isBusy: Bool {
        container.subscriptionManager.isPurchasing || isRestoring
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 22) {
                topBar
                heroSection
                benefitsSection
                plansSection

                if let errorMessage = container.subscriptionManager.errorMessage {
                    errorBanner(errorMessage)
                }

                actionsSection
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .background {
            WarmAmbientBackground(colorScheme: colorScheme)
        }
        .onAppear {
            container.subscriptionManager.errorMessage = nil
        }
    }

    // MARK: - Sections

    private var topBar: some View {
        HStack {
            Spacer()

            Button {
                container.haptics.impactLight()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(surface.primaryText)
                    .frame(width: 40, height: 40)
                    .liquidGlassCircle(colorScheme: colorScheme)
                    .contentShape(Circle())
            }
            .buttonStyle(LiquidGlassPressButtonStyle())
            .accessibilityLabel("Закрыть")
        }
    }

    private var heroSection: some View {
        let emblemGradient = LinearGradient(
            colors: colorScheme == .dark
                ? [Color(red: 0.95, green: 0.72, blue: 0.34), Color(red: 0.80, green: 0.50, blue: 0.14)]
                : [Color(red: 0.96, green: 0.71, blue: 0.25), Color(red: 0.85, green: 0.52, blue: 0.11)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        return VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(emblemGradient)
                    .frame(width: 72, height: 72)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.32 : 0.65), lineWidth: 1)
                    )
                    .shadow(
                        color: surface.warmAccent.opacity(colorScheme == .dark ? 0.40 : 0.45),
                        radius: 20,
                        x: 0,
                        y: 10
                    )

                Image(systemName: "checkmark")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 6) {
                Text("Привычки Pro")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(surface.primaryText)
                    .multilineTextAlignment(.center)

                Text(trigger.subtitle)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
    }

    private var benefitsSection: some View {
        VStack(spacing: 10) {
            benefitRow(
                icon: .text("∞"),
                title: "Безлимит привычек",
                subtitle: "Снимает ограничение в 4 активные привычки"
            )
            benefitRow(
                icon: .systemImage("person.2.fill"),
                title: "Круги и сторис друзей",
                subtitle: "Идите в одном ритме и поддерживайте друг друга"
            )
            benefitRow(
                icon: .systemImage("sparkles"),
                title: "ИИ-аналитика",
                subtitle: "Связи привычек, риск срыва и разбор недели"
            )
        }
    }

    private enum BenefitIcon {
        case text(String)
        case systemImage(String)
    }

    private func benefitRow(
        icon: BenefitIcon,
        title: String,
        subtitle: String
    ) -> some View {
        HStack(spacing: 14) {
            Group {
                switch icon {
                case .text(let symbol):
                    Text(symbol)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                case .systemImage(let name):
                    Image(systemName: name)
                        .font(.system(size: 16, weight: .semibold))
                }
            }
            .foregroundStyle(surface.warmAccent)
            .frame(width: 40, height: 40)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(surface.warmAccent.opacity(colorScheme == .dark ? 0.18 : 0.12))
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(surface.primaryText)

                Text(subtitle)
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .liquidGlassCard(cornerRadius: 22, colorScheme: colorScheme)
    }

    private var plansSection: some View {
        HStack(spacing: 12) {
            ForEach(SubscriptionPlanKind.allCases) { plan in
                planCard(for: plan)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func planCard(for plan: SubscriptionPlanKind) -> some View {
        let isSelected = selectedPlan == plan
        let price = container.subscriptionManager.displayPrice(for: plan)

        return Button {
            container.haptics.selectionChanged()
            withAnimation(.snappy(duration: 0.2)) {
                selectedPlan = plan
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 6) {
                    Text(plan.title)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(surface.primaryText)

                    Spacer(minLength: 4)

                    if let badge = plan.badge {
                        Text(badge)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(surface.warmAccent)
                            )
                    }
                }

                Text(price)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(surface.primaryText)
                    .monospacedDigit()

                Text(plan.subtitle)
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(isSelected ? surface.warmAccent : surface.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .liquidGlassCard(
                cornerRadius: 22,
                tint: isSelected
                    ? surface.warmAccent.opacity(colorScheme == .dark ? 0.14 : 0.08)
                    : nil,
                colorScheme: colorScheme
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(
                        isSelected ? surface.warmAccent : Color.clear,
                        lineWidth: 2
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.red)

            Text(message)
                .font(.system(.caption, design: .rounded, weight: .medium))
                .foregroundStyle(surface.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassCard(
            cornerRadius: 16,
            tint: Color.red.opacity(colorScheme == .dark ? 0.18 : 0.10),
            colorScheme: colorScheme
        )
    }

    private var primaryButtonTitle: String {
        switch selectedPlan {
        case .yearly:
            return "Попробовать 7 дней бесплатно"
        case .monthly:
            return "Оформить Pro за \(container.subscriptionManager.displayPrice(for: .monthly))"
        }
    }

    private var actionsSection: some View {
        VStack(spacing: 12) {
            Button {
                purchaseSelectedPlan()
            } label: {
                HStack(spacing: 10) {
                    if container.subscriptionManager.isPurchasing {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text(primaryButtonTitle)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    surface.warmAccent,
                                    surface.warmAccent.opacity(0.86)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(
                            color: surface.warmAccent.opacity(colorScheme == .dark ? 0.35 : 0.32),
                            radius: 14,
                            x: 0,
                            y: 6
                        )
                )
            }
            .buttonStyle(.plain)
            .disabled(isBusy)

            Button {
                restorePurchases()
            } label: {
                HStack(spacing: 6) {
                    if isRestoring {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text("Восстановить покупки")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                }
                .foregroundStyle(surface.secondaryText)
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
        }
        .padding(.top, 4)
    }

    // MARK: - Actions

    private func purchaseSelectedPlan() {
        container.haptics.impactLight()
        Task {
            if await container.subscriptionManager.purchase(selectedPlan) {
                container.haptics.notifySuccess()
                container.notifyDataChanged()
                onUnlocked?()
                dismiss()
            }
        }
    }

    private func restorePurchases() {
        container.haptics.impactLight()
        isRestoring = true
        Task {
            defer { isRestoring = false }
            if await container.subscriptionManager.restorePurchases() {
                container.haptics.notifySuccess()
                container.notifyDataChanged()
                onUnlocked?()
                dismiss()
            }
        }
    }
}

#Preview("Светлая тема") {
    PaywallView(trigger: .habitLimit, container: AppContainer.makePreview())
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    PaywallView(trigger: .aiInsights, container: AppContainer.makePreview())
        .preferredColorScheme(.dark)
}
