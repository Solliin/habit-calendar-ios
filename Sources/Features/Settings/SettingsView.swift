import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Экран настроек приложения: Pro-подписка, оформление, уведомления, архив, круги и резервные копии.
@MainActor
struct SettingsView: View {
    private enum SettingsSheet: Identifiable {
        case paywall(ProPaywallTrigger)
        case joinCircle

        var id: String {
            switch self {
            case .paywall(let trigger):
                return "paywall-\(trigger.id)"
            case .joinCircle:
                return "join-circle"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    @State private var viewModel: SettingsViewModel
    @State private var isConfirmingResetAll = false
    @State private var activeSheet: SettingsSheet?
    private let showsDismissButton: Bool

    init(container: AppContainer, showsDismissButton: Bool = false) {
        self.showsDismissButton = showsDismissButton
        _viewModel = State(initialValue: SettingsViewModel(container: container))
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if !showsDismissButton {
                        Text("Настройки")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(surface.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    storageFallbackCard
                    proSubscriptionCard
                    appearanceCard
                    habitsAndSocialCard
                    dataCard
                    footerSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, showsDismissButton ? 28 : 106)
            }
            .background {
                WarmAmbientBackground(colorScheme: colorScheme)
            }
            .overlay(alignment: .bottom) {
                if let toast = viewModel.inlineToastMessage {
                    toastBanner(toast)
                        .padding(.horizontal, 20)
                        .padding(.bottom, showsDismissButton ? 20 : 98)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.24), value: viewModel.inlineToastMessage)
            .tint(surface.warmAccent)
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(showsDismissButton ? .visible : .hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                if showsDismissButton {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") {
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .fileExporter(
                isPresented: $viewModel.isShowingExporter,
                document: viewModel.exportDocument,
                contentType: .json,
                defaultFilename: viewModel.defaultExportFilename
            ) { result in
                viewModel.handleExportResult(result)
            }
            .confirmationDialog(
                "Удалить все данные?",
                isPresented: $isConfirmingResetAll,
                titleVisibility: .visible
            ) {
                Button("Удалить всё", role: .destructive) {
                    Task {
                        await viewModel.resetAllData()
                    }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Все привычки, история отметок и запланированные напоминания будут удалены без возможности восстановления.")
            }
        }
        .fileImporter(
            isPresented: $viewModel.isShowingImporter,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                Task {
                    await viewModel.prepareImport(from: url)
                }
            case .failure(let error):
                viewModel.handleImportError(error)
            }
        }
        .confirmationDialog(
            "Восстановить резервную копию?",
            isPresented: $viewModel.isShowingImportConfirmation,
            titleVisibility: .visible,
            presenting: viewModel.pendingImport
        ) { _ in
            Button("Заменить данные", role: .destructive) {
                Task {
                    await viewModel.confirmPendingImport()
                }
            }
            Button("Отмена", role: .cancel) {
                viewModel.cancelPendingImport()
            }
        } message: { pending in
            Text("Будет восстановлено привычек: \(pending.habitsCount), отметок: \(pending.entriesCount). Все текущие данные будут заменены.")
        }
        .alert(
            viewModel.statusAlertTitle ?? "",
            isPresented: Binding(
                get: { viewModel.statusAlertTitle != nil },
                set: { isPresented in
                    if !isPresented {
                        viewModel.clearStatusAlert()
                    }
                }
            )
        ) {
            Button("ОК", role: .cancel) {
                viewModel.clearStatusAlert()
            }
        } message: {
            if let message = viewModel.statusAlertMessage {
                Text(message)
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .paywall(let trigger):
                PaywallView(trigger: trigger, container: viewModel.container)
            case .joinCircle:
                JoinCircleSheetView(container: viewModel.container, onJoined: { _ in })
            }
        }
        .task(id: viewModel.container.dataRevision) {
            await viewModel.syncIfNeeded()
        }
        .task(id: viewModel.inlineToastMessage) {
            guard viewModel.inlineToastMessage != nil else { return }
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled {
                viewModel.clearInlineToast()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task {
                await viewModel.refreshNotificationStatus()
            }
        }
    }

    // MARK: - Cards

    @ViewBuilder
    private var storageFallbackCard: some View {
        if viewModel.container.isUsingInMemoryFallback {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Временное хранилище")
                        .font(.system(.headline, design: .rounded, weight: .semibold))
                        .foregroundStyle(surface.primaryText)

                    Text(
                        viewModel.container.storageFallbackMessage
                            ?? "Не удалось открыть локальную базу данных. Изменения могут не сохраниться после перезапуска приложения."
                    )
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(surface.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
        }
    }

    private var proSubscriptionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if viewModel.isPro {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Привычки Pro активна")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(surface.primaryText)

                        Text(viewModel.activePlanTitle)
                            .font(.system(.subheadline, design: .rounded, weight: .medium))
                            .foregroundStyle(surface.secondaryText)
                    }

                    Spacer(minLength: 8)

                    Text("PRO")
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(surface.warmAccent)
                        )
                }

                Rectangle()
                    .fill(surface.divider)
                    .frame(height: 1)

                Button {
                    viewModel.copyPersonalInviteCode()
                } label: {
                    HStack(spacing: 8) {
                        Text("Твой код для друзей: \(viewModel.personalInviteCode) ↗")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(surface.warmAccent)

                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    viewModel.container.haptics.selectionChanged()
                    activeSheet = .paywall(.settingsBanner)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Открыть Привычки Pro")
                                .font(.system(.headline, design: .rounded, weight: .bold))
                                .foregroundStyle(surface.primaryText)

                            Text("Безлимит, круги друзей и ИИ-разбор")
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(surface.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        Text("7 дн.")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(surface.warmAccent)
                            )
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Rectangle()
                .fill(surface.divider)
                .frame(height: 1)

            Toggle(isOn: $viewModel.debugOverridePro) {
                Text("Режим тестирования Pro (Free ↔ Pro)")
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)
            }
            .tint(surface.warmAccent)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aiIridescentGlassCard(cornerRadius: 26, colorScheme: colorScheme)
    }

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Оформление")

            VStack(alignment: .leading, spacing: 8) {
                Text("Тема")
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)

                glassSegmentedControl(
                    options: AppAppearanceMode.allCases,
                    selected: viewModel.appearanceMode,
                    titleForOption: \.title,
                    onSelect: { mode in
                        withAnimation(.snappy(duration: 0.22)) {
                            viewModel.appearanceMode = mode
                        }
                    }
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Вид списка")
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(surface.secondaryText)

                glassSegmentedControl(
                    options: HabitListDensity.allCases,
                    selected: viewModel.listDensity,
                    titleForOption: \.title,
                    onSelect: { density in
                        withAnimation(.snappy(duration: 0.22)) {
                            viewModel.listDensity = density
                        }
                    }
                )
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    private var habitsAndSocialCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Привычки и друзья")

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    rowIcon(notificationStatusIcon, color: notificationStatusColor)

                    Text("Уведомления")
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(surface.primaryText)

                    Spacer(minLength: 8)

                    Text(notificationStatusTitle)
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(notificationStatusColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(notificationStatusColor.opacity(colorScheme == .dark ? 0.18 : 0.12))
                        )
                }
                .padding(.vertical, 8)

                if viewModel.notificationStatus == .notDetermined {
                    rowDivider
                    actionRow(
                        title: "Разрешить уведомления",
                        systemImage: "bell.badge",
                        tint: surface.warmAccent
                    ) {
                        Task {
                            await viewModel.requestNotifications()
                        }
                    }
                } else if viewModel.notificationStatus == .denied {
                    rowDivider
                    actionRow(
                        title: "Открыть настройки iOS",
                        systemImage: "gear",
                        tint: surface.warmAccent
                    ) {
                        openSystemSettings()
                    }
                }

                rowDivider

                NavigationLink {
                    ArchivedHabitsView(viewModel: viewModel)
                } label: {
                    HStack(spacing: 12) {
                        rowIcon("archivebox", color: surface.warmAccent)

                        Text("Архив")
                            .font(.system(.subheadline, design: .rounded, weight: .medium))
                            .foregroundStyle(surface.primaryText)

                        Spacer(minLength: 8)

                        Text("\(viewModel.archivedCount)")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(surface.secondaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(surface.secondarySurface)
                            )

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(surface.secondaryText.opacity(0.65))
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                rowDivider

                actionRow(
                    title: "Войти в круг друга по коду",
                    systemImage: "person.2.badge.plus",
                    tint: surface.warmAccent
                ) {
                    viewModel.container.haptics.selectionChanged()
                    activeSheet = .joinCircle
                }

                rowDivider

                actionRow(
                    title: "Добавить базовые шаблоны",
                    systemImage: "sparkles",
                    tint: surface.warmAccent
                ) {
                    Task {
                        await viewModel.addStarterTemplates()
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Данные")

            VStack(spacing: 0) {
                actionRow(
                    title: "Экспорт в JSON",
                    systemImage: "square.and.arrow.up",
                    tint: surface.warmAccent
                ) {
                    viewModel.prepareExport()
                }

                rowDivider

                actionRow(
                    title: "Импорт из JSON",
                    systemImage: "square.and.arrow.down",
                    tint: surface.warmAccent
                ) {
                    viewModel.isShowingImporter = true
                }

                rowDivider

                actionRow(
                    title: "Удалить все данные",
                    systemImage: "trash",
                    tint: .red
                ) {
                    isConfirmingResetAll = true
                }
            }

            Text("Экспорт сохраняет все привычки и отметки. Импорт заменяет текущие данные содержимым выбранного файла.")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(surface.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 24, colorScheme: colorScheme)
    }

    private var footerSection: some View {
        Text("Привычки · версия \(viewModel.appVersionText)")
            .font(.system(.footnote, design: .rounded, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(surface.secondaryText)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 4)
    }

    // MARK: - Reusable Glass Controls

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(.headline, design: .rounded, weight: .semibold))
            .foregroundStyle(surface.primaryText)
    }

    private func glassSegmentedControl<Option: Identifiable & Equatable>(
        options: [Option],
        selected: Option,
        titleForOption: KeyPath<Option, String>,
        onSelect: @escaping (Option) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let isSelected = option == selected

                Button {
                    onSelect(option)
                } label: {
                    Text(option[keyPath: titleForOption])
                        .font(.system(.caption, design: .rounded, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? Color.white : surface.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(
                            Capsule()
                                .fill(isSelected ? surface.warmAccent : Color.clear)
                                .shadow(
                                    color: isSelected
                                        ? surface.warmAccent.opacity(colorScheme == .dark ? 0.25 : 0.22)
                                        : .clear,
                                    radius: 5,
                                    x: 0,
                                    y: 2
                                )
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .liquidGlassCapsule(colorScheme: colorScheme)
    }

    private func rowIcon(_ systemImage: String, color: Color) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(colorScheme == .dark ? 0.18 : 0.12))
            )
            .accessibilityHidden(true)
    }

    private func actionRow(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                rowIcon(systemImage, color: tint)

                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(tint == .red ? Color.red : surface.primaryText)

                Spacer()
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(surface.divider)
            .frame(height: 1)
            .padding(.leading, 40)
    }

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(surface.warmAccent)
                .accessibilityHidden(true)

            Text(message)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(surface.primaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .liquidGlassCapsule(colorScheme: colorScheme)
    }

    // MARK: - Helpers

    private var notificationStatusTitle: String {
        switch viewModel.notificationStatus {
        case .authorized:
            return "Разрешены"
        case .denied:
            return "Отключены в системе"
        case .notDetermined:
            return "Не настроены"
        }
    }

    private var notificationStatusIcon: String {
        switch viewModel.notificationStatus {
        case .authorized:
            return "bell.badge.fill"
        case .denied:
            return "bell.slash"
        case .notDetermined:
            return "bell"
        }
    }

    private var notificationStatusColor: Color {
        switch viewModel.notificationStatus {
        case .authorized:
            return .green
        case .denied:
            return .orange
        case .notDetermined:
            return surface.secondaryText
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

@MainActor
private func makeFreeSettingsPreviewContainer() -> AppContainer {
    let container = AppContainer.makePreview()
    container.subscriptionManager.setDebugOverridePro(false)
    return container
}

#Preview("Светлая тема · Pro") {
    SettingsView(container: AppContainer.makePreview())
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема · Pro") {
    SettingsView(container: AppContainer.makePreview())
        .preferredColorScheme(.dark)
}

#Preview("Бесплатная версия") {
    SettingsView(container: makeFreeSettingsPreviewContainer())
        .preferredColorScheme(.light)
}
