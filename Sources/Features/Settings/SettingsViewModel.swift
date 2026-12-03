import Foundation
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Документ резервной копии привычек в формате JSON для экспорта через `fileExporter`.
struct HabitBackupDocument: FileDocument, Sendable {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let fileData = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = fileData
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Предварительные сведения о проверенном файле резервной копии перед подтверждением импорта.
struct PendingImportPreview: Equatable, Sendable {
    let data: Data
    let habitsCount: Int
    let entriesCount: Int
}

/// ViewModel экрана настроек, резервного копирования и управления архивом привычек.
@Observable
@MainActor
final class SettingsViewModel {
    let container: AppContainer

    var notificationStatus: NotificationAuthStatus = .notDetermined
    var archivedCount: Int = 0
    var activeCount: Int = 0
    private(set) var archivedHabits: [Habit] = []

    var exportDocument: HabitBackupDocument?
    var isShowingExporter: Bool = false
    var isShowingImporter: Bool = false

    var pendingImport: PendingImportPreview? {
        didSet {
            let shouldShow = pendingImport != nil
            if isShowingImportConfirmation != shouldShow {
                isShowingImportConfirmation = shouldShow
            }
        }
    }
    var isShowingImportConfirmation: Bool = false

    var statusAlertTitle: String?
    var statusAlertMessage: String?
    var inlineToastMessage: String?

    @ObservationIgnored
    private var lastLoadedRevision: Int = -1
    @ObservationIgnored
    private var hasLoadedNotificationStatus = false

    init(container: AppContainer) {
        self.container = container
    }

    /// Выбранный режим оформления интерфейса приложения.
    var appearanceMode: AppAppearanceMode {
        get { container.appearanceMode }
        set {
            guard container.appearanceMode != newValue else { return }
            container.appearanceMode = newValue
        }
    }

    /// Выбранная плотность отображения списка привычек.
    var listDensity: HabitListDensity {
        get { container.listDensity }
        set {
            guard container.listDensity != newValue else { return }
            container.listDensity = newValue
        }
    }

    /// Включён ли тактильный отклик (вибрация) при действиях в интерфейсе.
    var hapticsEnabled: Bool {
        get { container.hapticsEnabled }
        set {
            guard container.hapticsEnabled != newValue else { return }
            container.hapticsEnabled = newValue
            if newValue {
                container.haptics.impactRigid(intensity: 0.65)
            }
        }
    }

    /// Признак активной подписки Привычки Pro.
    var isPro: Bool {
        container.subscriptionManager.isPro
    }

    /// Название текущего активного тарифа Pro.
    var activePlanTitle: String {
        container.subscriptionManager.activePlanTitle ?? "Pro"
    }

    /// Переключатель локального тестового режима Pro ↔ Free для сборки через Sideloadly.
    var debugOverridePro: Bool {
        get { container.subscriptionManager.debugOverridePro ?? container.subscriptionManager.isPro }
        set {
            container.subscriptionManager.setDebugOverridePro(newValue)
            container.haptics.selectionChanged()
            container.notifyDataChanged()
        }
    }

    /// Персональный код приглашения для друзей.
    var personalInviteCode: String {
        container.socialRepository.personalInviteCode()
    }

    /// Копирует персональный код приглашения в буфер обмена и показывает краткое уведомление.
    func copyPersonalInviteCode() {
        let code = personalInviteCode
        UIPasteboard.general.string = code
        container.haptics.selectionChanged()
        inlineToastMessage = "Код \(code) скопирован"
    }

    /// Скрывает встроенное toast-уведомление.
    func clearInlineToast() {
        inlineToastMessage = nil
    }

    /// Версия приложения для отображения в разделе «О приложении».
    var appVersionText: String {
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "1.3.0"
    }

    /// Имя файла по умолчанию для экспортируемой резервной копии.
    var defaultExportFilename: String {
        "HabitCalendar-\(container.calendarEngine.isoDateString(for: container.clock.now))"
    }

    /// Загружает статистику привычек, список архива и текущий статус уведомлений.
    func load() async {
        refreshHabitCounts()
        await refreshNotificationStatus()
    }

