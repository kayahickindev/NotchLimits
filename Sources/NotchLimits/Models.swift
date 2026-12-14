import Foundation

// View models — the shared interface the UI codes against.

enum Severity: Equatable {
    case normal, warning, serious, critical

    /// <60 normal, <85 warning, <100 serious, else critical.
    static func `for`(pct: Double) -> Severity {
        if pct < 60 { return .normal }
        if pct < 85 { return .warning }
        if pct < 100 { return .serious }
        return .critical
    }
}

struct MeterVM: Identifiable {
    let id: String            // "\(accountNumber)-\(label)"
    let label: String         // "5h" | "7d" | "Fable"
    let pct: Double           // 0...100, clamped
    let resetsAt: Date?
    var severity: Severity { .for(pct: pct) }
}

struct AccountVM: Identifiable {
    let id: Int               // cswap slot number
    let displayName: String   // the full email address ?? alias
    let email: String
    let isActive: Bool
    let needsRelogin: Bool    // usageStatus == "relogin_required"
    let isStale: Bool         // last-good or unverified reading
    let canSwitch: Bool       // false for display-only synthetic rows
    let meters: [MeterVM]     // always ordered 5h, 7d, then scoped by name
    /// cswap arguments that make this row active; nil = `switch <id> --json`.
    /// Codex rows from nl-usage send `codex switch <n> --json`.
    var switchArguments: [String]? = nil
    /// An OpenAI Codex row from nl-usage (slot 99, or 100 + n per login),
    /// drawn in the panel's Codex column.
    var isCodex = false
    /// nl-usage's grouping hint: "max" | "team" | "codex". A Claude account
    /// with a missing/unknown tier falls into the Max column (see
    /// `UsageStore.maxAccounts`), so a row never vanishes.
    var planTier: String? = nil
    /// When this sign-in ends (about four weeks after it was made). cswap
    /// reports it; past this date the row turns into "relogin needed".
    var loginEndsAt: Date? = nil
    /// Codex rows: the ChatGPT seat behind the login ("Standard", "Premium",
    /// "Pro"), drawn as a tag beside the email. nil = no tag.
    var seatLabel: String? = nil
    var bankedResets: [BankedReset]? = nil
    var resetReadingValidUntil: Date = .distantFuture

    /// The sign-in ends within five days: the row says so instead of its
    /// reset line, so it gets renewed before it dies.
    func loginEndsSoon(now: Date) -> Bool {
        guard let loginEndsAt else { return false }
        return loginEndsAt.timeIntervalSince(now) < 5 * 86_400
    }

}

// Wire schema (cswap list --json, every leaf Optional per spec). Extra live
// fields are unused here; JSONDecoder ignores unknown keys.
struct CSwapListOutput: Decodable, Sendable {
    let schemaVersion: Int?
    let activeAccountNumber: Int?
    let accounts: [CSwapAccount]?
}

struct CSwapAccount: Decodable, Sendable {
    let number: Int?
    let email: String?
    let organizationName: String?
    let alias: String?
    let active: Bool?
    let switchable: Bool?
    let switchArgs: [String]?
    let usageStatus: String?
    let usage: CSwapUsage?
    let lastGoodUsage: CSwapUsage?
    let usageFetchedAt: String?
    let usageAgeSeconds: Double?
    let lastGoodFetchedAt: String?
    let lastGoodAgeSeconds: Double?
    let planTier: String?      // "max" | "team" | "codex"; may be absent
    let loginEndsAt: String?   // ISO 8601; the sign-in's fixed end date, may be absent
    let seatLabel: String?     // Codex rows: "Standard" | "Premium" | "Pro"; may be absent
}

struct CSwapUsage: Decodable, Sendable {
    let fiveHour: CSwapMeter?
    let sevenDay: CSwapMeter?
    let scoped: [CSwapMeter]?
    let bankedResets: [BankedReset]?

    private enum CodingKeys: CodingKey { case fiveHour, sevenDay, scoped, bankedResets }

    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        fiveHour = try box.decodeIfPresent(CSwapMeter.self, forKey: .fiveHour)
        sevenDay = try box.decodeIfPresent(CSwapMeter.self, forKey: .sevenDay)
        scoped = try box.decodeIfPresent([CSwapMeter].self, forKey: .scoped)
        // Bad or missing optional metadata cannot blank a healthy quota panel.
        bankedResets = try? box.decode([BankedReset].self, forKey: .bankedResets)
    }
}

