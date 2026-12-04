import Foundation

struct ResetTimeDisplay {
    let timestamp: Double?

    // Codex timestamps are Unix seconds. Missing/invalid values must not appear as 1970 dates.
    private var date: Date? {
        guard let timestamp, timestamp.isFinite, timestamp > 0, timestamp < 253_402_300_800 else { return nil }
        return Date(timeIntervalSince1970: timestamp)
    }

    func remainingText(asOf now: Date) -> String {
        guard let date, now.timeIntervalSince1970.isFinite else { return "Vaxt məlum deyil" }
        let remaining = date.timeIntervalSince(now)
        guard remaining > 0 else { return "Vaxt çatıb — yeniləmə gözlənilir" }
        guard remaining >= 60 else { return "1 dəqiqədən az qalıb" }
        let totalMinutes = Int(remaining / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes / 60) % 24
        let minutes = totalMinutes % 60
        if days > 0 { return "\(days) gün \(hours) saat \(minutes) dəq qalıb" }
        if hours > 0 { return "\(hours) saat \(minutes) dəq qalıb" }
        return "\(minutes) dəq qalıb"
    }

    func absoluteText(timeZone: TimeZone = .autoupdatingCurrent) -> String {
        guard let date else { return "Sıfırlanma vaxtı məlum deyil" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "az_AZ")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "dd.MM.yyyy, HH:mm"
        let offset = timeZone.secondsFromGMT(for: date)
        let zone = String(format: "UTC%@%02d:%02d", offset >= 0 ? "+" : "−",
                          abs(offset) / 3_600, (abs(offset) % 3_600) / 60)
        return "\(formatter.string(from: date)) (\(zone))"
    }
}
