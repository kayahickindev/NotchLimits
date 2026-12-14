import Foundation
import Testing
@testable import NotchLimits

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func account(_ inventory: String?, age: Int = 60, status: String = "ok",
                     stale: Bool = false) throws -> AccountVM {
    let field = inventory.map { ", \"bankedResets\": \($0)" } ?? ""
    let key = stale ? "lastGoodUsage" : "usage"
    let json = """
    {"number":1,"email":"demo@example.com","usageStatus":"\(status)","usageAgeSeconds":\(age),"usageFetchedAt":"2027-01-15T08:00:00Z",
     "\(key)":{"fiveHour":{"pct":42},"sevenDay":{"pct":87}\(field)}}
    """
    let row = try JSONDecoder().decode(CSwapAccount.self, from: Data(json.utf8))
    return try #require(AccountVM(wire: row, now: now))
}

@Test func groupsResetsWithoutAffectingUsage() throws {
    let row = try account("""
    [{"kind":"fable","count":2,"expiresAt":"2027-03-09T07:59:00+00:00"},
     {"kind":"fable","count":1},{"kind":"weekly","count":1,"paused":true},
     {"kind":"session","count":2},{"kind":"full","count":1},{"kind":"future","count":1}]
    """)
    let summary = try #require(row.resetSummary(now: now))
    #expect(summary.count == 8)
    #expect(summary.paused == 1)
    #expect(summary.breakdown == "2 × 5h · 1 weekly · 1 full · 3 Fable · 1 unspecified")
    #expect(summary.nextExpiry == ResetsAtParser.parse("2027-03-09T07:59:00Z"))
    #expect(row.meters.map(\.pct) == [42, 87])
    #expect(row.canSwitch)
}

@Test func cachedDeadlinesExpireWhileThePanelIsOpen() throws {
    var row = try account("""
    [{"kind":"full","count":1,"expiresAt":"2027-03-09T07:59:00Z"},
     {"kind":"weekly","count":2,"expiresAt":"2027-03-10T07:59:00.000Z"}]
    """)
    let expiry = try #require(ResetsAtParser.parse("2027-03-09T07:59:00Z"))
    row.resetReadingValidUntil = .distantFuture
    #expect(row.resetSummary(now: expiry.addingTimeInterval(-1))?.count == 3)
    #expect(row.resetSummary(now: expiry)?.count == 2)
    #expect(row.resetSummary(now: expiry.addingTimeInterval(86_400))?.count == 0)
}

@Test func missingInvalidAndStaleAreDistinctFromZero() throws {
    #expect(try account("[]").resetSummary(now: now)?.count == 0)
    for value in [nil, "null", "{}", "[1]", #"[{"count":-1}]"#, #"[{"count":1,"expiresAt":"bad"}]"#] {
        let row = try account(value)
        #expect(row.resetSummary(now: now) == nil)
        #expect(row.meters.count == 2)
    }
    let inventory = #"[{"kind":"full","count":2}]"#
    #expect(try account(inventory, stale: true).resetSummary(now: now) == nil)
    #expect(try account(inventory, age: 3600).resetSummary(now: now) == nil)
    #expect(try account(inventory, status: "relogin_required").resetSummary(now: now) == nil)
    #expect(try account(inventory, status: "foreign_credential").resetSummary(now: now) == nil)
}

@Test func partialTotalsDoNotIncludeUnavailableAccounts() throws {
    let rows = [try account(#"[{"kind":"weekly","count":2}]"#), try account("[]"), try account(nil)]
    let totals = BankedTotal(accounts: rows, now: now)
    #expect(totals.count == 2)
    #expect(totals.unknown == 1)
    #expect(totals.label == "2+ banked")
}

@Test func pinnedCodexLoginRemainsReadOnly() throws {
    let json = """
    {"number":101,"email":"demo@example.com","planTier":"codex","seatLabel":"Pro",
     "switchable":false,"usage":{"bankedResets":[{"kind":"full","count":1}]}}
    """
    let row = try #require(AccountVM(wire: JSONDecoder().decode(CSwapAccount.self, from: Data(json.utf8))))
    #expect(row.isCodex && !row.canSwitch)
    #expect(row.resetSummary(now: Date())?.count == 1)
    #expect(row.meters.isEmpty)
}

@Test func ageBoundsTheLifetimeEvenIfTheSourceClockIsAhead() throws {
    let row = try account(#"[{"kind":"full","count":1}]"#, age: 1790)
    #expect(row.resetSummary(now: now)?.count == 1)
    #expect(row.resetSummary(now: now.addingTimeInterval(10)) == nil)
}

@Test func oneKindShowsTheQuantityOnlyOnceAndKeepsExpiryGroups() throws {
    let row = try account("""
    [{"kind":"fable","count":2,"expiresAt":"2027-03-10T07:59:00Z"},
     {"kind":"fable","count":1,"expiresAt":"2027-03-09T07:59:00Z","paused":true}]
    """)
    let summary = try #require(row.resetSummary(now: now))
    #expect(summary.title == "3 Fable resets")
    #expect(summary.detail.components(separatedBy: "\n").count == 3)
    #expect(summary.detail.components(separatedBy: "\n")[1].contains("paused"))
    #expect(summary.nextExpiry == ResetsAtParser.parse("2027-03-09T07:59:00Z"))
    #expect(try account(#"[{"kind":"weekly","count":1}]"#).resetSummary(now: now)?.title == "1 weekly reset")
    #expect(try account(#"[{"kind":"other","count":1}]"#).resetSummary(now: now)?.title == "1 banked")
}
