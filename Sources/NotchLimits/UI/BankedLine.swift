import SwiftUI

/// Scheduled refills stay next to the usage bars. The ticket counts stored
/// one-time resets and carries no action, including when the row is full.
struct BankedLine: View {
    let account: AccountVM
    let now: Date

    static let mint = Color(red: 0.53, green: 0.91, blue: 0.79)

    var body: some View {
        Group {
            if let summary = account.resetSummary(now: now) {
                if summary.count > 0 {
                    inventory(summary)
                        .help(summary.detail)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(summary.detail)
                } else {
                    Text("0 banked resets")
                        .foregroundStyle(Ink.secondary)
                }
            } else {
                Text("Banked resets unavailable")
                    .foregroundStyle(Ink.secondary)
            }
        }
        .font(.system(size: 10, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .frame(height: 15)
    }

    private func inventory(_ summary: ResetSummary) -> some View {
        ViewThatFits(in: .horizontal) {
            line(summary, showKinds: true, showExpiry: true).fixedSize()
            line(summary, showKinds: true, showExpiry: false).fixedSize()
            line(summary, showKinds: false, showExpiry: true)
        }
    }

    private func line(_ summary: ResetSummary, showKinds: Bool, showExpiry: Bool) -> some View {
        HStack(spacing: 5) {
            HStack(spacing: 3) {
                Image(systemName: "ticket.fill").font(.system(size: 9))
                Text(summary.title).fontWeight(.semibold)
            }
            .foregroundStyle(Self.mint)
            if showKinds && summary.singleKind == nil {
                Text(summary.breakdown).foregroundStyle(Ink.primary.opacity(0.87))
            } else if summary.singleKind == .unknown {
                Text("· type unavailable").foregroundStyle(Ink.secondary)
            } else if !showKinds {
                Text("· details").foregroundStyle(Ink.secondary)
            }
            if summary.paused > 0 {
                Text("· \(summary.paused) paused").foregroundStyle(Ink.color(for: .warning))
            }
            if showExpiry, let expiry = summary.nextExpiry {
                let soon = expiry.timeIntervalSince(now) < 86_400
                let interval = Countdown.string(until: expiry, now: now)
                let date = expiry.formatted(.dateTime.month(.abbreviated).day())
                let multiple = summary.grants.contains { $0.expiry != expiry }
                let verb = multiple ? "first expires" : (summary.count == 1 ? "expires" : "expire")
                Text(soon ? "· \(verb) in \(interval)" : "· \(verb) \(date)")
                    .foregroundStyle(soon ? Ink.color(for: .warning) : Ink.secondary)
            }
        }
    }
}

struct BankedHeader: View {
    let accounts: [AccountVM]

    var body: some View {
        TimelineView(.everyMinute) { context in
            let total = BankedTotal(accounts: accounts, now: context.date)
            if total.count > 0 {
                Text(total.label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(BankedLine.mint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(BankedLine.mint.opacity(0.10)))
                    .fixedSize()
                    .help(total.unknown == 0 ? "Banked resets across this group" :
                        "Confirmed resets only. Missing balances for \(total.unknown) of \(accounts.count) accounts.")
            }
        }
    }
}
