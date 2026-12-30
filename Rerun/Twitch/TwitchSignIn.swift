import Foundation

/// Signs in the way TV apps do: show a code, let you approve it on your phone, wait.
/// The app never sees your password.
struct TwitchSignIn {
    struct Code: Decodable, Equatable {
        let device_code: String
        let user_code: String
        let expires_in: Double
        let interval: Double

        /// Opens Twitch's activation page with the code already filled in.
        var url: URL { URL(string: "https://www.twitch.tv/activate?device-code=\(user_code)")! }
    }

    enum Problem: Error {
        case expired
        case refused(String)
    }

    private struct Refusal: Decodable {
        let message: String?
    }

    static func requestCode() async throws -> Code {
        try await post("device", ["scopes": "channel_read user_read"])
    }

    /// Returns a token once you approve the code, or throws `.expired` if you never do.
    static func waitForApproval(of code: Code) async throws -> String {
        struct Token: Decodable { let access_token: String }

        let deadline = Date.now.addingTimeInterval(code.expires_in)
        while Date.now < deadline {
            try await Task.sleep(for: .seconds(max(code.interval, 3)))
            do {
                let token: Token = try await post("token", [
                    "device_code": code.device_code,
                    "scopes": "channel_read user_read",
                    "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                ])
                return token.access_token
            } catch Problem.refused("authorization_pending"), Problem.refused("slow_down") {
                continue
            } catch Problem.refused("invalid device code"), Problem.refused("expired_token") {
                throw Problem.expired
            } catch is URLError {
                continue // A dropped connection shouldn't cost you the code on screen.
            }
        }
        throw Problem.expired
    }

    /// Tells Twitch to forget the token when you sign out.
    static func revoke(_ token: String) async {
        struct Nothing: Decodable {}
        let _: Nothing? = try? await post("revoke", ["token": token])
    }

    private static func post<Payload: Decodable>(_ path: String, _ fields: [String: String]) async throws -> Payload {
        var form = URLComponents()
        form.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "client_id", value: TwitchAPI.ClientID.tv)]

        var request = URLRequest(url: URL(string: "https://id.twitch.tv/oauth2/\(path)")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.percentEncodedQuery.map { Data($0.utf8) }

        let (data, response) = try await TwitchAPI.urlSession.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let reason = try? JSONDecoder().decode(Refusal.self, from: data)
            throw Problem.refused(reason?.message ?? "Twitch didn’t answer")
        }
        return try JSONDecoder().decode(Payload.self, from: data)
    }
}
