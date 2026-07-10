import Foundation

struct AccountProfile: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var accountLabel: String
    var colorHex: String
    let createdAt: Date
    var lastActivatedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        accountLabel: String,
        colorHex: String,
        createdAt: Date = Date(),
        lastActivatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.accountLabel = accountLabel
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.lastActivatedAt = lastActivatedAt
    }
}

struct PersistedState: Codable, Equatable, Sendable {
    var profiles: [AccountProfile] = []
    var activeProfileID: UUID?
}

struct AppNotice: Identifiable {
    enum Kind {
        case information
        case error
    }

    let id = UUID()
    let title: String
    let message: String
    let kind: Kind
}

struct RateLimitWindow: Codable, Equatable, Sendable {
    let usedPercent: Double
    let windowDurationMins: Int
    let resetsAt: Double

    var remainingPercent: Double {
        min(100, max(0, 100 - usedPercent))
    }

    var resetDate: Date {
        Date(timeIntervalSince1970: resetsAt)
    }

    var durationLabel: String {
        switch windowDurationMins {
        case 60:
            return "1 saat"
        case 300:
            return "5 saat"
        case 1_440:
            return "1 gün"
        case 10_080:
            return "1 həftə"
        default:
            if windowDurationMins % 10_080 == 0 {
                return "\(windowDurationMins / 10_080) həftə"
            }
            if windowDurationMins % 1_440 == 0 {
                return "\(windowDurationMins / 1_440) gün"
            }
            if windowDurationMins % 60 == 0 {
                return "\(windowDurationMins / 60) saat"
            }
            return "\(windowDurationMins) dəqiqə"
        }
    }
}

struct AccountRateLimits: Equatable, Sendable {
    let primary: RateLimitWindow?
    let secondary: RateLimitWindow?
    let planType: String?
    let fetchedAt: Date
}

enum UsageLoadState: Equatable, Sendable {
    case loading
    case loaded(AccountRateLimits)
    case unavailable(String)
}

enum ProfileColor: String, CaseIterable, Identifiable {
    case blue = "4F7CFF"
    case violet = "8B5CF6"
    case pink = "EC4899"
    case orange = "F97316"
    case green = "22C55E"
    case cyan = "06B6D4"

    var id: String { rawValue }
}
