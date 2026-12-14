import Foundation
import Testing
@testable import NotchLimits

private let clock = Date(timeIntervalSince1970: 1_800_000_000)

private func login(_ slot: Int, used: Int, extra: String = "", flags: String = "") throws -> AccountVM {
    let json = """
    {"number":\(slot), "email":"real\(slot)@example.com", "alias":"real alias",
     "usage":{"sevenDay":{"pct":\(used),"resetsAt":"2027-01-16T08:00:00Z"}\(extra)}\(flags)}
    """
    let wire = try JSONDecoder().decode(CSwapAccount.self, from: Data(json.utf8))
    return try #require(AccountVM(wire: wire, now: clock))
}

@Test func ranksUsableWeeklyCapacityWithoutPromotingPinnedOrLockedAccounts() throws {
    let rows = try [
        login(101, used: 1, flags: #","switchable":false,"seatLabel":"Pro""#),
        login(102, used: 2, flags: #","usageStatus":"relogin_required""#),
        login(103, used: 20, flags: #","active":true,"switchable":false"#),
        login(104, used: 8, extra: #","fiveHour":{"pct":100}"#,
              flags: #","switchable":true,"switchArgs":["codex","switch","4","--json"]"#),
        login(105, used: 30, flags: #","switchable":true,"switchArgs":["codex","switch","5","--json"]"#)
    ]
    let column = DashboardColumn(accounts: rows, now: clock)
    #expect(column.leader?.id == 103)
    #expect(column.leader?.weekly?.remaining == 80)
    #expect(column.ordered(by: .weekly).map(\.id) == [103, 105, 104, 101, 102])
}

@Test func incompleteOrStaleReadingsNeverInventCapacity() throws {
    let wire = try JSONDecoder().decode(CSwapAccount.self, from: Data(#"{"number":1,"usage":{"sevenDay":{},"fiveHour":{"pct":42}}}"#.utf8))
    let missing = try #require(AccountVM(wire: wire, now: clock))
    let expired = try login(2, used: 0, flags: #","usageAgeSeconds":1810"#)
    let foreign = try login(3, used: 0, flags: #","usageStatus":"foreign_credential""#)
    let rows = [missing, expired, foreign]
    #expect(missing.weekly == nil)
    #expect(missing.session?.remaining == 58)
    #expect(DashboardColumn(accounts: rows, now: clock).leader == nil)
}

@Test func sortingByBankedShowsRealBalancesIncludingFullAccountsAndKeepsUnknownLast() throws {
    let rows = try [
        login(1, used: 100, extra: #","bankedResets":[{"kind":"full","count":3}]"#),
        login(2, used: 1),
        login(3, used: 3, extra: #","bankedResets":[]"#),
        login(4, used: 85, extra: #","bankedResets":[{"kind":"weekly","count":1}]"#)
    ]
    let group = DashboardColumn(accounts: rows, now: clock)
    #expect(group.ordered(by: .banked).map(\.id) == [1, 4, 3, 2])
    #expect(group.ordered(by: .original).map(\.id) == [1, 2, 3, 4])
    #expect(group.leader?.id == 2)
}

@Test func expirationFiltersUseEachGrantAndNeverTreatUnknownAsUrgent() throws {
    let rows = try [
        login(1, used: 66, extra: #","bankedResets":[{"kind":"full","count":1},{"kind":"weekly","count":3,"expiresAt":"2027-01-22T08:00:00Z"}]"#),
        login(2, used: 20, extra: #","bankedResets":[{"kind":"fable","count":1,"expiresAt":"2027-01-16T08:00:00Z"}]"#),
        login(3, used: 7, extra: #","bankedResets":[{"kind":"session","count":2,"expiresAt":"2027-01-15T08:10:00Z"}]"#)
    ]
    let group = DashboardColumn(accounts: rows, now: clock)
    #expect(group.events(in: .all).map(\.account.id) == [3, 2, 1, 1])
    #expect(group.events(in: .week).map(\.grant.count) == [2, 1, 3])
    #expect(group.events(in: .day).map(\.grant.count) == [2, 1])
    let later = DashboardColumn(accounts: rows, now: clock.addingTimeInterval(600))
    #expect(later.events(in: .day).map(\.account.id) == [2])
    #expect(DashboardColumn(accounts: rows, now: clock.addingTimeInterval(1800)).events(in: .all).isEmpty)
}

@Test func deadlineComparesAgainstTheMatchingWindowOnTheSameAccount() throws {
    let row = try login(4, used: 94, extra: #"""
        ,"fiveHour":{"pct":44,"resetsAt":"2027-01-15T10:00:00Z"},
        "scoped":[{"name":"Fable","pct":53,"resetsAt":"2027-01-15T21:00:00Z"}],
        "bankedResets":[
          {"kind":"session","count":1,"expiresAt":"2027-01-15T14:00:00Z"},
          {"kind":"weekly","count":1,"expiresAt":"2027-01-15T14:00:00Z"},
          {"kind":"full","count":1,"expiresAt":"2027-01-15T14:00:00Z"},
          {"kind":"fable","count":2,"expiresAt":"2027-01-15T21:00:00Z"},
          {"kind":"unknown","count":1,"expiresAt":"2027-01-16T01:00:00Z"}]
        """#)
    let items = DashboardColumn(accounts: [row], now: clock).events(in: .all)
    #expect(items.map { $0.refill(at: clock)?.label } == ["5h", "7d", "7d", "Fable", nil])
    #expect(items.map { $0.comparison(at: clock) } ==
            [.refillFirst, .expiryFirst, .expiryFirst, .simultaneous, .unavailable])
    #expect(items.first?.refill(at: clock.addingTimeInterval(7200)) == nil)
}

@Test func privateModeUsesStableSlotsEvenIfAStoredAliasIncludesAnAddress() throws {
    let a = try login(4, used: 12)
    let b = try login(102, used: 40)
    let single = try login(99, used: 40)
    #expect(a.name(privateMode: true) == "Claude 04")
    #expect(b.name(privateMode: true) == "Codex 02")
    #expect(single.name(privateMode: true) == "Codex")
    #expect(b.name(privateMode: false) == "real102@example.com")
    #expect(DashboardPreferences().errorText("Failed for real102@example.com")?.contains("@") == false)
}

@Test func reopeningRemembersPrivacyAndOrderButStartsWithAllDeadlines() throws {
    let suite = "NotchTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(DashboardPreferences.load(from: defaults).privateMode)
    var choice = DashboardPreferences(mode: .resets, order: .banked, range: .day, privateMode: false)
    choice.save(to: defaults)
    choice.range = .all
    #expect(DashboardPreferences.load(from: defaults) == choice)
}

@Test func exactHoursAndImminentDeadlinesUseUnambiguousUnits() {
    #expect(Countdown.string(until: clock.addingTimeInterval(30), now: clock) == "<1m")
    #expect(Countdown.string(until: clock.addingTimeInterval(7200), now: clock) == "2h")
    #expect(Countdown.string(until: clock.addingTimeInterval(3 * 86400), now: clock) == "3d")
    #expect(Countdown.string(until: clock.addingTimeInterval(3720), now: clock) == "1h 2m")
}

@Test func expiredSignInStopsContributingWhileThePanelStaysOpen() throws {
    let row = try login(7, used: 27, extra: #","bankedResets":[{"kind":"weekly","count":2}]"#,
                        flags: #","loginEndsAt":"2027-01-15T08:01:00Z""#)
    #expect(row.resetSummary(now: clock)?.count == 2)
    let end = clock.addingTimeInterval(60)
    #expect(row.resetSummary(now: end) == nil)
    #expect(DashboardColumn(accounts: [row], now: end).leader == nil)
    #expect(BankedTotal(accounts: [row], now: end).unknown == 1)
}

@Test func switchActionOnlyTargetsTheNamedMovableSlot() throws {
    let active = try login(1, used: 28, flags: #","active":true"#)
    let claude = try login(2, used: 65)
    let expired = try login(3, used: 12, flags: #","loginEndsAt":"2027-01-15T08:01:00Z""#)
    let pinned = try login(101, used: 1, flags: #","switchable":false,"switchArgs":["codex","switch","1","--json"]"#)
    let codex = try login(103, used: 20, flags: #","switchable":true,"switchArgs":["codex","switch","3","--json"]"#)
    let mismatched = try login(104, used: 10, flags: #","switchable":true,"switchArgs":["codex","switch","1","--json"]"#)
    #expect(claude.switchCommand(at: clock) == ["switch", "2", "--json"])
    #expect(codex.switchCommand(at: clock) == ["codex", "switch", "3", "--json"])
    #expect(expired.switchCommand(at: clock.addingTimeInterval(60)) == nil)
    for row in [active, pinned, mismatched] {
        #expect(row.switchCommand(at: clock) == nil)
    }
}

@Test func identicalGrantsShareOneSelectableDeadlineAndKeepPausedGrantsSeparate() throws {
    let row = try login(2, used: 80, extra: #"""
        ,"bankedResets":[
          {"kind":"session","count":2,"expiresAt":"2027-01-15T09:00:00Z"},
          {"kind":"session","count":1,"expiresAt":"2027-01-15T09:00:00Z"},
          {"kind":"session","count":1,"expiresAt":"2027-01-15T09:00:00Z","paused":true}]
        """#)
    let events = DashboardColumn(accounts: [row], now: clock).events(in: .all)
    #expect(events.map(\.grant.count) == [3, 1])
    #expect(Set(events.map(\.id)).count == events.count)
    #expect(row.resetSummary(now: clock)?.compact == "4 × 5h")
    #expect(row.resetSummary(now: clock)?.paused == 1)
}

@Test func nearTermWarningCountsOnlyConfirmedUnpausedGrantsWithin24Hours() throws {
    let row = try login(2, used: 85, extra: #"""
        ,"bankedResets":[
          {"kind":"weekly","count":2,"expiresAt":"2027-01-16T08:00:00Z"},
          {"kind":"weekly","count":1,"expiresAt":"2027-01-16T08:00:01Z"},
          {"kind":"full","count":1,"expiresAt":"2027-01-15T08:00:00Z"},
          {"kind":"fable","count":2,"expiresAt":"2027-01-15T11:00:00Z","paused":true},
          {"kind":"full","count":1}]
        """#)
    let stale = try login(3, used: 74, extra: #","bankedResets":[{"kind":"weekly","count":1,"expiresAt":"2027-01-16T07:00:00Z"}]"#,
                          flags: #","usageAgeSeconds":1800"#)
    let total = BankedTotal(accounts: [row, stale], now: clock)
    #expect(total.count == 6)
    #expect(total.expiringSoon == 2)
    #expect(total.unknown == 1)
}

@Test func capacityGridUsesConsistentDirectionAndKeepsEveryWindowInTheDetail() throws {
    let row = try login(1, used: 91, extra: #"""
        ,"fiveHour":{"pct":0.4,"resetsAt":"2027-01-15T10:00:00Z"},
        "scoped":[
          {"name":"Fable","pct":99.8,"resetsAt":"2027-01-16T08:00:00Z"},
          {"name":"Opus","pct":100},{"name":"Other","pct":0},{"name":"Unknown"}]
        """#)
    #expect(row.meters.map(\.remainingLabel) == [">99%", "9%", "<1%", "0%", "100%"])
    #expect(CapacityGrid([row]).labels == ["7d", "5h", "Fable"])
    #expect(row.refillLine(now: clock) == "5h in 2h · 7d + Fable in 1d")
    #expect(row.capacityDescription(at: clock).contains("Opus · 0% left"))
    #expect(row.capacityDescription(at: clock).contains("Other · 100% left"))
    #expect(!row.capacityDescription(at: clock).contains("@"))
}
