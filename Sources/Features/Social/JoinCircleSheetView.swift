import SwiftUI
import UIKit

/// Шторка присоединения к кругу друзей по коду и отправки личного приглашения.
@MainActor
struct JoinCircleSheetView: View {
    let container: AppContainer
    let onJoined: (Habit) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var codeText: String
    @State private var errorMessage: String?
    @State private var isShowingPaywall = false
    @State private var didCopyCode = false

    init(
        container: AppContainer,
        initialCode: String? = nil,
        onJoined: @escaping (Habit) -> Void
    ) {
        self.container = container
        self.onJoined = onJoined
        let resolvedCode = initialCode ?? container.consumePendingInviteCode()
        self._codeText = State(initialValue: resolvedCode?.uppercased() ?? "")
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    private var trimmedCode: String {
        codeText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var personalCode: String {
        container.socialRepository.personalInviteCode()
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                headerBar
                joinByCodeCard
                personalInviteCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .background {
            WarmAmbientBackground(colorScheme: colorScheme)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView(trigger: .sharedCircles, container: container)
        }
        .task(id: didCopyCode) {
            guard didCopyCode else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                didCopyCode = false
            }
        }
    }

    // MARK: - Sections

    private var headerBar: some View {
        HStack {
            Text("Круг друзей")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(surface.primaryText)

            Spacer()

            Button {
                container.haptics.impactLight()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(surface.primaryText)
                    .frame(width: 34, height: 34)
                    .liquidGlassCircle(colorScheme: colorScheme)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть")
        }
    }

    private var joinByCodeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Присоединиться по коду")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(surface.primaryText)

            TextField("Например: HC-7K4M", text: $codeText)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(surface.primaryText)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(surface.secondarySurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(surface.divider, lineWidth: 1)
                        )
                )
                .onChange(of: codeText) { _, _ in
                    if errorMessage != nil {
                        errorMessage = nil
                    }
                }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(Color.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                joinCircle()
            } label: {
                Text("Войти в круг")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        Capsule()
                            .fill(surface.warmAccent)
                    )
            }
            .buttonStyle(.plain)
            .disabled(trimmedCode.isEmpty)
            .opacity(trimmedCode.isEmpty ? 0.55 : 1.0)
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 22, colorScheme: colorScheme)
    }

    private var personalInviteCard: some View {
        let inviteURL = URL(string: HabitCircleInviteParser.makeInviteURL(code: personalCode))

        return VStack(alignment: .leading, spacing: 12) {
            Text("Ваш личный код приглашения")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(surface.primaryText)

            HStack {
                Text(personalCode)
                    .font(.system(.title3, design: .monospaced, weight: .bold))
                    .foregroundStyle(surface.warmAccent)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(surface.warmAccent.opacity(colorScheme == .dark ? 0.14 : 0.10))
            )

            HStack(spacing: 10) {
                Button {
                    copyPersonalCode()
                } label: {
                    Label(
                        didCopyCode ? "Скопировано" : "Скопировать",
                        systemImage: didCopyCode ? "checkmark" : "doc.on.doc"
                    )
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(surface.primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(
                        Capsule()
                            .fill(surface.secondarySurface)
                            .overlay(
                                Capsule()
                                    .stroke(surface.divider, lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)

                if let inviteURL {
                    ShareLink(
                        item: inviteURL,
                        message: Text("Присоединяйся к кругу привычки в HabitCalendar: \(personalCode)")
                    ) {
                        shareButtonLabel
                    }
                    .buttonStyle(.plain)
                } else {
                    ShareLink(item: personalCode) {
                        shareButtonLabel
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 22, colorScheme: colorScheme)
    }

    private var shareButtonLabel: some View {
        Label("Поделиться", systemImage: "square.and.arrow.up")
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
            .foregroundStyle(surface.warmAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(
                Capsule()
                    .fill(surface.warmAccent.opacity(colorScheme == .dark ? 0.18 : 0.12))
            )
    }

    // MARK: - Actions

    private func joinCircle() {
        errorMessage = nil

        let circles = (try? container.socialRepository.fetchCircles()) ?? []
        let joinedCirclesCount = circles.filter { !$0.createdByCurrentUser }.count
        guard ProAccessPolicy.canJoinCircle(
            joinedCirclesCount: joinedCirclesCount,
            isPro: container.subscriptionManager.isPro
        ) else {
            container.haptics.selectionChanged()
            isShowingPaywall = true
            return
        }

        do {
            let joined = try container.socialRepository.joinCircle(
                codeOrURL: trimmedCode,
                today: container.todayDayKey
            )
            let existingHabits = try container.repository.fetchHabits(includeArchived: true)
            let nextSortOrder = (existingHabits.map(\.sortOrder).max() ?? -1) + 1
            var habitTemplate = joined.habitTemplate
            habitTemplate.sortOrder = nextSortOrder

            try container.repository.saveHabit(habitTemplate)
            container.haptics.notifySuccess()
            container.notifyDataChanged()
            onJoined(habitTemplate)
            dismiss()
        } catch let error as SocialCircleError {
            errorMessage = error.errorDescription ?? "Не удалось войти в круг по этому коду."
        } catch {
            errorMessage = "Не удалось присоединиться к кругу: \(error.localizedDescription)"
        }
    }

    private func copyPersonalCode() {
        UIPasteboard.general.string = personalCode
        container.haptics.impactLight()
        withAnimation(.snappy(duration: 0.2)) {
            didCopyCode = true
        }
    }
}

#Preview("Круг друзей") {
    JoinCircleSheetView(container: AppContainer.makePreview(), initialCode: "HC-READ") { _ in }
}
