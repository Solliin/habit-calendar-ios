import SwiftUI
import UIKit

/// Модальный экран создания и редактирования привычки.
@MainActor
struct HabitEditorView: View {
    private enum FocusField: Hashable {
        case title
        case customEmoji
        case target
        case unit
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var viewModel: HabitEditorViewModel
    @State private var showDeleteConfirmation = false
    @FocusState private var focusedField: FocusField?

    private let onDismissParentAfterDeleteOrArchive: (() -> Void)?

    init(
        mode: HabitEditorMode,
        container: AppContainer,
        onDismissParentAfterDeleteOrArchive: (() -> Void)? = nil
    ) {
        self.onDismissParentAfterDeleteOrArchive = onDismissParentAfterDeleteOrArchive
        _viewModel = State(initialValue: HabitEditorViewModel(mode: mode, container: container))
    }

    private var palette: HabitPalette {
        HabitPalette.resolve(viewModel.theme, colorScheme: colorScheme)
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    private var reminderBinding: Binding<Bool> {
        Binding(
            get: { viewModel.reminderEnabled },
            set: { newValue in
                Task {
                    await viewModel.toggleReminder(newValue)
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                if !viewModel.isEditing {
                    Section("Быстрые шаблоны") {
                        quickTemplatesStrip
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section("Название и иконка") {
                    titleAndEmojiSection
                }
                .listRowBackground(surface.surface)

                Section("Цвет") {
                    colorPaletteSection
                }
                .listRowBackground(surface.surface)

                Section("Цель") {
                    goalSection
                }
                .listRowBackground(surface.surface)

                Section("Расписание") {
                    SchedulePickerView(
                        scheduleKind: $viewModel.scheduleKind,
                        selectedWeekdays: $viewModel.selectedWeekdays,
                        weeklyTarget: $viewModel.weeklyTarget,
                        palette: palette,
                        onSelectionChanged: {
                            viewModel.container.haptics.selectionChanged()
                        }
                    )
                }
                .listRowBackground(surface.surface)

                Section("Напоминание") {
                    reminderSection
                }
                .listRowBackground(surface.surface)

                if let error = viewModel.validationError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.red)
                    }
                    .listRowBackground(surface.surface)
                }

                if viewModel.isEditing {
                    Section {
                        editActionsSection
                    }
                    .listRowBackground(surface.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(surface.canvas)
            .tint(palette.accent)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(viewModel.navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") {
                        dismiss()
                    }
                    .disabled(viewModel.isSaving)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        focusedField = nil
                        Task {
                            if await viewModel.save() {
                                dismiss()
                            }
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(!viewModel.canSave || viewModel.isSaving)
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") {
                        focusedField = nil
                    }
                }
            }
            .alert("Нет доступа к уведомлениям", isPresented: $viewModel.showNotificationDeniedAlert) {
                Button("Открыть настройки") {
                    openSystemSettings()
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Разрешите отправку уведомлений в настройках iOS, чтобы получать напоминания о привычке.")
            }
            .confirmationDialog(
                "Удалить привычку?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Удалить привычку", role: .destructive) {
                    Task {
                        if await viewModel.deleteHabit() {
                            onDismissParentAfterDeleteOrArchive?()
                            dismiss()
                        }
                    }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Привычка и вся её история отметок будут удалены без возможности восстановления.")
            }
        }
        .task {
            await viewModel.refreshNotificationStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task {
                await viewModel.refreshNotificationStatus()
            }
        }
    }

    // MARK: - Sections

    private var quickTemplatesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(StarterTemplates.quickTemplates) { template in
                    let templatePalette = HabitPalette.resolve(template.theme, colorScheme: colorScheme)
                    let isMatched = viewModel.title == template.title && viewModel.emoji == template.emoji

                    Button {
                        viewModel.applyTemplate(template)
                    } label: {
                        HStack(spacing: 10) {
                            Text(template.emoji)
                                .font(.system(size: 22))
                                .frame(width: 36, height: 36)
                                .background(
                                    Circle()
                                        .fill(templatePalette.subCardBackground)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.title)
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(surface.primaryText)
                                    .lineLimit(1)

                                Text(template.subtitle)
                                    .font(.system(size: 11, weight: .regular, design: .rounded))
                                    .foregroundStyle(surface.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(templatePalette.cardBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(
                                    templatePalette.accent.opacity(isMatched ? 0.9 : 0.25),
                                    lineWidth: isMatched ? 1.8 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private var titleAndEmojiSection: some View {
        TextField("Например: Зарядка", text: $viewModel.title)
            .font(.system(.body, design: .rounded))
            .focused($focusedField, equals: .title)
            .submitLabel(.done)

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HabitEditorViewModel.curatedEmojis, id: \.self) { emoji in
                    let isSelected = viewModel.emoji == emoji
                    Button {
                        viewModel.emoji = emoji
                        viewModel.container.haptics.selectionChanged()
                    } label: {
                        Text(emoji)
                            .font(.system(size: 22))
                            .frame(width: 40, height: 40)
                            .background(
                                Circle()
                                    .fill(isSelected ? palette.cardBackground : surface.secondarySurface)
                            )
                            .overlay(
                                Circle()
                                    .stroke(palette.accent, lineWidth: isSelected ? 2 : 0)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Иконка \(emoji)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }

        HStack {
            Text("Своя иконка")
                .font(.system(.body, design: .rounded))

            Spacer()

            TextField("✨", text: $viewModel.emoji)
                .font(.system(size: 20))
                .focused($focusedField, equals: .customEmoji)
                .multilineTextAlignment(.center)
                .frame(width: 52, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.cardBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            palette.accent.opacity(colorScheme == .dark ? 0.35 : 0.2),
                            lineWidth: 1
                        )
                )
                .onChange(of: viewModel.emoji) { oldValue, newValue in
                    let sanitized = HabitEditorViewModel.sanitizeEmojiInput(newValue, fallback: oldValue)
                    if sanitized != newValue {
                        viewModel.emoji = sanitized
                    }
                }
        }
    }

    private var colorPaletteSection: some View {
        HStack(spacing: 0) {
            ForEach(HabitThemeToken.allCases) { token in
                let tokenPalette = HabitPalette.resolve(token, colorScheme: colorScheme)
                let isSelected = viewModel.theme == token

                Button {
                    viewModel.theme = token
                    viewModel.container.haptics.selectionChanged()
                } label: {
                    ZStack {
                        if isSelected {
                            Circle()
                                .stroke(tokenPalette.accent, lineWidth: 2.2)
                                .frame(width: 42, height: 42)
                        }

                        Circle()
                            .fill(tokenPalette.accent)
                            .frame(width: 34, height: 34)

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(tokenPalette.accentContrastForeground)
                        }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(token.displayName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var goalSection: some View {
        LiquidGlassSegmentedControl(
            options: EditorGoalKind.allCases,
            selected: viewModel.goalKind,
            titleForOption: \.title,
            colorScheme: colorScheme,
            accentTint: palette.accent,
            accessibilityLabelText: "Тип цели",
            onHapticTick: { viewModel.container.haptics.selectionChanged() },
            onSelect: { kind in
                viewModel.goalKind = kind
            }
        )
        .padding(.vertical, 2)

        if viewModel.goalKind == .counter {
            HStack(spacing: 12) {
                Text("Цель в день")
                    .font(.system(.body, design: .rounded))

                Spacer()

                TextField("8", value: $viewModel.counterTarget, format: .number)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .target)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .rounded).monospacedDigit())
                    .frame(width: 58)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(surface.secondarySurface)
                    )
                    .onChange(of: viewModel.counterTarget) { _, newValue in
                        let clamped = min(999, max(1, newValue))
                        if clamped != newValue {
                            viewModel.counterTarget = clamped
                        }
                    }

                Stepper("", value: $viewModel.counterTarget, in: 1...999)
                    .labelsHidden()
            }

            HStack {
                Text("Единица")
                    .font(.system(.body, design: .rounded))

                Spacer()

                TextField("раз, стр, мин", text: $viewModel.counterUnit)
                    .font(.system(.body, design: .rounded))
                    .focused($focusedField, equals: .unit)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.secondary)
                    .submitLabel(.done)
            }
        }
    }

    @ViewBuilder
    private var reminderSection: some View {
        Toggle(viewModel.reminderToggleTitle, isOn: reminderBinding)
            .font(.system(.body, design: .rounded))

        if viewModel.reminderEnabled {
            DatePicker(
                "Время",
                selection: $viewModel.reminderTime,
                displayedComponents: .hourAndMinute
            )
            .font(.system(.body, design: .rounded))
        }

        if viewModel.notificationAuthStatus == .denied {
            HStack(spacing: 10) {
                Label("Уведомления отключены в iOS", systemImage: "bell.slash")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.orange)

                Spacer()

                Button("Настройки") {
                    openSystemSettings()
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
        }
    }

    @ViewBuilder
    private var editActionsSection: some View {
        Button {
            focusedField = nil
            Task {
                if await viewModel.toggleArchive() {
                    if viewModel.isArchived {
                        onDismissParentAfterDeleteOrArchive?()
                    }
                    dismiss()
                }
            }
        } label: {
            Label(
                viewModel.isArchived ? "Вернуть из архива" : "Архивировать привычку",
                systemImage: viewModel.isArchived ? "tray.and.arrow.up" : "archivebox"
            )
            .font(.system(.body, design: .rounded))
            .foregroundStyle(palette.accent)
        }
        .disabled(viewModel.isSaving)

        Button(role: .destructive) {
            showDeleteConfirmation = true
        } label: {
            Label("Удалить привычку", systemImage: "trash")
                .font(.system(.body, design: .rounded))
        }
        .disabled(viewModel.isSaving)
    }

    // MARK: - Helpers

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

#Preview("Создание") {
    HabitEditorView(mode: .create, container: AppContainer.makePreview())
}
