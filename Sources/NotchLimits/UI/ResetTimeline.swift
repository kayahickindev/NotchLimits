import SwiftUI

/// The deadline and the refill always come from one account and one window.
/// This screen has no action to redeem or purchase a reset.
struct ResetTimeline: View {
    static let height: CGFloat = 131
    let event: ResetEvent?
    let now: Date
    let privateMode: Bool
    let followingSelection: Bool
    let clear: () -> Void
    let total: BankedTotal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let event {
                comparison(event)
            } else {
                Label(total.unknown == 0 ? "No banked resets" : "No confirmed resets", systemImage: "ticket")
                    .font(.system(size: 16, weight: .semibold))
                Text(total.unknown == 0 ? "New grants will appear here." :
                     "Missing balances are excluded from totals.")
                    .font(.system(size: 11.5)).foregroundStyle(Ink.secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(colors: [tint.opacity(0.13), tint.opacity(0.035)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(tint.opacity(0.24), lineWidth: 0.8))
    }

    private var tint: Color {
        guard let event else { return Ink.muted }
        if event.grant.paused { return Ink.amber }
        switch event.comparison(at: now) {
        case .expiryFirst: return Ink.amber
        case .refillFirst: return Ink.mint
        case .simultaneous, .unavailable: return Ink.blue
        }
    }

    @ViewBuilder
    private func comparison(_ event: ResetEvent) -> some View {
        let grant = event.grant
        let label = event.account.name(privateMode: privateMode)
        let comparison = event.comparison(at: now)
        HStack(spacing: 5) {
            Image(systemName: grant.paused ? "pause.circle" : "clock")
            Text(headline(event)).fixedSize()
            Spacer(minLength: 4)
            Text(label)
                .foregroundStyle(Ink.primary)
                .truncationMode(.middle)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .help([label, event.account.seatLabel].compactMap { $0 }.joined(separator: " · "))
            if followingSelection {
                Button(action: clear) {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                        .font(.system(size: 14)).frame(width: 20, height: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Return to next expiry")
                .help("Return to next expiry")
            }
        }
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(tint)

        VStack(alignment: .leading, spacing: 4) {
            Text(grant.title + (grant.expiry.map { " · \(Countdown.string(until: $0, now: now)) left" } ?? ""))
                .font(.system(size: 20, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.76)
                .lineLimit(1)
            Text(explanation(event)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.secondary)
                .lineLimit(1).minimumScaleFactor(0.84)
        }
        if let expiry = grant.expiry, let refill = event.refill(at: now), comparison != .simultaneous {
            let expiryFirst = expiry < refill.date
            let earlier = min(expiry, refill.date), later = max(expiry, refill.date)
            let ratio = earlier.timeIntervalSince(now) / later.timeIntervalSince(now)
            DeadlineTrack(fraction: ratio,
                          middle: "\(expiryFirst ? "Expiry" : "Refill") · \(Countdown.string(until: earlier, now: now))",
                          end: "\(expiryFirst ? "Refill" : "Expiry") · \(Countdown.string(until: later, now: now))",
                          tint: tint)
                .help("Expires \(expiry.formatted(date: .abbreviated, time: .shortened))\n\(refill.label) refill \(refill.date.formatted(date: .abbreviated, time: .shortened))")
        } else {
            Text(grant.expiry.map { "Expires \($0.formatted(date: .abbreviated, time: .shortened))" }
                 ?? "Expiration date unavailable")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint)
        }
    }

    private func headline(_ event: ResetEvent) -> String {
        if event.grant.paused { return "Paused" }
        switch event.comparison(at: now) {
        case .expiryFirst: return "Expires before refill"
        case .refillFirst: return "Refill comes first"
        case .simultaneous: return "Same time"
        case .unavailable: return "Banked reset"
        }
    }

    private func explanation(_ event: ResetEvent) -> String {
        guard let refill = event.refill(at: now) else { return "No matching refill time reported." }
        let window = refill.label == "7d" ? "Weekly" : refill.label
        guard let expiry = event.grant.expiry else {
            return "\(window) refill in \(Countdown.string(until: refill.date, now: now))"
        }
        if expiry == refill.date { return "\(window) refill and expiration coincide." }
        let gap = Countdown.string(until: max(expiry, refill.date), now: min(expiry, refill.date))
        return "\(window) refill arrives \(gap) \(expiry < refill.date ? "after" : "before") expiry."
    }
}

private struct DeadlineTrack: View {
    let fraction: Double
    let middle: String
    let end: String
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let mark = max(18, min(width - 18, width * fraction))
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: CGPoint(x: 4, y: 7))
                    p.addLine(to: CGPoint(x: width - 4, y: 7))
                }
                .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                Capsule().fill(tint).frame(width: mark, height: 2).offset(y: 6)
                Circle().fill(tint).frame(width: 7, height: 7).offset(y: 3.5)
                Circle().fill(tint).frame(width: 9, height: 9)
                    .background(Circle().fill(tint.opacity(0.2)).padding(-4))
                    .offset(x: mark - 4.5, y: 2.5)
                Circle().fill(Ink.secondary).frame(width: 7, height: 7).offset(x: width - 7, y: 3.5)
                HStack {
                    Text("Now")
                    Spacer()
                    Text(end)
                }
                .foregroundStyle(Ink.secondary)
                .offset(y: 18)
                Text(middle)
                    .foregroundStyle(tint).frame(width: 110)
                    .offset(x: min(max(27, mark - 55), width - 210), y: 18)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .monospacedDigit()
        }
        .frame(height: 31)
    }
}

extension BankedReset {
    var title: String {
        let label = kind == .unknown ? "banked" : kind == .session ? "session" : kind.name
        return "\(count) \(label) reset\(count == 1 ? "" : "s")"
    }
}

struct ResetRow: View {
    static let height: CGFloat = 52
    let event: ResetEvent
    let now: Date
    let privateMode: Bool
    let selected: Bool
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        let grant = event.grant
        let label = event.account.name(privateMode: privateMode)
        Button(action: select) {
            HStack(spacing: 10) {
                Image(systemName: grant.paused ? "pause.fill" : "ticket.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(grant.paused ? Ink.amber : Ink.mint)
                    .frame(width: 29, height: 29)
                    .background((grant.paused ? Ink.amber : Ink.mint).opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(grant.title + (grant.paused ? " · Paused" : ""))
                            .font(.system(size: 12.5, weight: .semibold))
                            .minimumScaleFactor(0.9)
                        if let seat = event.account.seatLabel { SeatTag(label: seat) }
                    }
                    Text(label)
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.secondary)
                        .truncationMode(.middle)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 3)
                if let expiry = grant.expiry {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("In \(Countdown.string(until: expiry, now: now))")
                            .foregroundStyle(grant.expiringSoon(at: now) ? Ink.amber : Ink.primary)
                            .font(.system(size: 12, weight: .semibold))
                        Text(expiry.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                            .foregroundStyle(Ink.secondary).font(.system(size: 10.5, weight: .medium))
                    }
                    .fixedSize()
                } else {
                    Text("No date reported").font(.system(size: 11)).foregroundStyle(Ink.secondary)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: Self.height)
            .background(RoundedRectangle(cornerRadius: 11).fill(Ink.blue.opacity(selected ? 0.12 : hovering ? 0.065 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("Compare this reset with the scheduled refill for \(label)")
    }
}
