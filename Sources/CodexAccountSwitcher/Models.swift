import Foundation

struct AccountProfile: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var accountLabel: String
    var profileDescription: String?
    var colorHex: String
    let createdAt: Date
    var lastActivatedAt: Date?
    var lastKnownPlanType: String?
    var planStartedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        accountLabel: String,
        profileDescription: String? = nil,
        colorHex: String,
        createdAt: Date = Date(),
        lastActivatedAt: Date? = nil,
        lastKnownPlanType: String? = nil,
        planStartedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.accountLabel = accountLabel
        self.profileDescription = profileDescription
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.lastActivatedAt = lastActivatedAt
        self.lastKnownPlanType = lastKnownPlanType
        self.planStartedAt = planStartedAt
    }

    var cachedPlan: AccountPlan? {
        AccountPlan(apiValue: lastKnownPlanType)
    }

    func daysInSystem(asOf date: Date = Date(), calendar: Calendar = .current) -> Int {
        Self.days(from: createdAt, to: date, calendar: calendar)
    }

    func daysOnCurrentPlan(asOf date: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard cachedPlan != nil else { return nil }
        return Self.days(from: planStartedAt ?? createdAt, to: date, calendar: calendar)
    }

    mutating func recordPlan(_ apiValue: String?, observedAt: Date) {
        guard let apiValue,
              let detectedPlan = AccountPlan(apiValue: apiValue) else {
            return
        }

        let previousPlan = cachedPlan
        lastKnownPlanType = apiValue
        if previousPlan == nil {
            planStartedAt = createdAt
        } else if previousPlan != detectedPlan {
            planStartedAt = observedAt
        } else if planStartedAt == nil {
            planStartedAt = createdAt
        }
    }

    private static func days(from start: Date, to end: Date, calendar: Calendar) -> Int {
        let startOfFirstDay = calendar.startOfDay(for: start)
        let startOfLastDay = calendar.startOfDay(for: end)
        return max(0, calendar.dateComponents([.day], from: startOfFirstDay, to: startOfLastDay).day ?? 0)
    }
}

struct CodexAccountIdentity: Equatable, Sendable {
    struct Key: Hashable, Sendable {
        let workspace: String
        let user: String
    }

    let stableID: String?
    let email: String?
    var userID: String? = nil

    var key: Key? {
        guard let stableID, let userID else { return nil }
        return Key(workspace: stableID, user: userID)
    }

    func matches(_ other: CodexAccountIdentity) -> Bool {
        guard let key else { return false }
        return key == other.key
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
    let windowDurationMins: Int?
    let resetsAt: Double?

    var remainingPercent: Double {
        min(100, max(0, 100 - usedPercent))
    }

    var resetDate: Date? {
        guard let resetsAt, resetsAt.isFinite, resetsAt > 0, resetsAt < 253_402_300_800 else { return nil }
        return Date(timeIntervalSince1970: resetsAt)
    }

    var durationLabel: String {
        guard let windowDurationMins, windowDurationMins > 0 else { return "Müddət məlum deyil" }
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
    var ordinaryUsageAllowed: Bool? = nil
    /// Earned rate-limit reset credits (for example weekly resets); `nil` when the backend did not report them.
    var resetCreditsAvailable: Int? = nil

    var canRedeemResetCredit: Bool {
        (resetCreditsAvailable ?? 0) > 0
    }

    var plan: AccountPlan? {
        AccountPlan(apiValue: planType)
    }

    var fiveHourWindow: RateLimitWindow? {
        if primary?.windowDurationMins == 300 { return primary }
        if secondary?.windowDurationMins == 300 { return secondary }
        return nil
    }

    var canUseOrdinaryQuota: Bool {
        ordinaryUsageAllowed != false && ![primary, secondary].compactMap { $0 }.contains {
            $0.windowDurationMins != 300 && $0.usedPercent >= 100
        }
    }
}

struct LimitConsumptionResult: Equatable, Sendable {
    let beforeUsedPercent: Double
    let afterUsedPercent: Double
    let requestedIncrease: Double
    let workloadCount: Int

    var actualIncrease: Double {
        max(0, afterUsedPercent - beforeUsedPercent)
    }

    var reachedTarget: Bool {
        actualIncrease + 0.000_001 >= requestedIncrease
    }
}

enum AccountPlan: Equatable, Sendable {
    case free
    case plus
    case pro
    case other(String)

    init?(apiValue: String?) {
        guard let apiValue else { return nil }
        let normalized = apiValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        switch normalized {
        case "free":
            self = .free
        case "plus":
            self = .plus
        case "pro":
            self = .pro
        case "go":
            self = .other("Go")
        case "prolite", "pro_lite":
            self = .other("Pro Lite")
        case "team":
            self = .other("Team")
        case "self_serve_business_usage_based", "business":
            self = .other("Business")
        case "enterprise_cbp_usage_based", "enterprise":
            self = .other("Enterprise")
        case "edu":
            self = .other("Edu")
        case "", "unknown":
            return nil
        default:
            self = .other(apiValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    var displayName: String {
        switch self {
        case .free: "Free"
        case .plus: "Plus"
        case .pro: "Pro"
        case .other(let name): name
        }
    }
}

enum UsageLoadState: Equatable, Sendable {
    case loading
    case loaded(AccountRateLimits)
    case unavailable(String)
    case stale(AccountRateLimits, String)
}

enum ProfileColor: String, CaseIterable, Identifiable {
    case blue = "4F7CFF"
    case indigo = "6366F1"
    case violet = "8B5CF6"
    case purple = "A855F7"
    case pink = "EC4899"
    case rose = "F43F5E"
    case red = "EF4444"
    case orange = "F97316"
    case amber = "F59E0B"
    case emerald = "10B981"
    case green = "22C55E"
    case cyan = "06B6D4"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blue: "Mavi"
        case .indigo: "İndiqo"
        case .violet: "Bənövşəyi"
        case .purple: "Tünd bənövşəyi"
        case .pink: "Çəhrayı"
        case .rose: "Mərcan"
        case .red: "Qırmızı"
        case .orange: "Narıncı"
        case .amber: "Kəhrəba"
        case .emerald: "Zümrüd"
        case .green: "Yaşıl"
        case .cyan: "Firuzəyi"
        }
    }

    static func isValid(hex: String) -> Bool {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6 else { return false }
        var value: UInt64 = 0
        return Scanner(string: cleaned).scanHexInt64(&value)
    }
}
