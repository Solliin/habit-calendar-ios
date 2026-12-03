import Foundation

/// Ошибки работы с общими кругами привычек.
enum SocialCircleError: LocalizedError, Equatable, Sendable {
    case invalidInviteCode
    case circleNotFound
    case alreadyJoined

    var errorDescription: String? {
        switch self {
        case .invalidInviteCode:
            return "Проверьте код приглашения: например, HC-7K4M."
        case .circleNotFound:
            return "Круг с таким кодом не найден."
        case .alreadyJoined:
            return "Вы уже участвуете в этом круге привычки."
        }
    }
}

/// Конфигурация опционального облачного бэкенда Supabase для синхронизации кругов.
struct SupabaseCloudEndpointConfig: Equatable, Sendable {
    let projectURL: URL?
    let anonKey: String?

    static let disabled = SupabaseCloudEndpointConfig(projectURL: nil, anonKey: nil)
}

/// Контракт репозитория общих кругов привычек и лент друзей.
protocol SocialCircleRepositoryProtocol: Sendable {
    func fetchCircles() throws -> [HabitCircle]
    func circle(for habitID: UUID) throws -> HabitCircle?
    func friendStoriesToday() throws -> [CircleFriendStory]
    func personalInviteCode() -> String
    func createCircle(for habit: Habit) throws -> HabitCircle
    func joinCircle(codeOrURL: String, today: DayKey) throws -> (circle: HabitCircle, habitTemplate: Habit)
    func syncLocalCheckIn(habitID: UUID, completedToday: Bool, streakDays: Int) throws
    func sendCheer(circleID: String, memberID: UUID) throws -> HabitCircle
    func leaveCircle(id: String) throws
    func seedDemoCircleIfNeeded(for habits: [Habit]) throws
    func updateHabitMetadata(habitID: UUID, title: String, emoji: String) throws
    func removeCircle(for habitID: UUID) throws
    func clearAllCircles() throws
}

extension SocialCircleRepositoryProtocol {
    func updateHabitMetadata(habitID: UUID, title: String, emoji: String) throws {}
    func removeCircle(for habitID: UUID) throws {}
    func clearAllCircles() throws {}
}

/// Локальное персистентное хранилище кругов привычек на базе UserDefaults.
final class LocalSocialCircleRepository: SocialCircleRepositoryProtocol, @unchecked Sendable {
    static let defaultStorageKey = "habit_calendar.social_circles_v1"
    static let defaultSeededKey = "habit_calendar.did_seed_demo_circle_v1"
    static let defaultPersonalCodeKey = "habit_calendar.personal_invite_code_v1"

    private struct PresetTemplate {
        let title: String
        let emoji: String
        let theme: HabitThemeToken
    }

    private let lock = NSLock()
    private let userDefaults: UserDefaults
    private let storageKey: String
    private let seededKey: String
    private let personalCodeKey: String

