import SwiftUI

/// Count one-time grants separately from automatic refills. The containing
/// account row uses this line to open details without redeeming a reset.
struct BankedLine: View {
    let account: AccountVM
    let now: Date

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
            .foregroundStyle(Ink.mint)
            if showKinds && summary.singleKind == nil {
                Text(summary.breakdown).foregroundStyle(Ink.primary.opacity(0.87))
            } else if summary.singleKind == .unknown {
                Text("· type unavailable").foregroundStyle(Ink.secondary)
            } else if !showKinds {
                Text("· details").foregroundStyle(Ink.secondary)
            }
            if summary.paused > 0 {
                Text("· \(summary.paused) paused").foregroundStyle(Ink.amber)
            }
            if showExpiry, let expiry = summary.nextExpiry {
                let soon = summary.grants.contains { $0.expiry == expiry && $0.expiringSoon(at: now) }
                let interval = Countdown.string(until: expiry, now: now)
                let date = expiry.formatted(.dateTime.month(.abbreviated).day())
                let multiple = summary.grants.contains { $0.expiry != expiry }
                let verb = multiple ? "first expires" : (summary.count == 1 ? "expires" : "expire")
                Text(soon ? "· \(verb) in \(interval)" : "· \(verb) \(date)")
                    .foregroundStyle(soon ? Ink.amber : Ink.secondary)
            }
        }
    }
}
