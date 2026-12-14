import SwiftUI

extension MeterVM {
    var remainingLabel: String {
        if remaining > 0 && remaining < 1 { return "<1%" }
        if remaining > 99 && remaining < 100 { return ">99%" }
        return "\(Int(remaining.rounded()))%"
    }

    var remainingColor: Color {
        if remaining <= 10 { return Ink.low }
        if remaining <= 25 { return Ink.amber }
        return Ink.mint
    }
}

/// All meters use the same direction as the capacity ring. A missing window
/// gets a dash so it never looks like an unused or depleted allowance.
struct MeterBar: View {
    let meter: MeterVM?
    let expired: Bool
    let now: Date

    var body: some View {
        if let meter {
            let tint = expired ? Ink.muted : meter.remainingColor
            VStack(alignment: .leading, spacing: 5) {
                Text(meter.remainingLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(expired || meter.remaining <= 25 ? tint : Ink.primary)
                    .monospacedDigit()
                GeometryReader { proxy in
                    Capsule().fill(.white.opacity(0.13))
                        .overlay(alignment: .leading) {
                            Capsule().fill(tint)
                                .frame(width: meter.remaining > 0 ? max(2, proxy.size.width * meter.remaining / 100) : 0)
                        }
                }
                .frame(height: 4)
            }
            .help(description(meter))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(description(meter))
        } else {
            Text("–").foregroundStyle(Ink.muted).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Not reported")
        }
    }

    private func description(_ meter: MeterVM) -> String {
        var line = "\(meter.label) · \(meter.remainingLabel) left · \(Int(meter.pct.rounded()))% used"
        if expired { return line + " · last reading" }
        if let date = meter.resetsAt, date > now {
            line += "\nRefills \(date.formatted(date: .abbreviated, time: .shortened))"
        }
        return line
    }
}
