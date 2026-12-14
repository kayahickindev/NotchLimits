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
        return ["switch", String(id), "--json"]
    }

    func eligible(at now: Date) -> Bool {
        hasFreshUsage(at: now) && (isActive || switchCommand(at: now) != nil)
    }

    /// A full model-specific meter only blocks that model. A full shared
    /// session or weekly meter rules the account out for ordinary use.
    func hasRoom(at now: Date) -> Bool {
        eligible(at: now)
            && (weekly?.remaining ?? 0) > 0 && (session?.remaining ?? 100) > 0
    }
}

enum CapacityOrder: String, CaseIterable {
    case weekly, banked, original
}

/// The same time and accounts drive the lead recommendation and the rows.
struct DashboardColumn {
    let accounts: [AccountVM]
    let now: Date

    var leader: AccountVM? {
        ordered(by: .weekly).first { $0.hasRoom(at: now) }
    }

    private func rank(_ row: AccountVM) -> Int {
        if !row.hasFreshUsage(at: now) { return 3 }
        if !row.eligible(at: now) { return 2 }
        return row.hasRoom(at: now) ? 0 : 1
    }

    func ordered(by order: CapacityOrder) -> [AccountVM] {
        if order == .original { return accounts }
        return accounts.sorted { a, b in
            if order == .banked {
                // Keep pinned and unverified logins below the movable ones.
                let left = max(1, rank(a)), right = max(1, rank(b))
                if left != right { return left < right }
                let x = a.resetSummary(now: now)?.count ?? -1
                let y = b.resetSummary(now: now)?.count ?? -1
                if x != y { return x > y }
            }
            let left = rank(a), right = rank(b)
            if left != right { return left < right }
            let lhs = a.weekly?.remaining ?? -1, rhs = b.weekly?.remaining ?? -1
            if lhs != rhs { return lhs > rhs }
            return a.isActive && !b.isActive
        }
    }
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
    enum Mode: String { case capacity, resets }

    var mode: Mode = .capacity
    var order: CapacityOrder = .weekly
    var range: ResetRange = .all
    var privateMode = true

    func errorText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        // Failed switches can include the address or a local path.
        return privateMode ? "Account update failed. Refresh to retry." : raw
    }
}

extension DashboardPreferences {
    static func load(from defaults: UserDefaults = .standard) -> Self {
        Self(mode: Mode(rawValue: defaults.string(forKey: "dashboardMode") ?? "") ?? .capacity,
             order: CapacityOrder(rawValue: defaults.string(forKey: "capacityOrder") ?? "") ?? .weekly,
             range: ResetRange(rawValue: defaults.string(forKey: "resetRange") ?? "") ?? .all,
             privateMode: !defaults.bool(forKey: "showEmails"))
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(!privateMode, forKey: "showEmails")
        defaults.set(mode.rawValue, forKey: "dashboardMode")
        defaults.set(order.rawValue, forKey: "capacityOrder")
        // Time filters apply only to this visit. A future open should
        // never appear to have no banked resets because of an old filter.
    }
}
