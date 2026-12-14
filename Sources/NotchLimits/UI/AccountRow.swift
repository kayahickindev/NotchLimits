import SwiftUI

/// One account's row: spark + name, the binding-window big percentage, the
/// meters, and a closing line — every window's countdown, or a relogin warning
/// that takes its place (last-good bars stay visible either way). Row
/// height ≈ 64; the hairline separator between rows is drawn by
/// PanelContent, which owns the list.
struct AccountRow: View {
    let account: AccountVM
    let isSwitching: Bool
    let onSwitch: () -> Void
    static let height: CGFloat = 64

    /// The binding window — the meter with the highest pct, since that's
    /// the one that governs when the account actually throttles.
    private var binding: MeterVM? {
        account.meters.max(by: { $0.pct < $1.pct })
    }

    /// The closing line: every window whose reset is still ahead, in meter
    /// order ("5h resets in 1h 20m · 7d in 2d 19h"). A reset already behind
    /// `now` (stale data) drops out instead of reading "0m".
    private func resetLine(now: Date) -> String {
        let resets = account.meters
            .filter { ($0.resetsAt ?? .distantPast) > now }
            .enumerated()
            .map { i, meter in
                "\(meter.label) \(i == 0 ? "resets in" : "in") \(Countdown.string(until: meter.resetsAt!, now: now))"
            }
        return (resets + (account.isStale ? ["stale"] : [])).joined(separator: " · ")
    }

    private var sparkColor: Color {
        guard !account.needsRelogin, account.isActive else { return Color.white.opacity(0.22) }
        return Ink.coral
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    brandMark
                        .frame(width: 13, height: 13)
                        .shadow(color: Ink.coral.opacity(sparkGlow), radius: 5)
                    Text(account.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Ink.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let seat = account.seatLabel {
                        SeatTag(label: seat)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(account.meters) { MeterBar(meter: $0) }
                }
                closingLine
            }

            Spacer(minLength: 6)
            bigPercent
                .layoutPriority(1)
        }
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .background(account.isActive ? RoundedRectangle(cornerRadius: 12).fill(Ink.coral.opacity(0.08)) : nil)
    }

    /// Claude rows wear the Claude spark; Codex rows the OpenAI mark. Both
    /// light up (coral) only on the active login.
    @ViewBuilder
    private var brandMark: some View {
        if account.isCodex {
            OpenAIMark().fill(sparkColor)
        } else {
            ClaudeSpark().fill(sparkColor)
        }
    }

    private var sparkGlow: Double {
        account.isActive && !account.needsRelogin ? 0.5 : 0
    }

    @ViewBuilder
    private var closingLine: some View {
        if account.needsRelogin {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Ink.color(for: .critical))
                Text("relogin needed")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Ink.color(for: .critical))
            }
        } else if account.isStale || account.loginEndsAt != nil
                    || account.meters.contains(where: { $0.resetsAt != nil }) {
            TimelineView(.everyMinute) { context in
                if account.loginEndsSoon(now: context.date), let ends = account.loginEndsAt {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.badge.exclamationmark")
                            .font(.system(size: 9))
                            .foregroundStyle(Ink.color(for: .warning))
                        Text(ends > context.date
                             ? "sign-in ends in \(Countdown.string(until: ends, now: context.date))"
                             : "sign-in ended")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Ink.color(for: .warning))
                            .lineLimit(1)
                    }
                } else {
                    Text(resetLine(now: context.date))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Ink.muted)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var bigPercent: some View {
        if let binding {
            VStack(alignment: .trailing, spacing: 1) {
                if binding.pct >= 100 {
                    Text("FULL")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Ink.color(for: .critical))
                        .fixedSize()
                } else {
                    Text("\(Int(binding.pct.rounded()))%")
                        .font(.system(size: 17, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(binding.severity == .normal ? Ink.primary : Ink.color(for: binding.severity))
                        .fixedSize()
                }
                Text(binding.label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Ink.muted)
                    .fixedSize()
                // nl-usage marks the live Codex login unswitchable; it still
                // gets the disabled Active pill a live Claude row shows.
                if account.canSwitch || (account.isActive && account.switchArguments != nil) {
                    switchButton
                }
            }
        }
    }

    private var switchButton: some View {
        Button(action: onSwitch) {
            Group {
                if isSwitching {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Ink.coral)
                } else {
                    Text(account.isActive ? "Active" : "Switch")
                        .font(.system(size: 8, weight: .semibold))
                }
            }
            .frame(width: 44, height: 16)
            .foregroundStyle(account.isActive ? Ink.coral : Ink.secondary)
            .background(
                Capsule()
                    .fill(account.isActive ? Ink.coral.opacity(0.14) : Color.white.opacity(0.08))
            )
            .overlay {
                Capsule()
                    .stroke(Color.white.opacity(account.isActive ? 0 : 0.14), lineWidth: 0.5)
            }
        }
        .buttonStyle(.plain)
        .disabled(account.isActive || isSwitching)
        .accessibilityLabel(
            account.isActive
                ? "Active account"
                : "Switch to \(account.displayName)"
        )
    }
}

/// The ChatGPT seat behind a Codex login. Premium and Pro carry color so the
/// bigger allowances stand out; Standard stays neutral.
struct SeatTag: View {
    let label: String

    private var tint: Color {
        switch label {
        case "Premium": return Color(red: 0x10 / 255.0, green: 0xA3 / 255.0, blue: 0x7F / 255.0)
        case "Pro": return Color(red: 0xA7 / 255.0, green: 0x8B / 255.0, blue: 0xFA / 255.0)
        default: return Color.white.opacity(0.55)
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
