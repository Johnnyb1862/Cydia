//
//  RepoAccountAPI.swift
//  Cydia
//

import Foundation

enum RepoAccountError: LocalizedError {
    case unsupported(String)
    case badAnswer(String)
    case notSignedIn

    var errorDescription: String? {
        switch self {
        case .unsupported(let host):
            return "\(host) does not answer an account API, so Cydia cannot sign in to it or buy through it."
        case .badAnswer(let message):
            return message
        case .notSignedIn:
            return "Sign in to the repository first."
        }
    }
}

/// Signs in and buys through a repository's account API. The API lives under
/// `/api/` on the repository, with a token endpoint for the account and a
/// purchase endpoint that answers with the file to download.
enum RepoAccountAPI {
    static func signIn(to source: RepoSource, username: String, password: String) async throws -> RepoAccount {
        guard let base = source.apiBaseURL else {
            throw RepoAccountError.unsupported(source.displayHost)
        }

        let payload = ["username": username, "password": password]
        guard let body = try? JSONEncoder().encode(payload) else {
            throw RepoAccountError.badAnswer("Cydia could not build the sign-in request.")
        }

        let response: HTTPResponse
        do {
            response = try await HTTPClient.shared.post(
                base.appendingPathComponent("auth/token"),
                body: body
            )
        } catch {
            throw RepoAccountError.unsupported(source.displayHost)
        }

        guard response.isSuccess else {
            if let message = message(from: response.data) {
                throw RepoAccountError.badAnswer(message)
            }
            throw RepoAccountError.badAnswer("\(source.displayHost) answered \(response.statusCode).")
        }

        guard let fields = try? JSONSerialization.jsonObject(with: response.data) as? [String: Any],
              let token = (fields["token"] ?? fields["access_token"]) as? String,
              !token.isEmpty else {
            throw RepoAccountError.unsupported(source.displayHost)
        }

        let name = (fields["name"] ?? fields["user"] ?? fields["email"]) as? String ?? username
        let expires = (fields["expires_in"] as? Double).map { Date().addingTimeInterval($0) }

        return RepoAccount(
            sourceID: source.id,
            name: name,
            username: username,
            token: token,
            refreshToken: (fields["refresh_token"] as? String),
            expiresAt: expires,
            signedInAt: Date()
        )
    }

    static func purchase(_ package: DebPackage, source: RepoSource, account: RepoAccount) async throws -> URL {
        guard let base = source.apiBaseURL else {
            throw RepoAccountError.unsupported(source.displayHost)
        }

        let payload = ["package": package.identifier]
        guard let body = try? JSONEncoder().encode(payload) else {
            throw RepoAccountError.badAnswer("Cydia could not build the purchase request.")
        }

        let response = try await HTTPClient.shared.post(
            base.appendingPathComponent("purchases"),
            body: body,
            headers: ["Authorization": "Bearer \(account.token)"]
        )

        guard response.isSuccess else {
            if let message = message(from: response.data) {
                throw RepoAccountError.badAnswer(message)
            }
            throw RepoAccountError.badAnswer("\(source.displayHost) refused the purchase with \(response.statusCode).")
        }

        guard let fields = try? JSONSerialization.jsonObject(with: response.data) as? [String: Any],
              let value = (fields["url"] ?? fields["download"] ?? fields["filename"]) as? String,
              let remote = URL(string: value, relativeTo: base)?.absoluteURL else {
            throw RepoAccountError.badAnswer("The purchase did not name a download.")
        }

        return remote
    }

    private static func message(from data: Data) -> String? {
        guard let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return (fields["error"] ?? fields["message"] ?? fields["detail"]) as? String
    }
}
