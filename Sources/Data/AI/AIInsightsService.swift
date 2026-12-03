import Foundation

/// Контракт сервиса формирования еженедельных ИИ-инсайтов по привычкам.
protocol AIInsightsProviding: Sendable {
    func fetchWeeklyReport(payload: AIAnalyticsPayload, forceRefresh: Bool) async throws -> AIWeeklyReport
}

/// Гибридный сервис ИИ-аналитики: локальный расчёт на устройстве с опциональным облачным эндпоинтом и 24ч кэшем.
final class HybridAIInsightsService: AIInsightsProviding, @unchecked Sendable {
    static let defaultCacheKey = "habit_calendar.ai_weekly_report_cache_v1"
    private static let cacheTTL: TimeInterval = 24 * 60 * 60

    private struct CachedReport: Codable {
        let signature: String
        let cachedAt: Date
        let report: AIWeeklyReport
    }

    private let lock = NSLock()
    private let userDefaults: UserDefaults
    private let cacheKey: String
    private let cloudEndpointURL: URL?
    private let session: URLSession
    private let builder: AIAnalyticsPayloadBuilder

    init(
        userDefaults: UserDefaults = .standard,
        cacheKey: String = HybridAIInsightsService.defaultCacheKey,
        cloudEndpointURL: URL? = nil,
        session: URLSession = .shared,
        builder: AIAnalyticsPayloadBuilder = AIAnalyticsPayloadBuilder()
    ) {
        self.userDefaults = userDefaults
        self.cacheKey = cacheKey
        self.cloudEndpointURL = cloudEndpointURL
        self.session = session
        self.builder = builder
    }

    func fetchWeeklyReport(payload: AIAnalyticsPayload, forceRefresh: Bool) async throws -> AIWeeklyReport {
        let now = Date()
        let signature = Self.makeSignature(for: payload)

        if !forceRefresh, let cached = readCachedReport(signature: signature, now: now) {
            return cached
        }

        let report: AIWeeklyReport
        if let cloudEndpointURL {
            do {
                report = try await fetchFromCloud(endpointURL: cloudEndpointURL, payload: payload)
            } catch {
                report = builder.buildOnDeviceReport(from: payload, now: Date())
            }
        } else {
            report = builder.buildOnDeviceReport(from: payload, now: Date())
        }

        saveCachedReport(report, signature: signature, cachedAt: Date())
        return report
    }

    private static func makeSignature(for payload: AIAnalyticsPayload) -> String {
        "\(payload.referenceDay.compactInt)-\(payload.activeHabitsCount)-\(payload.overall30DaysPercent)-\(payload.overall7DaysPercent)-\(payload.rhythmScore)-\(payload.correlations.count)-\(payload.slipRisk?.weekday.rawValue ?? 0)"
    }

    private func fetchFromCloud(endpointURL: URL, payload: AIAnalyticsPayload) async throws -> AIWeeklyReport {
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        request.httpBody = try encoder.encode(payload)

        let (data, response) = try await session.data(for: request)
        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(AIWeeklyReport.self, from: data)
    }

    private func readCachedReport(signature: String, now: Date) -> AIWeeklyReport? {
        lock.withLock {
            guard let data = userDefaults.data(forKey: cacheKey) else {
                return nil
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard let cached = try? decoder.decode(CachedReport.self, from: data) else {
                return nil
            }
            guard cached.signature == signature else {
                return nil
            }
            let age = now.timeIntervalSince(cached.cachedAt)
            guard age >= 0, age < Self.cacheTTL else {
                return nil
            }
            return cached.report
        }
    }

    private func saveCachedReport(_ report: AIWeeklyReport, signature: String, cachedAt: Date) {
        lock.withLock {
            if let existingData = userDefaults.data(forKey: cacheKey) {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                if let existing = try? decoder.decode(CachedReport.self, from: existingData),
                   existing.signature == signature,
                   cachedAt.timeIntervalSince(existing.cachedAt) >= 0,
                   cachedAt.timeIntervalSince(existing.cachedAt) < Self.cacheTTL * 0.5,
                   Self.reportsEquivalent(existing.report, report) {
                    return
                }
            }

            let entry = CachedReport(signature: signature, cachedAt: cachedAt, report: report)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(entry) else {
                return
            }
            userDefaults.set(data, forKey: cacheKey)
        }
    }

    private static func reportsEquivalent(_ lhs: AIWeeklyReport, _ rhs: AIWeeklyReport) -> Bool {
        lhs.rhythmScore == rhs.rhythmScore
            && lhs.headline == rhs.headline
            && lhs.summaryText == rhs.summaryText
            && lhs.correlations == rhs.correlations
            && lhs.slipRisk == rhs.slipRisk
            && lhs.actionTip == rhs.actionTip
            && lhs.isCloudGenerated == rhs.isCloudGenerated
    }
}
