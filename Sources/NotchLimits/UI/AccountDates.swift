import SwiftUI

/// Expanded dates belong to this login only. The account identity, usage
/// bars, and Switch target stay at their original position above them.
struct AccountDates: View {
    let account: AccountVM
    let now: Date
    private static let lineHeight: CGFloat = 18

    static func height(for account: AccountVM, now: Date) -> CGFloat {
        let grants = account.resetSummary(now: now)?.grants.count ?? 0
        return 12 + lineHeight * CGFloat(max(1, account.meters.count + grants))
    }

    var body: some View {
        let events = DashboardColumn(accounts: [account], now: now).events(in: .all)
        VStack(spacing: 0) {
            if account.meters.isEmpty && events.isEmpty {
                Text(account.requiresSignIn(at: now) ? "Sign in to see refill times." : "No dates reported.")
                    .frame(maxWidth: .infinity, minHeight: Self.lineHeight, alignment: .leading)
            }
            ForEach(account.meters) { meter in
                HStack {
                    Text("\(meter.label) · \(meter.usedLabel) used")
                    Spacer(minLength: 3)
                    if !account.hasFreshUsage(at: now) {
                        Text("Last reading")
                    } else if let date = meter.resetsAt, date > now {
                        Text("Refills \(formatted(date))")
                    } else {
                        Text("Refill time unavailable")
                    }
                }.frame(height: Self.lineHeight)
            }
            ForEach(events) { event in
                HStack(spacing: 5) {
                    let urgent = event.grant.expiringSoon(at: now) || event.comparison(at: now) == .expiryFirst
                    Text(event.grant.title)
                        .foregroundStyle(event.grant.paused || urgent ? Ink.amber : Ink.mint)
                    if event.grant.paused { Text("· Paused") }
                    Spacer(minLength: 3)
                    if let date = event.grant.expiry {
                        Text("Expires \(formatted(date))")
                    } else {
                        Text("No expiry reported")
                    }
                }
                .frame(height: Self.lineHeight)
            }
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(Ink.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.82)
        .padding(.vertical, 6)
        .overlay(alignment: .top) { Divider() }
        .padding(.leading, 19)
    }

    private func formatted(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}
