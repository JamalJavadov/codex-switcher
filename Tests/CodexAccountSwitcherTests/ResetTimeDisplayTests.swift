import Foundation
import Testing
@testable import CodexAccountSwitcher

private let resetTestNow = Date(timeIntervalSince1970: 1_788_516_000)

@Test(arguments: [
    (17_880.0, "4 saat 58 dəq qalıb"),
    (344_700.0, "3 gün 23 saat 45 dəq qalıb"),
    (86_400.0, "1 gün 0 saat 0 dəq qalıb"),
    (3_600.0, "1 saat 0 dəq qalıb"),
    (60.0, "1 dəq qalıb"),
    (59.0, "1 dəqiqədən az qalıb"),
    (0.0, "Vaxt çatıb — yeniləmə gözlənilir"),
    (-1_800.0, "Vaxt çatıb — yeniləmə gözlənilir")
])
func countdownKeepsDayHourMinutePrecision(_ input: (Double, String)) {
    let display = ResetTimeDisplay(timestamp: resetTestNow.timeIntervalSince1970 + input.0)
    #expect(display.remainingText(asOf: resetTestNow) == input.1)
}

@Test func countdownAdvancesWithoutFetchingAnotherTimestamp() {
    let display = ResetTimeDisplay(timestamp: resetTestNow.timeIntervalSince1970 + 3_660)
    #expect(display.remainingText(asOf: resetTestNow) == "1 saat 1 dəq qalıb")
    #expect(display.remainingText(asOf: resetTestNow.addingTimeInterval(120)) == "59 dəq qalıb")
}

@Test func resetDateUsesUnixSecondsAndBakuTimeAcrossMidnight() throws {
    let utcDate = try #require(ISO8601DateFormatter().date(from: "2026-09-04T22:30:00Z"))
    let display = ResetTimeDisplay(timestamp: utcDate.timeIntervalSince1970)
    #expect(display.absoluteText(timeZone: try #require(TimeZone(identifier: "Asia/Baku"))) == "05.09.2026, 02:30 (UTC+04:00)")
    #expect(display.absoluteText(timeZone: try #require(TimeZone(secondsFromGMT: 0))) == "04.09.2026, 22:30 (UTC+00:00)")
}

@Test func elapsedCountdownDoesNotChangeWithDSTCalendarDayLength() throws {
    let now = try #require(ISO8601DateFormatter().date(from: "2026-03-08T06:30:00Z"))
    let display = ResetTimeDisplay(timestamp: now.timeIntervalSince1970 + 7_200)
    #expect(display.remainingText(asOf: now) == "2 saat 0 dəq qalıb")
    #expect(display.absoluteText(timeZone: try #require(TimeZone(identifier: "America/New_York"))) == "08.03.2026, 04:30 (UTC−04:00)")
}

@Test(arguments: [0.0, -1.0, Double.nan, Double.infinity, 1_788_516_000_000.0])
func invalidResetDoesNotShowFake1970Date(_ timestamp: Double) {
    let display = ResetTimeDisplay(timestamp: timestamp)
    #expect(display.remainingText(asOf: resetTestNow) == "Vaxt məlum deyil")
    #expect(display.absoluteText() == "Sıfırlanma vaxtı məlum deyil")
}

@Test func fiveHourAndWeeklyResetDatesRemainIndependent() throws {
    let json = #"{"primary":{"usedPercent":5,"windowDurationMins":300,"resetsAt":1788517000},"secondary":{"usedPercent":31,"windowDurationMins":10080,"resetsAt":1788856000}}"#
    struct Windows: Decodable { let primary: RateLimitWindow; let secondary: RateLimitWindow }
    let windows = try JSONDecoder().decode(Windows.self, from: Data(json.utf8))
    #expect(windows.primary.resetDate?.timeIntervalSince1970 == 1_788_517_000)
    #expect(windows.secondary.resetDate?.timeIntervalSince1970 == 1_788_856_000)
    #expect(ResetTimeDisplay(timestamp: windows.primary.resetsAt).remainingText(asOf: resetTestNow) == "16 dəq qalıb")
    #expect(ResetTimeDisplay(timestamp: windows.secondary.resetsAt).remainingText(asOf: resetTestNow) == "3 gün 22 saat 26 dəq qalıb")
}
