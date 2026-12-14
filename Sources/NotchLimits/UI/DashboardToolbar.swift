import SwiftUI

/// Keep the animated token counter mounted when a different mode is selected.
/// The view under the camera is wide enough for one line on a three-group Mac.
struct DashboardToolbar: View {
    @Binding var settings: DashboardPreferences
    let tokens: TokenStore
    let total: BankedTotal
    let columns: Int
    let lastUpdated: Date?
    let refresh: () -> Void
    let quit: () -> Void

    static func height(columns: Int) -> CGFloat { columns >= 3 ? 68 : 100 }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                TokenHero(tokens: tokens)
                if columns >= 2 {
                    HStack(spacing: 12) {
                        modes
                        if columns >= 3 { choices }
                        Spacer()
                        utilities
                    }
                }
            }
            if columns == 1 {
                HStack {
                    modes
                    Spacer()
                    utilities
                }
            } else if columns == 2 {
                choices
            }
        }
        .padding(.horizontal, 16)
        .frame(height: Self.height(columns: columns))
    }

    private var modes: some View {
        HStack(spacing: 2) {
            tab("Capacity", icon: "chart.bar.fill", mode: .capacity)
            tab(total.count > 0 && columns > 1 ? "Resets \(total.count)\(total.unknown > 0 ? "+" : "")" : "Resets",
                icon: total.expiringSoon > 0 ? "clock.badge.exclamationmark" : "ticket.fill", mode: .resets)
                .help(total.expiringSoon > 0 ? "\(total.expiringSoon) expiring within 24 hours" : "Compare expirations with refills")
        }
        .padding(3)
        .background(.black.opacity(0.25), in: Capsule())
        .overlay(Capsule().stroke(Ink.hairline, lineWidth: 0.7))
        .fixedSize()
    }

    private func tab(_ label: String, icon: String, mode: DashboardPreferences.Mode) -> some View {
        let selected = settings.mode == mode
        let urgent = mode == .resets && total.expiringSoon > 0
        return Button {
            if mode == .capacity { settings.range = .all }
            settings.mode = mode
        } label: {
            HStack(spacing: 5) {
                if columns > 1 { Image(systemName: icon).font(.system(size: 10)) }
                Text(label)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(urgent ? Ink.amber : selected ? Ink.primary : Ink.secondary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(.white.opacity(selected ? 0.17 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(DashboardTabStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var choices: some View { DashboardChoices(settings: $settings) }

    private var utilities: some View {
        HStack(spacing: 9) {
            if columns > 1 {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(updateText(now: context.date))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Ink.muted)
                        .monospacedDigit()
                }
                .fixedSize()
            }
            Button { settings.privateMode.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: settings.privateMode ? "eye.slash" : "eye")
                    if columns != 2 {
                        Text(settings.privateMode ? "Emails hidden" : "Hide emails")
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 9)
                .frame(height: 25)
                .foregroundStyle(settings.privateMode ? Ink.blue : Ink.secondary)
                .background(Capsule().fill(settings.privateMode ? Ink.blue.opacity(0.12) : .white.opacity(0.06)))
                .overlay(Capsule().stroke(settings.privateMode ? Ink.blue.opacity(0.24) : Ink.hairline, lineWidth: 0.7))
            }
            .help(settings.privateMode ? "Show account emails" : "Hide emails and use stable slot numbers")
            .accessibilityLabel(settings.privateMode ? "Show account emails" : "Hide account emails")
            Button(action: refresh) {
                Image(systemName: "arrow.clockwise").frame(width: 22, height: 24).contentShape(Rectangle())
            }
            .help("Refresh usage")
            .accessibilityLabel("Refresh usage")
            Button(action: quit) {
                Image(systemName: "xmark.circle.fill").frame(width: 20, height: 24).contentShape(Rectangle())
            }
            .foregroundStyle(Ink.muted)
            .help("Quit NotchLimits")
            .accessibilityLabel("Quit NotchLimits")
        }
        .buttonStyle(.plain)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Ink.secondary)
    }

    private func updateText(now: Date) -> String {
        guard let lastUpdated else { return "Checking…" }
        let seconds = max(0, Int(now.timeIntervalSince(lastUpdated)))
        if seconds < 60 { return "Checked \(seconds)s ago" }
        if seconds < 3600 { return "Checked \(seconds / 60)m ago" }
        return "Checked \(seconds / 3600)h ago"
    }
}

struct DashboardChoices: View {
    @Binding var settings: DashboardPreferences

    var body: some View {
        HStack(spacing: 1) {
            if settings.mode == .capacity {
                choice("Weekly left", "Usable accounts first, then most weekly capacity left", selected: settings.order == .weekly) { settings.order = .weekly }
                choice("Banked", "Most confirmed resets first within each group", selected: settings.order == .banked) { settings.order = .banked }
                choice("Plan", "Original account order, with Codex sorted by seat", selected: settings.order == .original) { settings.order = .original }
            } else {
                choice("All", "All confirmed resets, including those without an expiry", selected: settings.range == .all) { settings.range = .all }
                choice("24h", "Resets expiring in the next 24 hours", selected: settings.range == .day) { settings.range = .day }
                choice("7 days", "Resets expiring in the next 7 days", selected: settings.range == .week) { settings.range = .week }
            }
        }
        .padding(2)
        .background(.black.opacity(0.18), in: Capsule())
        .fixedSize()
    }

    private func choice(_ title: String, _ hint: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(selected ? Ink.primary : Ink.secondary)
                .padding(.horizontal, 8)
                .frame(height: 21)
                .background(Capsule().fill(.white.opacity(selected ? 0.14 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(DashboardTabStyle())
        .help(hint)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Match the hit area to the segmented control, so hover and press feedback
/// never widens the neighbouring segment or moves a target under the mouse.
private struct DashboardTabStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(configuration.isPressed ? 0.14 : hovering ? 0.07 : 0), in: Capsule())
            .onHover { hovering = $0 }
    }
}
