import Foundation
import Observation
import StoreKit

/// Контракт управления статусом и покупкой подписки HabitCalendar Pro.
@MainActor
protocol SubscriptionManaging: AnyObject {
    var isPro: Bool { get }
    var activePlanTitle: String? { get }
    var expirationDate: Date? { get }
    var isPurchasing: Bool { get }
    var errorMessage: String? { get set }
    var debugOverridePro: Bool? { get }

    func displayPrice(for plan: SubscriptionPlanKind) -> String
    func refreshEntitlements() async
    func purchase(_ plan: SubscriptionPlanKind) async -> Bool
    func restorePurchases() async -> Bool
    func setDebugOverridePro(_ override: Bool?)
}

/// Менеджер подписок на базе StoreKit 2 с поддержкой локального debug/sideload-режима.
@Observable
@MainActor
final class StoreKitSubscriptionManager: SubscriptionManaging {
    static let debugOverrideKey = "habit_calendar.debug_override_pro"

    private(set) var hasActiveStoreKitEntitlement: Bool = false
    private(set) var activePlanTitle: String?
    private(set) var expirationDate: Date?
    private(set) var isPurchasing: Bool = false
    var errorMessage: String?
    private(set) var debugOverridePro: Bool?
    private var loadedProducts: [SubscriptionPlanKind: Product] = [:]
    private var storeKitPlanTitle: String?

    @ObservationIgnored private let defaultIsPro: Bool
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let updatesTaskHolder = UpdatesTaskHolder()

    var isPro: Bool {
        debugOverridePro ?? (defaultIsPro || hasActiveStoreKitEntitlement)
    }

    init(
        userDefaults: UserDefaults = .standard,
        listenForUpdates: Bool = true,
        defaultIsPro: Bool = false
    ) {
        self.userDefaults = userDefaults
        self.defaultIsPro = defaultIsPro
        let storedOverride = userDefaults.object(forKey: Self.debugOverrideKey) as? Bool
        self.debugOverridePro = storedOverride
        self.activePlanTitle = Self.resolvePlanTitle(
            debugOverridePro: storedOverride,
            hasActiveStoreKitEntitlement: false,
            storeKitPlanTitle: nil,
            defaultIsPro: defaultIsPro
        )

        if listenForUpdates {
            self.updatesTaskHolder.task = Task.detached(priority: .utility) { [weak self] in
                for await result in Transaction.updates {
                    if Task.isCancelled { break }
                    guard let self else { break }
                    await self.handleTransactionUpdate(result)
                }
            }
        }
    }

    func setDebugOverridePro(_ override: Bool?) {
        debugOverridePro = override
        if let override {
            userDefaults.set(override, forKey: Self.debugOverrideKey)
        } else {
            userDefaults.removeObject(forKey: Self.debugOverrideKey)
        }
        activePlanTitle = resolvedPlanTitle()
    }

    func displayPrice(for plan: SubscriptionPlanKind) -> String {
        loadedProducts[plan]?.displayPrice ?? plan.fallbackPrice
    }

    func loadProducts() async {
        do {
            let productIDs = SubscriptionPlanKind.allCases.map(\.productID)
            let products = try await Product.products(for: productIDs)
            var mapped: [SubscriptionPlanKind: Product] = [:]
            for product in products {
                if let plan = SubscriptionPlanKind.allCases.first(where: { $0.productID == product.id }) {
                    mapped[plan] = product
                }
            }
            loadedProducts = mapped
        } catch {
            // Игнорируем ошибку загрузки продуктов (оффлайн или sideload без App Store Connect).
        }
    }

    func refreshEntitlements() async {
        var resolved: (plan: SubscriptionPlanKind, expirationDate: Date?)?

        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard transaction.revocationDate == nil else { continue }
            if let expiration = transaction.expirationDate, expiration <= Date() {
                continue
            }
            guard let plan = SubscriptionPlanKind.allCases.first(where: { $0.productID == transaction.productID }) else {
                continue
            }

            if let current = resolved {
                if current.expirationDate != nil {
                    if transaction.expirationDate == nil ||
                        (transaction.expirationDate ?? .distantPast) > (current.expirationDate ?? .distantPast) {
                        resolved = (plan, transaction.expirationDate)
                    }
                }
            } else {
                resolved = (plan, transaction.expirationDate)
            }
        }

