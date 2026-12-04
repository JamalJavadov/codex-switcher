import Foundation

enum AuthenticationMessage {
    static let loginRequired = "Yenidən login tələb olunur"

    /// Classify diagnostics internally; never show token data or server payloads in the UI.
    static func requiresLogin(_ diagnostic: String) -> Bool {
        let text = diagnostic.lowercased()
        // Errors already classified upstream arrive as the localized message itself.
        if text.contains(loginRequired.lowercased()) { return true }
        let markers = [
            "token_revoked", "token_expired", "token_invalidated", "invalid_token",
            "expired token", "token has expired", "token is expired", "token expired",
            "invalidated oauth token", "invalid oauth token", "invalid access token",
            "refresh_token_expired", "refresh_token_reused", "refresh_token_invalidated",
            "refresh token has expired", "refresh token has already been used",
            "unauthorized", "not authenticated", "authentication required",
            "please log in again", "please login again", "please sign in again"
        ]
        return markers.contains(where: text.contains)
            || text.range(of: #"\b401\b"#, options: .regularExpression) != nil
    }
}
