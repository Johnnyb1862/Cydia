//
//  RepoAccount.swift
//  Cydia
//

import Foundation

/// A signed-in account on one repository, kept between visits so purchases can
/// be made through that repository's account API.
struct RepoAccount: Codable, Hashable, Identifiable {
    var sourceID: UUID
    var name: String
    var username: String
    var token: String
    var refreshToken: String?
    var expiresAt: Date?
    var signedInAt: Date
    var cookies: [String: String] = [:]

    var id: String { sourceID.uuidString }
}
