import Foundation
import Testing
@testable import CodexAccountSwitcher

@Test func parsesAvailableResetCredits() throws {
    let json = #"{"rateLimits":{"primary":{"usedPercent":40,"windowDurationMins":300,"resetsAt":1900000000},"secondary":{"usedPercent":90,"windowDurationMins":10080,"resetsAt":1900500000},"planType":"plus"},"rateLimitResetCredits":{"availableCount":2,"credits":null}}"#
    let limits = try RateLimitClient.parse(Data(json.utf8), expectedWorkspace: nil)
    #expect(limits.resetCreditsAvailable == 2)
    #expect(limits.canRedeemResetCredit)
}

@Test func missingOrZeroResetCreditsDisableReset() throws {
    let base = #"{"rateLimits":{"primary":{"usedPercent":40,"windowDurationMins":300}}"#
    let none = try RateLimitClient.parse(Data((base + "}").utf8), expectedWorkspace: nil)
    #expect(none.resetCreditsAvailable == nil)
    #expect(!none.canRedeemResetCredit)

    let zero = try RateLimitClient.parse(
        Data((base + #","rateLimitResetCredits":{"availableCount":0,"credits":[]}}"#).utf8), expectedWorkspace: nil
    )
    #expect(zero.resetCreditsAvailable == 0)
    #expect(!zero.canRedeemResetCredit)
}

@Test func localizedLoginMessageIsRecognizedAsLoginRequired() {
    let message = RateLimitError.server("token_expired").errorDescription ?? ""
    #expect(message == AuthenticationMessage.loginRequired)
    #expect(AuthenticationMessage.requiresLogin(message))
}