    /// Синхронизирует состояние только при изменении ревизии данных хранилища.
    func syncIfNeeded() async {
        guard lastLoadedRevision != container.dataRevision else { return }
        refreshHabitCounts()
        if !hasLoadedNotificationStatus {
            await refreshNotificationStatus()
        }
    }

    /// Обновляет статус системного разрешения на уведомления.
    func refreshNotificationStatus() async {
        notificationStatus = await container.notifications.authorizationStatus()
        hasLoadedNotificationStatus = true
    }

    /// Запрашивает разрешение на уведомления и синхронизирует напоминания при успехе.
    func requestNotifications() async {
        let granted = await container.notifications.requestAuthorization()
        notificationStatus = await container.notifications.authorizationStatus()
        if granted || notificationStatus == .authorized {
            await container.syncAllReminders()
        }
    }

    /// Формирует JSON-снимок и открывает системный диалог сохранения файла.
    func prepareExport() {
        do {
            let data = try container.backupService.exportData(
                from: container.backupManager,
                now: container.clock.now
            )
            exportDocument = HabitBackupDocument(data: data)
            isShowingExporter = true
        } catch {
            showAlert(
                title: "Ошибка экспорта",
                message: error.localizedDescription
            )
        }
    }

    /// Обрабатывает результат системного экспорта файла.
    func handleExportResult(_ result: Result<URL, Error>) {
        exportDocument = nil
        switch result {
        case .success:
            container.haptics.notifySuccess()
            showAlert(
                title: "Экспорт завершён",
                message: "Резервная копия успешно сохранена в формате JSON."
            )
        case .failure(let error):
            guard !isUserCancelledError(error) else { return }
            showAlert(
                title: "Ошибка экспорта",
                message: error.localizedDescription
            )
        }
    }

    /// Читает и проверяет файл резервной копии вне главного потока перед подтверждением замены данных.
    func prepareImport(from url: URL) async {
        do {
            let data = try await Self.readSecurityScopedData(from: url)
            let preview = try container.backupService.previewImport(data)
            pendingImport = PendingImportPreview(
                data: data,
                habitsCount: preview.habitsCount,
                entriesCount: preview.entriesCount
            )
        } catch {
            pendingImport = nil
            showAlert(
                title: "Ошибка импорта",
                message: error.localizedDescription
            )
        }
    }

    /// Подтверждает и применяет предварительно проверенный импорт резервной копии.
    func confirmPendingImport() async {
        guard let pending = pendingImport else { return }
        pendingImport = nil
        await performImport(data: pending.data)
    }

    /// Отменяет ожидающий подтверждения импорт резервной копии.
    func cancelPendingImport() {
        pendingImport = nil
    }

    /// Импортирует резервную копию из выбранного JSON-файла, заменяя текущие данные.
    func importBackup(from url: URL) async {
        do {
            let data = try await Self.readSecurityScopedData(from: url)
            await performImport(data: data)
        } catch {
            showAlert(
                title: "Ошибка импорта",
                message: error.localizedDescription
            )
        }
    }

    /// Обрабатывает ошибку выбора файла при импорте.
    func handleImportError(_ error: Error) {
        guard !isUserCancelledError(error) else { return }
        showAlert(
            title: "Ошибка импорта",
            message: error.localizedDescription
        )
    }

    /// Добавляет отсутствующие базовые шаблоны привычек без дублирования существующих.
    func addStarterTemplates() async {
        do {
            let existingHabits = try container.repository.fetchHabits(includeArchived: true)
            let existingTitles = Set(
                existingHabits.map {
                    $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                }
            )
            var nextSortOrder = (existingHabits.map(\.sortOrder).max() ?? -1) + 1
            let today = container.todayDayKey
            var addedCount = 0

            for template in StarterTemplates.quickTemplates {
                let normalizedTitle = template.title
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                guard !existingTitles.contains(normalizedTitle) else { continue }

                let habit = template.makeHabit(createdAt: today, sortOrder: nextSortOrder)
                try container.repository.saveHabit(habit)
                nextSortOrder += 1
                addedCount += 1
            }

            guard addedCount > 0 else {
                showAlert(
                    title: "Шаблоны уже добавлены",
                    message: "Все базовые шаблоны привычек уже присутствуют в приложении."
                )
                return
            }

            container.notifyDataChanged()
            refreshHabitCounts()
            container.haptics.notifySuccess()
            showAlert(
                title: "Шаблоны добавлены",
                message: "Добавлено новых привычек: \(addedCount)."
            )
        } catch {
            showAlert(
                title: "Не удалось добавить шаблоны",
                message: error.localizedDescription
            )
        }
    }

