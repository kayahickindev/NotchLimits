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

@Test func incompleteOrStaleReadingsNeverInventCapacity() throws {
    let wire = try JSONDecoder().decode(CSwapAccount.self, from: Data(#"{"number":1,"usage":{"sevenDay":{},"fiveHour":{"pct":42}}}"#.utf8))
    let missing = try #require(AccountVM(wire: wire, now: clock))
    let expired = try login(2, used: 0, flags: #","usageAgeSeconds":1810"#)
    let foreign = try login(3, used: 0, flags: #","usageStatus":"foreign_credential""#)
    let rows = [missing, expired, foreign]
    #expect(missing.weekly == nil)
    #expect(missing.session?.usedLabel == "42%")
    #expect(rows.filter { $0.hasFreshUsage(at: clock) }.map(\.id) == [1])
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
    #expect(DashboardPreferences(privateMode: true).errorText("Failed for real102@example.com")?.contains("@") == false)
}

@Test func emailIsDefaultAndTemporaryRevealsNeverPersist() throws {
    let suite = "NotchTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("capacity", forKey: "dashboardMode")
    defaults.set("weekly", forKey: "capacityOrder")
    let row = try login(104, used: 34)
    var choice = DashboardPreferences.load(from: defaults)
    #expect(choice.mode == .accounts)
    #expect(choice.name(for: row) == "real104@example.com")
    choice.mode = .resets
    choice.range = .day
    choice.toggleAllEmails()
    choice.toggleEmail(for: row)
    choice.toggleDetails(for: row)
    choice.save(to: defaults)
    let saved = DashboardPreferences.load(from: defaults)
    #expect(saved.mode == .resets)
    #expect(saved.name(for: row) == "Codex 04")
    #expect(saved.range == .all)
    #expect(!saved.isExpanded(row))
    #expect(!defaults.dictionaryRepresentation().values.contains { String(describing: $0).contains("real104@example.com") })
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
    #expect(row.requiresSignIn(at: end))
    #expect(BankedTotal(accounts: [row], now: end).unknown == 1)
}

@Test func switchActionOnlyTargetsTheNamedMovableSlot() throws {
    let active = try login(1, used: 28, flags: #","active":true"#)
    let claude = try login(2, used: 65)
    let expired = try login(3, used: 12, flags: #","loginEndsAt":"2027-01-15T08:01:00Z""#)
    let pinned = try login(101, used: 1, flags: #","switchable":false,"switchArgs":["codex","switch","1","--json"]"#)
    let codex = try login(103, used: 20, flags: #","switchable":true,"switchArgs":["codex","switch","3","--json"]"#)
    let mismatched = try login(104, used: 10, flags: #","switchable":true,"switchArgs":["codex","switch","1","--json"]"#)
    let business = try login(5, used: 40, flags: #","switchArgs":["switch","5","--include-business","--json"]"#)
    let wrongSeat = try login(6, used: 40, flags: #","switchArgs":["switch","5","--include-business","--json"]"#)
    #expect(claude.switchCommand(at: clock) == ["switch", "2", "--json"])
    #expect(business.switchCommand(at: clock) == ["switch", "5", "--include-business", "--json"])
    #expect(codex.switchCommand(at: clock) == ["codex", "switch", "3", "--json"])
    #expect(expired.switchCommand(at: clock.addingTimeInterval(60)) == nil)
    for row in [active, pinned, mismatched, wrongSeat] {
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

@Test func compactUsageKeepsEveryWindowInTheDetail() throws {
    let row = try login(1, used: 91, extra: #"""
        ,"fiveHour":{"pct":0.4,"resetsAt":"2027-01-15T10:00:00Z"},
        "scoped":[
          {"name":"Fable","pct":99.8,"resetsAt":"2027-01-16T08:00:00Z"},
          {"name":"Opus","pct":100},{"name":"Other","pct":0},{"name":"Unknown"}]
        """#)
    #expect(row.meters.map(\.usedLabel) == ["<1%", "91%", ">99%", "100%", "0%"])
    #expect(row.refillLine(now: clock) == "5h in 2h · 7d + Fable in 1d")
    #expect(row.usageDescription(at: clock).contains("Opus · 100% used"))
    #expect(row.usageDescription(at: clock).contains("Other · 0% used"))
    #expect(!row.usageDescription(at: clock).contains("@"))
}

@Test func detailsAndEmailVisibilityCanBeToggledIndependentlyByLogin() throws {
    let first = try login(1, used: 12)
    let second = try login(102, used: 98)
    var settings = DashboardPreferences()
    #expect(!settings.isExpanded(first))
    settings.toggleDetails(for: first)
    settings.toggleEmail(for: first)
    #expect(settings.isExpanded(first))
    #expect(!settings.isExpanded(second))
    #expect(settings.name(for: first) == "Claude 01")
    #expect(settings.name(for: second) == "real102@example.com")
    #expect(settings.errorText("Failed for real1@example.com")?.contains("@") == false)
    settings.toggleDetails(for: second)
    settings.toggleDetails(for: first)
    #expect(!settings.isExpanded(first))
    #expect(settings.isExpanded(second))
    settings.toggleAllEmails()
    #expect(settings.name(for: second) == "Codex 02")
    settings.toggleEmail(for: second)
    #expect(settings.name(for: second) == "real102@example.com")
    #expect(settings.name(for: first) == "Claude 01")
    settings.toggleAllEmails()
    #expect(settings.name(for: second) == "Codex 02")
    settings.toggleAllEmails()
    #expect(settings.name(for: first) == "real1@example.com")
    #expect(settings.name(for: second) == "real102@example.com")
}

@Test func compactRowsLeadWithTheMostUsedWindowAndPreserveSmallNonzeroAmounts() throws {
    let row = try login(1, used: 54, extra: #"""
        ,"fiveHour":{"pct":0.4},
        "scoped":[{"name":"Fable","pct":99.8}]
        """#)
    #expect(row.peak?.label == "Fable")
    #expect(row.peak?.severity == .serious)
    #expect(row.meters.map(\.usedLabel) == ["<1%", "54%", ">99%"])
    #expect(try login(2, used: 100).peak?.severity == .critical)
    #expect(try login(3, used: 0).peak?.usedLabel == "0%")
}

@Test func explicitlyHiddenRowsStayHiddenUntilRevealedWithoutSavingAddresses() throws {
    let suite = "NotchTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let first = try login(2, used: 30)
    let other = try login(7, used: 91)
    var settings = DashboardPreferences()
    settings.toggleEmail(for: first)
    settings.save(to: defaults)
    let reopened = DashboardPreferences.load(from: defaults)
    #expect(reopened.name(for: first) == "Claude 02")
    #expect(reopened.name(for: other) == "real7@example.com")
    #expect(!String(describing: defaults.persistentDomain(forName: suite)).contains("@"))
    settings.toggleEmail(for: first)
    settings.save(to: defaults)
    #expect(DashboardPreferences.load(from: defaults).name(for: first) == "real2@example.com")
}

@Test func slotReuseDoesNotInheritAnEmailRevealOrAnOpenDetail() throws {
    let login = try login(105, used: 72)
    let data = Data(#"{"number":105,"email":"new@example.com","usage":{"sevenDay":{"pct":1}}}"#.utf8)
    let replacement = try #require(AccountVM(wire: JSONDecoder().decode(CSwapAccount.self, from: data)))
    var settings = DashboardPreferences(privateMode: true)
    settings.toggleDetails(for: login)
    settings.toggleEmail(for: login)
    #expect(settings.name(for: login) == "real105@example.com")
    #expect(settings.name(for: replacement) == "Codex 05")
    #expect(!settings.isExpanded(replacement))
}