    init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = LocalSocialCircleRepository.defaultStorageKey,
        seededKey: String = LocalSocialCircleRepository.defaultSeededKey,
        personalCodeKey: String = LocalSocialCircleRepository.defaultPersonalCodeKey
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.seededKey = seededKey
        self.personalCodeKey = personalCodeKey
    }

    func fetchCircles() throws -> [HabitCircle] {
        lock.withLock {
            loadCirclesLocked()
        }
    }

    func circle(for habitID: UUID) throws -> HabitCircle? {
        lock.withLock {
            loadCirclesLocked().first { $0.habitID == habitID }
        }
    }

    func friendStoriesToday() throws -> [CircleFriendStory] {
        lock.withLock {
            let circles = loadCirclesLocked()
            let stories = circles.flatMap { circle in
                circle.members
                    .filter { !$0.isCurrentUser }
                    .map { member in
                        CircleFriendStory(
                            memberID: member.id,
                            circleID: circle.id,
                            habitID: circle.habitID,
                            habitTitle: circle.habitTitle,
                            habitEmoji: circle.habitEmoji,
                            displayName: member.displayName,
                            avatarEmoji: member.avatarEmoji,
                            streakDays: member.streakDays,
                            completedToday: member.completedToday,
                            statusNote: member.statusNote,
                            cheersCount: member.cheersCount
                        )
                    }
            }

            return stories.sorted { lhs, rhs in
                if lhs.completedToday != rhs.completedToday {
                    return lhs.completedToday && !rhs.completedToday
                }
                if lhs.streakDays != rhs.streakDays {
                    return lhs.streakDays > rhs.streakDays
                }
                if lhs.displayName != rhs.displayName {
                    return lhs.displayName < rhs.displayName
                }
                return lhs.memberID.uuidString < rhs.memberID.uuidString
            }
        }
    }

    func personalInviteCode() -> String {
        lock.withLock {
            if let existing = userDefaults.string(forKey: personalCodeKey), !existing.isEmpty {
                return existing
            }
            let code = makeRandomCode()
            userDefaults.set(code, forKey: personalCodeKey)
            return code
        }
    }

    func createCircle(for habit: Habit) throws -> HabitCircle {
        try lock.withLock {
            var circles = loadCirclesLocked()
            if let existing = circles.first(where: { $0.habitID == habit.id }) {
                return existing
            }

            let existingCodes = Set(circles.map { $0.inviteCode.uppercased() })
            let inviteCode = makeUniqueInviteCode(excluding: existingCodes, seed: habit.id)
            let currentUser = CircleMember(
                displayName: "Вы",
                avatarEmoji: "🙂",
                completedToday: false,
                streakDays: 0,
                statusNote: "В круге привычки",
                cheersCount: 0,
                isCurrentUser: true
            )

            let created = HabitCircle(
                id: "circle-\(inviteCode.lowercased())-\(habit.id.uuidString.prefix(8).lowercased())",
                habitID: habit.id,
                habitTitle: habit.title,
                habitEmoji: habit.emoji,
                inviteCode: inviteCode,
                createdByCurrentUser: true,
                members: [currentUser]
            )

            circles.append(created)
            try saveCirclesLocked(circles)
            return created
        }
    }

    func joinCircle(codeOrURL: String, today: DayKey) throws -> (circle: HabitCircle, habitTemplate: Habit) {
        guard let code = HabitCircleInviteParser.extractInviteCode(from: codeOrURL) else {
            throw SocialCircleError.invalidInviteCode
        }

        return try lock.withLock {
            var circles = loadCirclesLocked()
            if circles.contains(where: { $0.inviteCode.caseInsensitiveCompare(code) == .orderedSame }) {
                throw SocialCircleError.alreadyJoined
            }

            let preset = presetTemplate(for: code)
            let habitTemplate = Habit(
                title: preset.title,
                emoji: preset.emoji,
                theme: preset.theme,
                goalType: .binary,
                schedule: .daily,
                createdAt: today
            )

            let members = makeJoinedMembers(for: code)
            let circle = HabitCircle(
                id: "circle-\(code.lowercased())-\(UUID().uuidString.prefix(6).lowercased())",
                habitID: habitTemplate.id,
                habitTitle: habitTemplate.title,
                habitEmoji: habitTemplate.emoji,
                inviteCode: code,
                createdByCurrentUser: false,
                members: members
            )

            circles.append(circle)
            try saveCirclesLocked(circles)
            return (circle, habitTemplate)
        }
    }

    func syncLocalCheckIn(habitID: UUID, completedToday: Bool, streakDays: Int) throws {
        try lock.withLock {
            var circles = loadCirclesLocked()
            guard let circleIndex = circles.firstIndex(where: { $0.habitID == habitID }) else {
                return
            }
            guard let memberIndex = circles[circleIndex].members.firstIndex(where: { $0.isCurrentUser }) else {
                return
            }

            circles[circleIndex].members[memberIndex].completedToday = completedToday
            circles[circleIndex].members[memberIndex].streakDays = max(0, streakDays)
            circles[circleIndex].members[memberIndex].statusNote = completedToday
                ? "Отметка за сегодня выполнена ✓"
                : "В круге привычки"

            try saveCirclesLocked(circles)
        }
    }

    func sendCheer(circleID: String, memberID: UUID) throws -> HabitCircle {
        try lock.withLock {
            var circles = loadCirclesLocked()
            guard let circleIndex = circles.firstIndex(where: { $0.id == circleID }) else {
                throw SocialCircleError.circleNotFound
            }
            guard let memberIndex = circles[circleIndex].members.firstIndex(where: { $0.id == memberID }) else {
                throw SocialCircleError.circleNotFound
            }

            circles[circleIndex].members[memberIndex].cheersCount += 1
            try saveCirclesLocked(circles)
            return circles[circleIndex]
        }
    }

    func leaveCircle(id: String) throws {
        try lock.withLock {
            var circles = loadCirclesLocked()
            let initialCount = circles.count
            circles.removeAll { $0.id == id }
            if circles.count != initialCount {
                try saveCirclesLocked(circles)
            }
        }
    }

    func updateHabitMetadata(habitID: UUID, title: String, emoji: String) throws {
        try lock.withLock {
            var circles = loadCirclesLocked()
            var didChange = false
            for index in circles.indices where circles[index].habitID == habitID {
                if circles[index].habitTitle != title || circles[index].habitEmoji != emoji {
                    circles[index].habitTitle = title
                    circles[index].habitEmoji = emoji
                    didChange = true
                }
            }
            if didChange {
                try saveCirclesLocked(circles)
            }
        }
    }

    func removeCircle(for habitID: UUID) throws {
        try lock.withLock {
            var circles = loadCirclesLocked()
            let initialCount = circles.count
            circles.removeAll { $0.habitID == habitID }
            if circles.count != initialCount {
                try saveCirclesLocked(circles)
            }
        }
    }

    func clearAllCircles() throws {
        try lock.withLock {
            let circles = loadCirclesLocked()
            if !circles.isEmpty {
                try saveCirclesLocked([])
            }
        }
    }

    func seedDemoCircleIfNeeded(for habits: [Habit]) throws {
        try lock.withLock {
            guard !userDefaults.bool(forKey: seededKey) else {
                return
            }

            let existing = loadCirclesLocked()
            guard existing.isEmpty else {
                userDefaults.set(true, forKey: seededKey)
                return
            }
            guard !habits.isEmpty else {
                return
            }

            let activeHabits = habits.filter { !$0.isArchived }
            let targetHabit = activeHabits.first(where: { $0.title.localizedCaseInsensitiveContains("Зарядка") })
                ?? activeHabits.first
                ?? habits[0]

            let members: [CircleMember] = [
                CircleMember(
                    displayName: "Вы",
                    avatarEmoji: "🙂",
                    completedToday: false,
                    streakDays: 0,
                    statusNote: "В круге привычки",
                    cheersCount: 0,
                    isCurrentUser: true
                ),
                CircleMember(
                    displayName: "Анна",
                    avatarEmoji: "👩",
                    completedToday: true,
                    streakDays: 12,
                    statusNote: "Сделала 20 минут растяжки утром ☀️",
                    cheersCount: 2,
                    isCurrentUser: false
                ),
                CircleMember(
                    displayName: "Макс",
                    avatarEmoji: "👨",
                    completedToday: true,
                    streakDays: 9,
                    statusNote: "Закрыл зарядку до работы!",
                    cheersCount: 1,
                    isCurrentUser: false
                ),
                CircleMember(
                    displayName: "Оля",
                    avatarEmoji: "🧑",
                    completedToday: false,
                    streakDays: 5,
                    statusNote: "Планирует тренировку вечером",
                    cheersCount: 0,
                    isCurrentUser: false
                )
            ]

            let demoCircle = HabitCircle(
                id: "circle-hc-7k4m-demo",
                habitID: targetHabit.id,
                habitTitle: targetHabit.title,
                habitEmoji: targetHabit.emoji,
                inviteCode: "HC-7K4M",
                createdByCurrentUser: true,
                members: members
            )

            try saveCirclesLocked([demoCircle])
            userDefaults.set(true, forKey: seededKey)
        }
    }

    // MARK: - Private Helpers

    private func loadCirclesLocked() -> [HabitCircle] {
        guard let data = userDefaults.data(forKey: storageKey) else {
            return []
        }
        return (try? JSONDecoder().decode([HabitCircle].self, from: data)) ?? []
    }

    private func saveCirclesLocked(_ circles: [HabitCircle]) throws {
        let data = try JSONEncoder().encode(circles)
        userDefaults.set(data, forKey: storageKey)
    }

    private func makeRandomCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let suffix = String((0..<4).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
        return "HC-\(suffix)"
    }

    private func makeUniqueInviteCode(excluding existingCodes: Set<String>, seed: UUID) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let uuidBytes = withUnsafeBytes(of: seed.uuid) { Array($0) }
        var chars: [Character] = []
        for index in 0..<4 {
            chars.append(alphabet[Int(uuidBytes[index]) % alphabet.count])
        }
        var candidate = "HC-\(String(chars))"
        var attempts = 0
        while existingCodes.contains(candidate) && attempts < 32 {
            attempts += 1
            candidate = makeRandomCode()
        }
        return candidate
    }

    private func presetTemplate(for code: String) -> PresetTemplate {
        switch code.uppercased() {
        case "HC-7K4M":
            return PresetTemplate(title: "Зарядка", emoji: "💪", theme: .coral)
        case "HC-READ":
            return PresetTemplate(title: "Читать 20 страниц", emoji: "📖", theme: .blue)
        case "HC-RUN5":
            return PresetTemplate(title: "Пробежка", emoji: "🏃", theme: .mint)
        default:
            return PresetTemplate(title: "Привычка круга \(code)", emoji: "✨", theme: .violet)
        }
    }

    private func makeJoinedMembers(for code: String) -> [CircleMember] {
        let currentUser = CircleMember(
            displayName: "Вы",
            avatarEmoji: "🙂",
            completedToday: false,
            streakDays: 0,
            statusNote: "Присоединились сегодня",
            cheersCount: 0,
            isCurrentUser: true
        )

        let anna = CircleMember(
            displayName: "Анна",
            avatarEmoji: "👩",
            completedToday: true,
            streakDays: 12,
            statusNote: "Сделала 20 минут растяжки утром ☀️",
            cheersCount: 2,
            isCurrentUser: false
        )

        let max = CircleMember(
            displayName: "Макс",
            avatarEmoji: "👨",
            completedToday: true,
            streakDays: 9,
            statusNote: code == "HC-7K4M" ? "Закрыл зарядку до работы!" : "Отметился ещё утром!",
            cheersCount: 1,
            isCurrentUser: false
        )

        let olya = CircleMember(
            displayName: "Оля",
            avatarEmoji: "🧑",
            completedToday: false,
            streakDays: 5,
            statusNote: "Планирует выполнить вечером",
            cheersCount: 0,
            isCurrentUser: false
        )

        return [currentUser, anna, max, olya]
    }
}
