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
    var usedLabel: String {
        if pct > 0 && pct < 1 { return "<1%" }
        if pct > 99 && pct < 100 { return ">99%" }
        return "\(Int(pct.rounded()))%"
    }
}

struct AccountVM: Identifiable {
    let id: Int               // cswap slot number
    let displayName: String   // email or alias, shown only when requested
    let isActive: Bool
    let needsRelogin: Bool    // usageStatus == "relogin_required"
    let isStale: Bool         // last-good or unverified reading
    let canSwitch: Bool       // false for display-only synthetic rows
    let meters: [MeterVM]     // always ordered 5h, 7d, then scoped by name
    var peak: MeterVM? { meters.max { $0.pct < $1.pct } }
    /// Codex rows from nl-usage include the expected managed-login command.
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
    /// "Pro"), drawn as a tag beside the status. nil = no tag.
    var seatLabel: String? = nil
    var bankedResets: [BankedReset]? = nil
    var readingValidUntil: Date = .distantFuture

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
        bankedResets = try? BankedReset.grouped(box.decode([BankedReset].self, forKey: .bankedResets))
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
        if seconds > 0 && totalMinutes == 0 { return "<1m" }
        if days > 0 { return hours == 0 ? "\(days)d" : "\(days)d \(hours)h" }
        if hours > 0 { return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}

// Wire → view-model: usage ?? lastGoodUsage → isStale; meters ordered 5h,
// 7d, then scoped (sorted by name).
extension MeterVM {
    init?(accountNumber: Int, label: String, wire: CSwapMeter?) {
        guard let wire, let pct = wire.pct, pct.isFinite else { return nil }
        let clampedPct = min(max(pct, 0), 100)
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

        let displayName = email.isEmpty ? (wire.alias ?? "") : email

        let effectiveUsage = wire.usage ?? wire.lastGoodUsage

        let shared = [
            MeterVM(accountNumber: number, label: "5h", wire: effectiveUsage?.fiveHour),
            MeterVM(accountNumber: number, label: "7d", wire: effectiveUsage?.sevenDay)
        ].compactMap { $0 }
        let scoped = (effectiveUsage?.scoped ?? []).compactMap {
            MeterVM(accountNumber: number, label: $0.name ?? "?", wire: $0)
        }.sorted { $0.label < $1.label }

        let age = max(0, wire.usageAgeSeconds ?? 0)
        // Prefer the older estimate when a cached timestamp and age disagree.
        let measured = min(ResetsAtParser.parse(wire.usageFetchedAt) ?? now, now.addingTimeInterval(-age))
        let verified = wire.usageStatus == nil || wire.usageStatus == "ok"
        let codex = number >= 99 || wire.organizationName == "OpenAI Codex"
        self.init(
            id: number,
            displayName: displayName,
            isActive: wire.active ?? false,
            needsRelogin: wire.usageStatus == "relogin_required",
            isStale: wire.usage == nil || !verified,
            canSwitch: wire.switchable ?? (!codex && email != "codex@openai.com"),
            meters: shared + scoped,
            switchArguments: wire.switchArgs,
            isCodex: codex,
            planTier: wire.planTier,
            loginEndsAt: ResetsAtParser.parse(wire.loginEndsAt),
            seatLabel: wire.seatLabel,
            bankedResets: verified && age < 1800 ? wire.usage?.bankedResets : nil,
            readingValidUntil: measured.addingTimeInterval(1800)
        )
    }
}
