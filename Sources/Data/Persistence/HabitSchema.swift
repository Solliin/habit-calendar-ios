import Foundation
import SwiftData

/// Первая версия схемы SwiftData для привычек и отметок выполнения.
enum HabitSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [HabitRecord.self, HabitEntryRecord.self]
    }
}

/// План миграций схемы хранилища привычек.
enum HabitMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [HabitSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
