import Testing
@testable import CodexAccountSwitcher

@Test(arguments: [
    #"failed to fetch codex rate limits: GET https://chatgpt.com/backend-api/wham/usage failed: 401 Unauthorized: content-type=text/plain; body={"error":{"message":"Encountered invalidated oauth token for user, failing request","code":"token_revoked"},"status":401}"#,
    "token_revoked", "token_expired", "invalid_token", "Token has expired",
    "refresh_token_reused", "refresh_token_expired", "refresh_token_invalidated",
    "invalidated oauth token", "401", "Please sign in again"
])
func authenticationFailuresShowOnlyLoginMessage(_ diagnostic: String) {
    #expect(AuthenticationMessage.requiresLogin(diagnostic))
    #expect(RateLimitError.server(diagnostic).errorDescription == "Yenidən login tələb olunur")
}

@Test(arguments: ["500 Internal Server Error", "429 Too Many Requests", "connection timed out", "request id 14012", "refresh_token network timeout"])
func otherFailuresDoNotAskForLoginOrExposeDiagnostics(_ diagnostic: String) {
    #expect(!AuthenticationMessage.requiresLogin(diagnostic))
    #expect(RateLimitError.server(diagnostic).errorDescription == "Limitlər oxunmadı. Bir az sonra yenidən yoxlayın.")
}

@Test func workloadAuthenticationUsesSameShortMessage() {
    #expect(CodexUsageError.authenticationFailed.errorDescription == AuthenticationMessage.loginRequired)
}
