import SwiftUI

/// Детальный модальный экран еженедельного ИИ-разбора привычек в стиле Warm Liquid Glass.
@MainActor
struct AIInsightsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let report: AIWeeklyReport
    let isRefreshing: Bool
    let onRefresh: () async -> Void

    init(
        report: AIWeeklyReport,
        isRefreshing: Bool,
        onRefresh: @escaping () async -> Void
    ) {
        self.report = report
        self.isRefreshing = isRefreshing
        self.onRefresh = onRefresh
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    var body: some View {
        ZStack {
            WarmAmbientBackground(colorScheme: colorScheme)

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        heroCard

                        if !report.correlations.isEmpty {
                            correlationsCard
                        }

                        if let risk = report.slipRisk {
                            slipRiskCard(risk)
                        }

                        actionTipCard

                        footerCaption
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                }
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            Text("✨ ИИ-разбор недели")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(surface.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 8)

            Button {
                Task {
                    await onRefresh()
                }
            } label: {
                Group {
                    if isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                            .tint(surface.warmAccent)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(surface.primaryText)
                    }
                }
                .frame(width: 38, height: 38)
                .liquidGlassCircle(colorScheme: colorScheme)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(isRefreshing)
            .accessibilityLabel("Обновить разбор")

            Button {
                dismiss()
            } label: {
                Text("✕")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(surface.primaryText)
                    .frame(width: 38, height: 38)
                    .liquidGlassCircle(colorScheme: colorScheme)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть")
        }
    }

    // MARK: - Hero Card

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("\(report.rhythmScore)/100 · Индекс ритма")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(surface.warmAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(surface.warmAccent.opacity(colorScheme == .dark ? 0.20 : 0.14))
                            .overlay(
                                Capsule()
                                    .stroke(surface.warmAccent.opacity(0.28), lineWidth: 1)
                            )
                    )

                Spacer(minLength: 8)
            }

            Text(report.headline)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(surface.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            Text(report.summaryText)
                .font(.system(.subheadline, design: .rounded, weight: .regular))
                .foregroundStyle(surface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(3)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aiIridescentGlassCard(cornerRadius: 26, colorScheme: colorScheme)
    }

    // MARK: - Correlations Card

    private var correlationsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Связи между привычками")
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .foregroundStyle(surface.primaryText)

            VStack(spacing: 0) {
                ForEach(Array(report.correlations.enumerated()), id: \.element.id) { index, correlation in
                    correlationRow(correlation)

                    if index < report.correlations.count - 1 {
                        Rectangle()
                            .fill(surface.divider)
                            .frame(height: 1)
                            .padding(.vertical, 10)
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    private func correlationRow(_ correlation: HabitCorrelation) -> some View {
        let triggerEmoji = normalizedEmoji(correlation.triggerEmoji, fallback: "✨")
        let targetEmoji = normalizedEmoji(correlation.targetEmoji, fallback: "🎯")

        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(triggerEmoji) \(correlation.triggerTitle) → \(targetEmoji) \(correlation.targetTitle)")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Text("\(correlation.withTriggerPercent)% вместо \(correlation.withoutTriggerPercent)%")
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(surface.secondaryText)
            }

            Spacer(minLength: 8)

            Text("×\(String(format: "%.1f", correlation.multiplier))")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(surface.warmAccent)
                )
        }
    }

    // MARK: - Slip Risk Card

    private func slipRiskCard(_ risk: SlipRiskAlert) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)

                Text(risk.badgeText)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(.orange)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(Color.orange.opacity(colorScheme == .dark ? 0.20 : 0.14))
                    .overlay(
                        Capsule()
                            .stroke(Color.orange.opacity(0.28), lineWidth: 1)
                    )
            )

            Text(risk.explanation)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(surface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(3)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    // MARK: - Action Tip Card

    private var actionTipCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(surface.warmAccent)
                    .accessibilityHidden(true)

                Text("Совет на неделю")
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
            }

            Text(report.actionTip)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(surface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(3)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    // MARK: - Footer

    private var footerCaption: some View {
        Text(report.isCloudGenerated ? "Персональный облачный ИИ-анализ" : "Локальный анализ паттернов на устройстве")
            .font(.system(.caption2, design: .rounded, weight: .medium))
            .foregroundStyle(surface.secondaryText)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 4)
    }

    private func normalizedEmoji(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}

@MainActor
private func makeAIInsightsPreviewReport() -> AIWeeklyReport {
    AIWeeklyReport(
        generatedAt: Date(),
        rhythmScore: 84,
        headline: "Хороший темп — ключевые опоры работают",
        summaryText: "Ваш индекс ритма — 84 из 100 (за 7 дней: 88%, за 30 дней: 81%). В дни с Зарядка привычка «Чтение» выполняется в 2.3× чаще.",
        correlations: [
            HabitCorrelation(
                triggerTitle: "Зарядка",
                triggerEmoji: "💪",
                targetTitle: "Чтение",
                targetEmoji: "📖",
                multiplier: 2.3,
                withTriggerPercent: 86,
                withoutTriggerPercent: 37
            ),
            HabitCorrelation(
                triggerTitle: "Вода утром",
                triggerEmoji: "💧",
                targetTitle: "Медитация",
                targetEmoji: "🧘",
                multiplier: 1.7,
                withTriggerPercent: 78,
                withoutTriggerPercent: 45
            )
        ],
        slipRisk: SlipRiskAlert(
            weekday: .friday,
            completionPercent: 58,
            badgeText: "Пт · риск срыва",
            explanation: "По статистике в Пт выполнение снижается до 58%."
        ),
        actionTip: "В Пт заранее упростите цель до 5 минут и привяжите её к утреннему триггеру, чтобы не терять серию.",
        isCloudGenerated: false
    )
}

#Preview("Светлая тема") {
    AIInsightsSheetView(
        report: makeAIInsightsPreviewReport(),
        isRefreshing: false,
        onRefresh: {}
    )
    .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    AIInsightsSheetView(
        report: makeAIInsightsPreviewReport(),
        isRefreshing: true,
        onRefresh: {}
    )
    .preferredColorScheme(.dark)
}
