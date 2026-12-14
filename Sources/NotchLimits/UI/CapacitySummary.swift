import SwiftUI

/// Inspecting a login changes only this card. The Switch button is separate.
struct CapacitySummary: View {
    let column: DashboardColumn
    let privateMode: Bool
    @Binding var selection: Int?
    let openResets: () -> Void

    static let height: CGFloat = 90

    private var inspected: AccountVM? { column.accounts.first { $0.id == selection } }

    var body: some View {
        let focus = inspected ?? column.leader
        let tint = inspected == nil ? Ink.mint : Ink.blue
        let next: BankedReset? = if let inspected {
            inspected.resetSummary(now: column.now)?.grants.min { ($0.expiry ?? .distantFuture) < ($1.expiry ?? .distantFuture) }
        } else {
            column.events(in: .all).first?.grant
        }
        let urgent = next?.expiringSoon(at: column.now) == true
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                if let focus {
                    ring(focus)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(focus.name(privateMode: privateMode))
                            .font(.system(size: 16, weight: .bold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(focus.name(privateMode: privateMode))
                        Text(caption(focus))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Ink.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .help(inspected == nil ? "Most weekly capacity left among eligible accounts" :
                                  focus.capacityDescription(at: column.now))
                    }
                    Spacer(minLength: 0)
                    if inspected != nil {
                        Button { selection = nil } label: {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .font(.system(size: 16)).foregroundStyle(Ink.blue)
                                .frame(width: 24, height: 24)
                        }
                        .help("Show the account with the most weekly usage left")
                        .accessibilityLabel("Return to weekly leader")
                    }
                } else {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 23)).foregroundStyle(Ink.amber)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(emptyTitle).font(.system(size: 14, weight: .semibold))
                        Text(emptyExplanation).font(.system(size: 11)).foregroundStyle(Ink.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 60)
            Rectangle().fill(Ink.hairline).frame(height: 1)
            let line = HStack(spacing: 5) {
                Image(systemName: urgent ? "clock.badge.exclamationmark" : "ticket.fill")
                    .foregroundStyle(urgent ? Ink.amber : next == nil ? Ink.muted : tint)
                Text(resetLine)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(urgent ? Ink.amber : Ink.secondary)
                Spacer(minLength: 2)
                if next != nil { Image(systemName: "chevron.right").foregroundStyle(Ink.muted) }
            }
            .font(.system(size: 10.5, weight: .semibold))
            .frame(height: 28)
            .contentShape(Rectangle())
            if next != nil {
                Button(action: openResets) { line }
                    .help(inspected?.resetSummary(now: column.now)?.detail ?? "See reset deadlines")
            } else {
                line
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background(
            RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(colors: [tint.opacity(0.11), tint.opacity(0.025)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(tint.opacity(0.21), lineWidth: 0.8))
    }

    private var emptyTitle: String {
        let movable = column.accounts.filter { $0.eligible(at: column.now) }
        return movable.contains { $0.weekly != nil } ? "All eligible accounts are at a limit" : "Weekly capacity unavailable"
    }

    private var emptyExplanation: String {
        let rows = column.accounts.filter { $0.eligible(at: column.now) }
        let dates = rows.flatMap { [$0.session, $0.weekly].compactMap { $0 } }
            .filter { $0.remaining <= 0 }.compactMap(\.resetsAt).filter { $0 > column.now }
        if let first = dates.min() { return "Next limit refills in \(Countdown.string(until: first, now: column.now))" }
        return "Select a login to inspect its usage."
    }

    private func ring(_ row: AccountVM) -> some View {
        let weekly = row.hasFreshUsage(at: column.now) ? row.weekly : nil
        return ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 4)
            if let weekly {
                Circle().trim(from: 0, to: weekly.remaining / 100)
                    .stroke(weekly.remainingColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Text(weekly?.remainingLabel ?? "–")
                .font(.system(size: 12.5, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.84)
                .lineLimit(1)
                .frame(width: 36)
        }
        .frame(width: 43, height: 43)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(weekly.map { "\($0.remainingLabel) weekly left" } ?? "Weekly balance unavailable")
    }

    private func caption(_ row: AccountVM) -> String {
        if row.requiresSignIn(at: column.now) { return "Sign in again to check usage" }
        if !row.hasFreshUsage(at: column.now) { return "Last reading · Refresh to update" }
        if let session = row.session, session.remaining == 0 {
            if let refill = session.resetsAt, refill > column.now {
                return "5h limit reached · Refills in \(Countdown.string(until: refill, now: column.now))"
            }
            return "5h limit reached"
        }
        let title = inspected == nil ? "Most weekly quota left" : row.weekly == nil ? "Weekly unavailable" : "Weekly left"
        if let date = row.weekly?.resetsAt, date > column.now {
            return "\(title) · Refills in \(Countdown.string(until: date, now: column.now))"
        }
        return title
    }

    private var resetLine: String {
        if let inspected {
            guard let summary = inspected.resetSummary(now: column.now) else { return "Reset balance unavailable" }
            if summary.count == 0 { return "No banked resets" }
            let dates = summary.nextExpiry.map { date in
                let when = date.timeIntervalSince(column.now) < 86_400
                    ? "in \(Countdown.string(until: date, now: column.now))"
                    : date.formatted(.dateTime.month(.abbreviated).day())
                return " · \(summary.grants.count > 1 ? "First expiry" : "Expiry") \(when)"
            } ?? ""
            return (summary.singleKind == nil ? summary.breakdown : summary.title) + dates
        }
        if let first = column.events(in: .all).first {
            let heading = first.grant.paused ? "Paused" : "Next expiry"
            let date = first.grant.expiry.map {
                $0.timeIntervalSince(column.now) < 86_400
                    ? "in \(Countdown.string(until: $0, now: column.now))"
                    : $0.formatted(.dateTime.month(.abbreviated).day())
            }
            return "\(date.map { heading + " " + $0 } ?? "No date reported") · \(first.grant.kind.name) · \(first.account.name(privateMode: privateMode))"
        }
        return column.accounts.contains { $0.resetSummary(now: column.now) == nil }
            ? "No confirmed resets · Some balances unavailable" : "No banked resets"
    }
}
