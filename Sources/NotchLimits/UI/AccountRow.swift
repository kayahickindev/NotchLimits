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

    func usageDescription(at now: Date) -> String {
        let stale = !hasFreshUsage(at: now)
        let meters = self.meters.map { meter in
            var line = "\(meter.label) · \(meter.usedLabel) used"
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

/// Keep the compact account in place while its dates are expanded. Only
/// the explicit Switch button can change the active login.
struct AccountRow: View {
    let account: AccountVM
    let now: Date
    let switching: Int?
    let showsBanked: Bool
    @Binding var settings: DashboardPreferences
    let onSwitch: () -> Void

    @State private var hovering = false
    private var expanded: Bool { settings.isExpanded(account) }
    private var hidden: Bool { settings.hidesEmail(for: account) }
    private var name: String { settings.name(for: account) }
    private var stale: Bool { !account.hasFreshUsage(at: now) }
    private var requiresSignIn: Bool { account.requiresSignIn(at: now) }

    static func baseHeight(banked: Bool) -> CGFloat { banked ? 80 : 64 }

    static func height(for account: AccountVM, now: Date, banked: Bool, expanded: Bool) -> CGFloat {
        baseHeight(banked: banked) + (expanded ? AccountDates.height(for: account, now: now) : 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 4) {
                        identity
                        Button(action: toggleDetails) {
                            VStack(alignment: .leading, spacing: 4) {
                                meters
                                closingLine
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .help(account.usageDescription(at: now))
                        .accessibilityLabel(account.usageDescription(at: now))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    peakAndAction
                }
                if showsBanked {
                    Button(action: toggleDetails) {
                        HStack(spacing: 5) {
                            BankedLine(account: account, now: now)
                            disclosure
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint(expanded ? "Collapse dates" : "Show refill and expiration dates")
                }
            }
            .frame(height: Self.baseHeight(banked: showsBanked))
            if expanded { AccountDates(account: account, now: now) }
        }
        .padding(.horizontal, 10)
        .monospacedDigit()
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(account.isActive ? Ink.coral.opacity(0.08) : expanded ? .white.opacity(0.055) :
                  hovering ? .white.opacity(0.035) : .clear))
        .onHover { hovering = $0 }
    }

    private func toggleDetails() {
        settings.toggleDetails(for: account)
    }

    private var disclosure: some View {
        Image(systemName: expanded ? "chevron.down" : "chevron.right")
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(hovering ? Ink.primary : Ink.muted)
            .accessibilityHidden(true)
    }

    private var identity: some View {
        HStack(spacing: 4) {
            Button(action: toggleDetails) {
                HStack(spacing: 6) {
                    Group {
                        if account.isCodex { OpenAIMark() } else { ClaudeSpark() }
                    }
                    .foregroundStyle(account.isActive && !requiresSignIn ? Ink.coral : .white.opacity(0.24))
                    .frame(width: 13, height: 13)
                    .shadow(color: Ink.coral.opacity(account.isActive && !requiresSignIn ? 0.5 : 0), radius: 5)
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .truncationMode(.middle)
                    if let seat = account.seatLabel { SeatTag(label: seat) }
                    if !showsBanked { disclosure }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(expanded ? "Collapse" : "Expand") \(name)")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .help(hidden ? name : "\(name) · \(account.name(privateMode: true))")
            Button { settings.toggleEmail(for: account) } label: {
                Image(systemName: hidden ? "eye.slash" : "eye")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Ink.secondary)
                    .frame(width: 20, height: 17)
                    .contentShape(Rectangle())
            }
            .opacity(hovering || hidden ? 1 : 0)
            .help(hidden ? "Show this email" : "Hide this email")
            .accessibilityLabel(hidden ? "Show email for \(name)" : "Hide email for \(name)")
        }
    }

    @ViewBuilder
    private var meters: some View {
        if !account.meters.isEmpty {
            ViewThatFits(in: .horizontal) {
                meterLine(width: 56)
                meterLine(width: 43)
                meterLine(width: 30)
            }
            .opacity(stale ? 0.63 : 1)
        }
    }

    private func meterLine(width: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(account.meters.prefix(3)) { meter in
                MeterBar(meter: meter, width: width)
            }
            if account.meters.count > 3 {
                Text("+\(account.meters.count - 3)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Ink.secondary)
            }
        }.fixedSize()
    }

    @ViewBuilder
    private var closingLine: some View {
        if requiresSignIn {
            Label("Sign in again", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Ink.low)
        } else if account.loginEndsSoon(now: now), let end = account.loginEndsAt {
            Label("Sign-in ends in \(Countdown.string(until: end, now: now))", systemImage: "clock.badge.exclamationmark")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Ink.amber)
                .lineLimit(1)
        } else if stale {
            Text("Usage out of date").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.amber)
        } else {
            let times = account.refillLine(now: now)
            Text(times.isEmpty ? "No refill time reported" : times)
                .font(.system(size: 9.5, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(Ink.secondary)
        }
    }

    private var peakAndAction: some View {
        VStack(alignment: .trailing, spacing: 1) {
            if let peak = account.peak {
                Text(peak.pct >= 100 ? "FULL" : peak.usedLabel)
                    .font(.system(size: peak.pct >= 100 ? 15 : 17, weight: .bold))
                    .foregroundStyle(stale ? Ink.muted : peak.severity == .normal ? Ink.primary : Ink.color(for: peak.severity))
                    .help("\(peak.label) · \(peak.usedLabel) used")
                Text(peak.label)
                    .font(.system(size: 9, weight: .medium))
                    .lineLimit(1).foregroundStyle(Ink.muted)
            }
            if !requiresSignIn {
                if account.isActive {
                    pill("Active", tint: Ink.coral)
                } else if account.isPinned {
                    pill("Pinned", tint: Ink.secondary)
                        .help("This login stays in its own Codex home.")
                } else if account.switchCommand(at: now) != nil {
                    Button(action: onSwitch) {
                        pill(switching == account.id ? "…" : "Switch", tint: Ink.primary)
                            .contentShape(Capsule())
                    }
                    .disabled(switching != nil)
                    .accessibilityLabel("Switch to \(name)")
                    .help("Switch to \(name)")
                }
            }
        }
        .frame(width: 48, alignment: .trailing)
    }

    private func pill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .frame(width: 46, height: 17)
            .foregroundStyle(tint)
            .background(Capsule().fill(tint.opacity(account.isActive ? 0.14 : 0.08)))
            .overlay(Capsule().stroke(.white.opacity(account.isActive ? 0 : 0.14), lineWidth: 0.5))
    }
}

/// The ChatGPT seat behind a Codex login. Premium and Pro carry color so the
/// bigger allowances stand out; Standard stays neutral.
struct SeatTag: View {
    let label: String

    private var tint: Color {
        switch label {
        case "Premium": return Ink.mint
        case "Pro": return Color(red: 0.82, green: 0.74, blue: 1)
        default: return Ink.secondary
        }
    }

    var body: some View {
        Text(label)
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .frame(height: 13)
            .background(Capsule().fill(tint.opacity(0.16)))
            .overlay(Capsule().stroke(tint.opacity(0.35), lineWidth: 0.5))
            .fixedSize()
            .accessibilityLabel("\(label) seat")
    }
}