struct CSwapMeter: Decodable, Sendable {
    let pct: Double?
    let resetsAt: String?
    let countdown: String?
    let clock: String?
    let name: String?          // present on scoped meters only
}

// ISO8601 with fractional seconds and offset; retry without fractional on
// failure. Fresh formatter instances per call — no shared mutable statics.
enum ResetsAtParser {
    static func parse(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: raw) {
            return date
        }
        let withoutFractional = ISO8601DateFormatter()
        withoutFractional.formatOptions = [.withInternetDateTime]
        return withoutFractional.date(from: raw)
    }
}

/// Shared "2d 16h" / "3h 30m" / "12m" formatting — computed live from a
/// `resetsAt` date, never from cswap's cached countdown string. One
/// implementation for the footer, the account row's countdown line, and
/// anywhere else a reset needs to read as relative time.
enum Countdown {
    static func string(until resetsAt: Date, now: Date) -> String {
        let seconds = max(0, resetsAt.timeIntervalSince(now))
        let totalMinutes = Int(seconds / 60)
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes / 60) % 24
        let minutes = totalMinutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}

// Wire → view-model: usage ?? lastGoodUsage → isStale; meters ordered 5h,
// 7d, then scoped (sorted by name).
extension MeterVM {
    init(accountNumber: Int, label: String, wire: CSwapMeter) {
        let clampedPct = min(max(wire.pct ?? 0, 0), 100)
        self.init(
            id: "\(accountNumber)-\(label)",
            label: label,
            pct: clampedPct,
            resetsAt: ResetsAtParser.parse(wire.resetsAt)
        )
    }
}

extension AccountVM {
    /// Returns nil when the account has no usable slot number — cswap always
    /// sends one, but every leaf is optional per spec, so we guard it.
    init?(wire: CSwapAccount, now: Date = Date()) {
        guard let number = wire.number else { return nil }
        let email = wire.email ?? ""

        // Every row is named by the email on the login; the alias is only a
        // fallback for a row without one.
        let displayName = email.isEmpty ? (wire.alias ?? "") : email

        let effectiveUsage = wire.usage ?? wire.lastGoodUsage

        var meters: [MeterVM] = []
        if let fiveHour = effectiveUsage?.fiveHour, fiveHour.pct != nil {
            meters.append(MeterVM(accountNumber: number, label: "5h", wire: fiveHour))
        }
        if let sevenDay = effectiveUsage?.sevenDay, sevenDay.pct != nil {
            meters.append(MeterVM(accountNumber: number, label: "7d", wire: sevenDay))
        }
        if let scoped = effectiveUsage?.scoped {
            for meter in scoped.filter({ $0.pct != nil }).sorted(by: { ($0.name ?? "") < ($1.name ?? "") }) {
                meters.append(MeterVM(accountNumber: number, label: meter.name ?? "?", wire: meter))
            }
        }

        let age = max(0, wire.usageAgeSeconds ?? 0)
        // Prefer the older estimate when a cached timestamp and age disagree.
        let measured = min(ResetsAtParser.parse(wire.usageFetchedAt) ?? now, now.addingTimeInterval(-age))
        let verified = wire.usageStatus == nil || wire.usageStatus == "ok"
        self.init(
            id: number,
            displayName: displayName,
            email: email,
            isActive: wire.active ?? false,
            needsRelogin: wire.usageStatus == "relogin_required",
            isStale: wire.usage == nil || !verified,
            canSwitch: wire.switchable ?? (email != "codex@openai.com"),
            meters: meters,
            switchArguments: wire.switchArgs,
            isCodex: number >= 99 || wire.organizationName == "OpenAI Codex",
            planTier: wire.planTier,
            loginEndsAt: ResetsAtParser.parse(wire.loginEndsAt),
            seatLabel: wire.seatLabel,
            bankedResets: verified && age < 1800 ? wire.usage?.bankedResets : nil,
            resetReadingValidUntil: measured.addingTimeInterval(1800)
        )
    }
}
