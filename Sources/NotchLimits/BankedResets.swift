import Foundation

/// One group of unused grants. A full reset is one grant even if it covers
/// multiple windows. No redemption identifier reaches the app.
struct BankedReset: Decodable, Sendable {
    enum Kind: String, CaseIterable {
        case session, weekly, full, fable, unknown

        var name: String {
            switch self {
            case .session: "5h"
            case .weekly: "weekly"
            case .full: "full"
            case .fable: "Fable"
            case .unknown: "unspecified"
            }
        }
    }

    let kind: Kind
    let count: Int
    let expiry: Date?
    let paused: Bool

    private enum CodingKeys: CodingKey { case kind, count, expiresAt, paused }

    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try box.decodeIfPresent(String.self, forKey: .kind)
        kind = raw.flatMap(Kind.init) ?? .unknown
        count = try box.decode(Int.self, forKey: .count)
        guard (1...1_000_000).contains(count) else {
            throw DecodingError.dataCorruptedError(forKey: .count, in: box, debugDescription: "Invalid grant quantity")
        }
        let date = try box.decodeIfPresent(String.self, forKey: .expiresAt)
        expiry = ResetsAtParser.parse(date)
        if date != nil && expiry == nil {
            throw DecodingError.dataCorruptedError(forKey: .expiresAt, in: box, debugDescription: "Invalid expiry")
        }
        paused = try box.decodeIfPresent(Bool.self, forKey: .paused) ?? false
    }
}

struct ResetSummary {
    let grants: [BankedReset]
    var count: Int { grants.reduce(0) { $0 + $1.count } }
    var paused: Int { grants.filter(\.paused).reduce(0) { $0 + $1.count } }
    var nextExpiry: Date? { grants.compactMap(\.expiry).min() }

    var singleKind: BankedReset.Kind? {
        guard let first = grants.first, grants.allSatisfy({ $0.kind == first.kind }) else { return nil }
        return first.kind
    }

    var title: String {
        guard let singleKind, singleKind != .unknown else { return "\(count) banked" }
        let kind = singleKind == .session ? "session" : singleKind.name
        return "\(count) \(kind) reset\(count == 1 ? "" : "s")"
    }

    var breakdown: String {
        BankedReset.Kind.allCases.compactMap { kind -> String? in
            let quantity = grants.filter { $0.kind == kind }.reduce(0) { $0 + $1.count }
            guard quantity > 0 else { return nil }
            return "\(quantity)\(kind == .session ? " × " : " ")\(kind.name)"
        }.joined(separator: " · ")
    }

    var detail: String {
        if grants.isEmpty { return "No banked resets" }
        let lines = grants.sorted { ($0.expiry ?? .distantFuture) < ($1.expiry ?? .distantFuture) }.map { grant in
            var line = "\(grant.count) × \(grant.kind.name)"
            if grant.paused { line += " (paused)" }
            if let expiry = grant.expiry {
                line += " · \(grant.count == 1 ? "expires" : "expire") \(expiry.formatted(date: .abbreviated, time: .shortened))"
            }
            return line
        }
        return (["\(count) banked reset\(count == 1 ? "" : "s")"] + lines).joined(separator: "\n")
    }
}

extension AccountVM {
    /// A stale window can still be drawn, but an old reset may have been
    /// spent elsewhere. Never roll an unconfirmed balance into a total.
    func resetSummary(now: Date) -> ResetSummary? {
        guard let bankedResets, !isStale, !needsRelogin,
              now < resetReadingValidUntil else { return nil }
        return ResetSummary(grants: bankedResets.filter { ($0.expiry ?? .distantFuture) > now })
    }
}

struct BankedTotal {
    let count: Int
    let unknown: Int

    init(accounts: [AccountVM], now: Date) {
        let summaries = accounts.compactMap { $0.resetSummary(now: now) }
        count = summaries.reduce(0) { $0 + $1.count }
        unknown = accounts.count - summaries.count
    }

    var label: String { "\(count)\(unknown > 0 ? "+" : "") banked" }
}
