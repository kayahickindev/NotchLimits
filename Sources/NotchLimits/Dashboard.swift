import Foundation

extension AccountVM {
    var weekly: MeterVM? { meters.first { $0.label == "7d" } }
    var session: MeterVM? { meters.first { $0.label == "5h" } }

    func requiresSignIn(at now: Date) -> Bool {
        needsRelogin || (loginEndsAt ?? .distantFuture) <= now
    }

    func hasFreshUsage(at now: Date) -> Bool {
        !isStale && !requiresSignIn(at: now) && now < readingValidUntil
    }

    /// Both the button and the store check the same command. A synthetic
    /// Codex slot can never fall through to a Claude switch.
    func switchCommand(at now: Date) -> [String]? {
        guard canSwitch, !isActive, !requiresSignIn(at: now), id > 0 else { return nil }
        if isCodex {
            guard id > 100, switchArguments == ["codex", "switch", String(id - 100), "--json"] else { return nil }
            return switchArguments
        }
        // A business seat carries cswap's explicit opt-in; other Claude rows
        // send no arguments. Anything else is refused.
        if let switchArguments {
            return switchArguments == ["switch", String(id), "--include-business", "--json"] ? switchArguments : nil
        }
        return ["switch", String(id), "--json"]
    }
}

/// The visible accounts stay in the reader's plan and seat order. Only
/// the separate Resets view sorts entries by their expiration time.
struct DashboardColumn {
    let accounts: [AccountVM]
    let now: Date
}

enum ResetRange: String, CaseIterable {
    case all, day, week

    func includes(_ expiry: Date?, now: Date) -> Bool {
        if self == .all { return true }
        guard let expiry, expiry > now else { return false }
        return expiry.timeIntervalSince(now) <= (self == .day ? 1 : 7) * 86_400
    }
}

struct ResetEvent: Identifiable {
    struct ID: Hashable {
        let account: Int
        let grant: BankedReset.Key
    }

    let account: AccountVM
    let grant: BankedReset
    var id: ID { ID(account: account.id, grant: grant.key) }
}

extension DashboardColumn {
    func events(in range: ResetRange) -> [ResetEvent] {
        accounts.flatMap { row -> [ResetEvent] in
            let grants = row.resetSummary(now: now)?.grants ?? []
            return grants.filter { range.includes($0.expiry, now: now) }.map { ResetEvent(account: row, grant: $0) }
        }
        .sorted { ($0.grant.expiry ?? .distantFuture) < ($1.grant.expiry ?? .distantFuture) }
    }
}

extension ResetEvent {
    enum Comparison { case expiryFirst, refillFirst, simultaneous, unavailable }

    struct Refill {
        let label: String
        let date: Date
    }

    /// A full grant can restore multiple limits. Compare the longer shared
    /// allowance when present, and name the actual window in the timeline.
    func refill(at now: Date) -> Refill? {
        let meter: MeterVM?
        switch grant.kind {
        case .weekly: meter = account.weekly
        case .session: meter = account.session
        case .fable:
            meter = account.meters.first { $0.label.lowercased() == "fable" } ?? account.weekly
        case .full: meter = account.weekly ?? account.session
        case .unknown: meter = nil
        }
        guard let meter, let date = meter.resetsAt, date > now else { return nil }
        return Refill(label: meter.label, date: date)
    }

    func comparison(at now: Date) -> Comparison {
        guard let expiry = grant.expiry, let refill = refill(at: now) else { return .unavailable }
        if expiry == refill.date { return .simultaneous }
        return expiry < refill.date ? .expiryFirst : .refillFirst
    }
}

extension AccountVM {
    func name(privateMode: Bool) -> String {
        if !privateMode, !displayName.isEmpty { return displayName }
        if isCodex && id == 99 { return "Codex" }
        let slot = isCodex && id > 100 ? id - 100 : id
        return (isCodex ? "Codex " : "Claude ") + String(format: "%02d", slot)
    }
}

struct DashboardPreferences: Equatable {
    enum Mode: String { case accounts, resets }

    var mode: Mode = .accounts
    var range: ResetRange = .all
    var privateMode = false

    // Slot numbers can be reused. A replacement login must never inherit
    // the old one's open detail or a temporary email reveal.
    struct Login: Hashable {
        let slot: Int
        let name: String
        init(_ account: AccountVM) {
            slot = account.id
            name = account.displayName
        }
    }

    private(set) var expanded = Set<Login>()
    private(set) var revealed = Set<Login>()
    // Persist only explicit hides, keyed by slot. A temporary reveal while
    // sharing the screen lasts until the panel closes.
    private(set) var hiddenSlots = Set<Int>()

    func isExpanded(_ account: AccountVM) -> Bool {
        expanded.contains(Login(account))
    }

    mutating func toggleDetails(for account: AccountVM) {
        expanded.formSymmetricDifference([Login(account)])
    }

    func hidesEmail(for account: AccountVM) -> Bool {
        privateMode ? !revealed.contains(Login(account)) : hiddenSlots.contains(account.id)
    }

    func name(for account: AccountVM) -> String {
        account.name(privateMode: hidesEmail(for: account))
    }

    mutating func toggleEmail(for account: AccountVM) {
        if privateMode {
            revealed.formSymmetricDifference([Login(account)])
        } else {
            hiddenSlots.formSymmetricDifference([account.id])
        }
    }

    var allHidden: Bool { privateMode && revealed.isEmpty }

    mutating func toggleAllEmails() {
        privateMode = !allHidden
        hiddenSlots.removeAll()
        revealed.removeAll()
    }

    func errorText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        // Failed switches can include the address or a local path.
        return privateMode || !hiddenSlots.isEmpty ? "Account update failed. Refresh to retry." : raw
    }
}

extension DashboardPreferences {
    static func load(from defaults: UserDefaults = .standard) -> Self {
        Self(mode: Mode(rawValue: defaults.string(forKey: "dashboardMode") ?? "") ?? .accounts,
             range: ResetRange(rawValue: defaults.string(forKey: "resetRange") ?? "") ?? .all,
             privateMode: defaults.object(forKey: "showEmails") != nil && !defaults.bool(forKey: "showEmails"),
             hiddenSlots: Set(defaults.array(forKey: "hiddenAccountSlots") as? [Int] ?? []))
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(!privateMode, forKey: "showEmails")
        defaults.set(mode.rawValue, forKey: "dashboardMode")
        defaults.set(hiddenSlots.sorted(), forKey: "hiddenAccountSlots")
        // Time filters apply only to this visit. A future open should
        // never appear to have no banked resets because of an old filter.
    }
}
