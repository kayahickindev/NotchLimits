import SwiftUI

extension AccountVM {
    /// Every visible deadline gets a label. Coalesce provider timestamps
    /// that differ by a few seconds but show the same time to the user.
    func refillLine(now: Date) -> String {
        var times: [String] = []
        var groups: [String: [String]] = [:]
        for meter in meters {
            guard let date = meter.resetsAt, date > now else { continue }
            let time = Countdown.string(until: date, now: now)
            if groups[time] == nil { times.append(time) }
            groups[time, default: []].append(meter.label)
        }
        return times.map { time in
            let labels = groups[time, default: []].joined(separator: " + ")
            return "\(labels) in \(time)"
        }.joined(separator: " · ")
    }

    func capacityDescription(at now: Date) -> String {
        let stale = !hasFreshUsage(at: now)
        let meters = self.meters.map { meter in
            var line = "\(meter.label) · \(meter.remainingLabel) left"
            if let date = meter.resetsAt, date > now, !stale {
                line += " · Refills \(date.formatted(date: .abbreviated, time: .shortened))"
            }
            return line
        }
        let resets = resetSummary(now: now)?.detail ?? "Reset balance unavailable"
        return ((stale ? ["Last reading"] : []) + meters + [resets]).joined(separator: "\n")
    }

    var isPinned: Bool {
        isCodex && id > 100 && !isActive && !canSwitch && !needsRelogin
    }
}

struct CapacityGrid {
    let labels: [String]
    func width(_ label: String) -> CGFloat {
        if labels.count <= 2 { return 56 }
        switch label {
        case "7d": return 54
        case "5h": return 40
        default: return 49
        }
    }

    init(_ accounts: [AccountVM]) {
        let available = Set(accounts.flatMap { $0.meters.map(\.label) })
        let shared = ["7d", "5h", "Fable"].filter(available.contains)
        labels = Array((shared + available.subtracting(shared).sorted()).prefix(3))
    }

    @MainActor var headings: some View {
        HStack(spacing: 8) {
            Text("Account").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(labels, id: \.self) { label in
                Text((label == "7d" ? "Weekly" : label) + " left")
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
                    .frame(width: width(label), alignment: .leading)
            }
            Text("Banked").frame(width: 67, alignment: .trailing)
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(Ink.secondary)
        .padding(.horizontal, 10)
        .frame(height: PanelContent.listHeading)
    }
}

struct AccountRow: View {
    static let height: CGFloat = 65
    let account: AccountVM
    let grid: CapacityGrid
    let now: Date
    let privateMode: Bool
    let selected: Bool
    let switching: Int?
    let select: () -> Void
    let onSwitch: () -> Void

    @State private var hovering = false

    private var label: String { account.name(privateMode: privateMode) }
    private var stale: Bool { !account.hasFreshUsage(at: now) }
    private var activeTint: Color { account.isCodex ? Ink.mint : Ink.coral }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Button(action: select) {
                        Text(label)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Ink.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Inspect \(label)\n" + account.capacityDescription(at: now))
                    .accessibilityLabel("Inspect \(label)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    HStack(spacing: 5) {
                        accountAction
                        if let seat = account.seatLabel { SeatTag(label: seat) }
                    }
                    .frame(height: 18)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: select) {
                    HStack(spacing: 8) {
                        ForEach(grid.labels, id: \.self) { key in
                            MeterBar(meter: account.meters.first { $0.label == key }, expired: stale, now: now)
                                .frame(width: grid.width(key))
                        }
                        balance.frame(width: 67, alignment: .trailing)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Inspect \(label). \(account.capacityDescription(at: now))")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            bottomLine
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .frame(height: 13)
        }
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .monospacedDigit()
        .background {
            RoundedRectangle(cornerRadius: 11)
                .fill(selected ? Ink.blue.opacity(0.115) : hovering ? .white.opacity(0.055) :
                      account.isActive ? activeTint.opacity(0.085) : .clear)
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected ? Ink.blue.opacity(0.33) : .clear, lineWidth: 0.8))
        }
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var accountAction: some View {
        if account.requiresSignIn(at: now) {
            badge("Sign in", tint: Ink.low)
        } else if account.isPinned {
            badge("Pinned", tint: Ink.secondary)
                .help("This login stays in its own Codex home.")
        } else if account.isActive {
            badge("Active", tint: activeTint)
        } else if account.switchCommand(at: now) != nil {
            Button(action: onSwitch) {
                Text(switching == account.id ? "…" : "Switch")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 48, height: 18)
                    .background(Capsule().fill(.white.opacity(0.08)))
                    .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 0.6))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Ink.primary)
            .disabled(switching != nil)
            .accessibilityLabel("Switch to \(label)")
            .help("Switch to \(label)")
        } else {
            badge("Read only", tint: Ink.secondary)
        }
    }

    private func badge(_ text: String, tint: Color) -> some View {
        Text(text).font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(Capsule().fill(tint.opacity(0.13)))
    }

    @ViewBuilder
    private var balance: some View {
        if let summary = account.resetSummary(now: now) {
            if summary.count > 0 {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(summary.compact)
                        .foregroundStyle(Ink.mint)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if summary.paused > 0 {
                        Text("\(summary.paused) paused").foregroundStyle(Ink.amber)
                    } else if let expiry = summary.nextExpiry {
                        let soon = ResetRange.day.includes(expiry, now: now)
                        Text(soon ? Countdown.string(until: expiry, now: now) : expiry.formatted(.dateTime.month(.abbreviated).day()))
                            .foregroundStyle(soon ? Ink.amber : Ink.secondary)
                    }
                }
                .font(.system(size: 10, weight: .medium))
                .help(summary.detail)
            } else {
                Text("0").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.secondary).help("No banked resets")
            }
        } else {
            Text("–").foregroundStyle(Ink.muted).help("Reset balance unavailable")
        }
    }

    @ViewBuilder
    private var bottomLine: some View {
        if account.requiresSignIn(at: now) {
            Label("Sign in again to check usage", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Ink.low)
        } else if account.loginEndsSoon(now: now), let end = account.loginEndsAt {
            Label("Sign-in ends in \(Countdown.string(until: end, now: now))",
                  systemImage: "clock.badge.exclamationmark")
                .foregroundStyle(Ink.amber)
        } else if stale {
            Text("Usage out of date · Balance unavailable").foregroundStyle(Ink.amber)
        } else {
            let refills = account.refillLine(now: now)
            Text(refills.isEmpty ? "No refill time reported" : refills)
                .foregroundStyle(Ink.muted)
                .help(refills)
        }
    }
}

struct SeatTag: View {
    let label: String

    private var tint: Color {
        switch label {
        case "Premium": Ink.mint
        case "Pro": Ink.blue
        default: Ink.secondary
        }
    }

    var body: some View {
        Text(label)
            .font(.system(size: 9, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(tint)
            .accessibilityLabel("\(label) seat")
    }
}
