//
//  HTTPClient.swift
//  Cydia
//

import Foundation

struct HTTPResponse {
    var data: Data
    var statusCode: Int
    var headers: [String: String]
    var finalURL: URL

    var isSuccess: Bool { (200...299).contains(statusCode) }
}

enum HTTPError: LocalizedError {
    case invalidURL
    case badStatus(Int, URL)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "That is not a valid address."
        case .badStatus(let code, let url):
            return "\(url.host() ?? url.absoluteString) answered \(code)."
        case .transport(let message):
            return message
        }
    }
}

final class HTTPClient {
    static let shared = HTTPClient()

    private let session: URLSession

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 150
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = [
            "User-Agent": HTTPClient.userAgent,
            "Accept": "*/*"
        ]
        session = URLSession(configuration: configuration)
    }

    static var userAgent: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let ios = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        return "Cydia/1.1.37 (iPhone; iOS \(ios)) Telesphoreo APT-HTTP/1.0.592"
    }

    func get(
        _ url: URL,
        timeout: TimeInterval = 30,
        headers: [String: String] = [:]
    ) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw HTTPError.transport("The server did not answer over HTTP.")
            }
            var headers: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                if let key = key as? String, let value = value as? String {
                    headers[key.lowercased()] = value
                }
            }
            return HTTPResponse(data: data, statusCode: http.statusCode, headers: headers, finalURL: http.url ?? url)
        } catch let error as HTTPError {
            throw error
        } catch {
            throw HTTPError.transport(error.localizedDescription)
        }
    }

    func post(
        _ url: URL,
        body: Data,
        headers: [String: String] = [:],
        timeout: TimeInterval = 30
    ) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw HTTPError.transport("The server did not answer over HTTP.")
            }
            var fields: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                if let key = key as? String, let value = value as? String {
                    fields[key.lowercased()] = value
                }
            }
            return HTTPResponse(data: data, statusCode: http.statusCode, headers: fields, finalURL: http.url ?? url)
        } catch let error as HTTPError {
            throw error
        } catch {
            throw HTTPError.transport(error.localizedDescription)
        }
    }

    func exists(_ url: URL) async -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 12
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return (200...299).contains(http.statusCode)
        } catch {
            return false
        }
    }
}
