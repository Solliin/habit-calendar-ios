import Foundation

/// Участник общего круга привычки.
struct CircleMember: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var displayName: String
    var avatarEmoji: String
    var completedToday: Bool
    var streakDays: Int
    var statusNote: String
    var cheersCount: Int
    var isCurrentUser: Bool

    init(
        id: UUID = UUID(),
        displayName: String,
        avatarEmoji: String,
        completedToday: Bool,
        streakDays: Int,
        statusNote: String,
        cheersCount: Int = 0,
        isCurrentUser: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.avatarEmoji = avatarEmoji
        self.completedToday = completedToday
        self.streakDays = streakDays
        self.statusNote = statusNote
        self.cheersCount = cheersCount
        self.isCurrentUser = isCurrentUser
    }
}

/// Общий круг для совместного ведения привычки с друзьями.
struct HabitCircle: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let habitID: UUID
    var habitTitle: String
    var habitEmoji: String
    let inviteCode: String
    let createdByCurrentUser: Bool
    var members: [CircleMember]
}

/// Карточка истории/статуса друга в общем круге.
struct CircleFriendStory: Identifiable, Hashable, Sendable {
    var id: UUID { memberID }
    let memberID: UUID
    let circleID: String
    let habitID: UUID
    let habitTitle: String
    let habitEmoji: String
    let displayName: String
    let avatarEmoji: String
    let streakDays: Int
    let completedToday: Bool
    let statusNote: String
    let cheersCount: Int
}

/// Парсер и генератор инвайт-кодов и deep link ссылок для кругов.
enum HabitCircleInviteParser {
    private static let deepLinkPrefix = "habitcalendar://"

    static func extractInviteCode(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.lowercased().hasPrefix(deepLinkPrefix) {
            guard let components = URLComponents(string: trimmed) else {
                return nil
            }
            if let queryCode = components.queryItems?
                .first(where: { $0.name.lowercased() == "code" })?
                .value {
                return validatedCode(queryCode)
            }
            let pathSegments = components.path
                .split(separator: "/")
                .map(String.init)
            if let lastSegment = pathSegments.last {
                return validatedCode(lastSegment)
            }
            return nil
        }

        return validatedCode(trimmed)
    }

    static func makeInviteURL(code: String) -> String {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return "habitcalendar://join/\(normalized)"
    }

    private static func validatedCode(_ candidate: String) -> String? {
        let uppercased = candidate
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        guard (4...16).contains(uppercased.count) else {
            return nil
        }

        var alphanumericCount = 0
        for character in uppercased {
            let isAsciiUpper = character.isASCII && ("A"..."Z").contains(character)
            let isAsciiDigit = character.isASCII && ("0"..."9").contains(character)
            if isAsciiUpper || isAsciiDigit {
                alphanumericCount += 1
            } else if character != "-" {
                return nil
            }
        }

        guard alphanumericCount >= 2 else {
            return nil
        }

        return uppercased
    }
}