    /// Полностью очищает базу привычек, отметок и запланированных напоминаний.
    func resetAllData() async {
        do {
            try container.backupManager.clearAll()
            try? container.socialRepository.clearAllCircles()
            await container.notifications.syncAllReminders(for: [])
            container.notifyDataChanged()
            refreshHabitCounts()
            container.haptics.notifySuccess()
            showAlert(
                title: "Данные удалены",
                message: "Все привычки, отметки и напоминания полностью удалены."
            )
        } catch {
            showAlert(
                title: "Ошибка удаления",
                message: error.localizedDescription
            )
        }
    }

    /// Возвращает актуальный список архивных привычек и синхронизирует счётчики.
    @discardableResult
    func fetchArchivedHabits() -> [Habit] {
        refreshHabitCounts()
        return archivedHabits
    }

    /// Восстанавливает привычку из архива и повторно планирует её напоминание.
    func restoreHabit(_ habit: Habit) async {
        var restored = habit
        restored.isArchived = false

        do {
            try container.repository.saveHabit(restored)
            await container.notifications.syncReminder(for: restored)
            container.notifyDataChanged()
            refreshHabitCounts()
            container.haptics.notifySuccess()
        } catch {
            showAlert(
                title: "Не удалось восстановить",
                message: error.localizedDescription
            )
        }
    }

    /// Безвозвратно удаляет привычку и все связанные с ней отметки и уведомления.
    func deleteHabitPermanently(id: UUID) async {
        do {
            try container.repository.deleteHabit(id: id)
            try? container.socialRepository.removeCircle(for: id)
            await container.notifications.removeReminder(for: id)
            container.notifyDataChanged()
            refreshHabitCounts()
            container.haptics.impactLight()
        } catch {
            showAlert(
                title: "Не удалось удалить",
                message: error.localizedDescription
            )
        }
    }

    /// Сбрасывает текущий информационный или ошибочный алерт.
    func clearStatusAlert() {
        statusAlertTitle = nil
        statusAlertMessage = nil
    }

    // MARK: - Helpers

    private static func readSecurityScopedData(from url: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let didStart = url.startAccessingSecurityScopedResource()
            defer {
                if didStart {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            return try Data(contentsOf: url)
        }.value
    }

    private func performImport(data: Data) async {
        do {
            let summary = try container.backupService.importData(
                data,
                into: container.backupManager
            )
            await container.syncAllReminders()
            container.notifyDataChanged()
            refreshHabitCounts()
            container.haptics.notifySuccess()
            showAlert(
                title: "Импорт завершён",
                message: "Восстановлено привычек: \(summary.habitsCount), отметок: \(summary.entriesCount)."
            )
        } catch {
            showAlert(
                title: "Ошибка импорта",
                message: error.localizedDescription
            )
        }
    }

    private func refreshHabitCounts() {
        do {
            let allHabits = try container.repository.fetchHabits(includeArchived: true)
            let archived = allHabits.filter(\.isArchived)
            archivedHabits = archived
            archivedCount = archived.count
            activeCount = allHabits.count - archived.count
            lastLoadedRevision = container.dataRevision
        } catch {
            showAlert(
                title: "Ошибка загрузки",
                message: error.localizedDescription
            )
        }
    }

    private func showAlert(title: String, message: String) {
        statusAlertTitle = title
        statusAlertMessage = message
    }

    private func isUserCancelledError(_ error: Error) -> Bool {
        if let cocoaError = error as? CocoaError, cocoaError.code == .userCancelled {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == CocoaError.errorDomain && nsError.code == CocoaError.userCancelled.rawValue
    }
}