        if let resolved {
            hasActiveStoreKitEntitlement = true
            expirationDate = resolved.expirationDate
            storeKitPlanTitle = resolved.plan.title
        } else {
            hasActiveStoreKitEntitlement = false
            expirationDate = nil
            storeKitPlanTitle = nil
        }
        activePlanTitle = resolvedPlanTitle()
    }

    private func resolvedPlanTitle() -> String? {
        Self.resolvePlanTitle(
            debugOverridePro: debugOverridePro,
            hasActiveStoreKitEntitlement: hasActiveStoreKitEntitlement,
            storeKitPlanTitle: storeKitPlanTitle,
            defaultIsPro: defaultIsPro
        )
    }

    private static func resolvePlanTitle(
        debugOverridePro: Bool?,
        hasActiveStoreKitEntitlement: Bool,
        storeKitPlanTitle: String?,
        defaultIsPro: Bool
    ) -> String? {
        if debugOverridePro == true {
            return "Тестовый Pro"
        }
        if debugOverridePro == false {
            return nil
        }
        if hasActiveStoreKitEntitlement {
            return storeKitPlanTitle ?? "Pro"
        }
        if defaultIsPro {
            return "Pro"
        }
        return nil
    }

    func purchase(_ plan: SubscriptionPlanKind) async -> Bool {
        isPurchasing = true
        defer { isPurchasing = false }
        errorMessage = nil

        if loadedProducts[plan] == nil {
            await loadProducts()
        }

        guard let product = loadedProducts[plan] else {
            // Для sideload/неподписанной сборки без App Store Connect включаем превью-Pro.
            setDebugOverridePro(true)
            activePlanTitle = "\(plan.title) (превью)"
            return true
        }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    await refreshEntitlements()
                    return true
                case .unverified:
                    errorMessage = "Не удалось подтвердить подлинность покупки."
                    return false
                }
            case .userCancelled:
                return false
            case .pending:
                errorMessage = "Покупка ожидает подтверждения."
                return false
            @unknown default:
                return false
            }
        } catch {
            errorMessage = "Не удалось выполнить покупку: \(error.localizedDescription)"
            return false
        }
    }

    func restorePurchases() async -> Bool {
        errorMessage = nil
        do {
            try await AppStore.sync()
        } catch {
            await refreshEntitlements()
            if isPro {
                return true
            }
            errorMessage = "Не удалось синхронизировать покупки с App Store."
            return false
        }

        await refreshEntitlements()
        if !isPro {
            errorMessage = "Активная подписка не найдена."
        }
        return isPro
    }

    private func handleTransactionUpdate(_ result: VerificationResult<Transaction>) async {
        switch result {
        case .verified(let transaction):
            await transaction.finish()
            await refreshEntitlements()
        case .unverified:
            break
        }
    }
}

/// Мок-менеджер подписок для превью SwiftUI и модульных тестов.
@Observable
@MainActor
final class MockSubscriptionManager: SubscriptionManaging {
    private var storedIsPro: Bool

    var isPro: Bool {
        debugOverridePro ?? storedIsPro
    }

    private(set) var activePlanTitle: String?
    private(set) var expirationDate: Date?
    private(set) var isPurchasing: Bool = false
    var errorMessage: String?
    private(set) var debugOverridePro: Bool?

    var shouldSucceedPurchase: Bool = true

    init(isPro: Bool = false, activePlanTitle: String? = nil, expirationDate: Date? = nil) {
        self.storedIsPro = isPro
        self.activePlanTitle = activePlanTitle ?? (isPro ? "Pro" : nil)
        self.expirationDate = expirationDate
    }

    func displayPrice(for plan: SubscriptionPlanKind) -> String {
        plan.fallbackPrice
    }

    func refreshEntitlements() async {}

    func purchase(_ plan: SubscriptionPlanKind) async -> Bool {
        isPurchasing = true
        defer { isPurchasing = false }
        errorMessage = nil

        guard shouldSucceedPurchase else {
            errorMessage = "Покупка отклонена в тестовом режиме."
            return false
        }

        storedIsPro = true
        activePlanTitle = plan.title
        return true
    }

    func restorePurchases() async -> Bool {
        errorMessage = nil
        if !isPro {
            errorMessage = "Активная подписка не найдена."
        }
        return isPro
    }

    func setDebugOverridePro(_ override: Bool?) {
        debugOverridePro = override
        if override == true {
            activePlanTitle = "Тестовый Pro"
        } else if override == false {
            activePlanTitle = nil
        } else {
            activePlanTitle = storedIsPro ? (activePlanTitle ?? "Pro") : nil
        }
    }
}

private final class UpdatesTaskHolder: @unchecked Sendable {
    var task: Task<Void, Never>?

    deinit {
        task?.cancel()
    }
}
