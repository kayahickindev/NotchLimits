import SwiftUI

/// Text ink tokens used throughout the panel. Color never carries meaning on
/// its own here — severity color lives separately in `Ink.color(for:)` and is
/// always paired with text or an icon at the call site.
enum Ink {
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.62)
    static let muted = Color.white.opacity(0.40)

    /// Claude brand coral — the spark logo and active-account accents.
    static let coral = Color(red: 0xD9 / 255.0, green: 0x77 / 255.0, blue: 0x57 / 255.0)

    /// Severity → color mapping shared by MeterBar (bar fill) and any other
    /// view that needs to color-code a severity (e.g. the relogin warning).
    /// Validated ≥3.6:1 contrast on the panel's dark glass background.
    static func color(for severity: Severity) -> Color {
        switch severity {
        case .normal:
            return Color.white.opacity(0.55)
        case .warning:
            return Color(red: 0xFA / 255.0, green: 0xB2 / 255.0, blue: 0x19 / 255.0)
        case .serious:
            return Color(red: 0xEC / 255.0, green: 0x83 / 255.0, blue: 0x5A / 255.0)
        case .critical:
            return Color(red: 0xD0 / 255.0, green: 0x3B / 255.0, blue: 0x3B / 255.0)
        }
    }
}

/// The Claude spark: 8 petals radiating from a shared center point, each
/// tapering from a point at the center to a rounded tip — a native vector
/// mark, no image assets.
struct ClaudeSpark: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let length = min(rect.width, rect.height) / 2
        let petal = petalPath(length: length, width: length * 0.42)

        var combined = Path()
        for i in 0..<8 {
            var transform = CGAffineTransform(translationX: center.x, y: center.y)
            transform = transform.rotated(by: Double(i) * .pi / 4)
            combined.addPath(petal.applying(transform))
        }
        return combined
    }

    /// One ray: a point at the center widening to a rounded tip at `length`.
    private func petalPath(length: CGFloat, width: CGFloat) -> Path {
        let tip = width / 2
        return Path { p in
            p.move(to: .zero)
            p.addQuadCurve(to: CGPoint(x: length - tip, y: -tip), control: CGPoint(x: length * 0.55, y: -tip))
            p.addArc(center: CGPoint(x: length - tip, y: 0), radius: tip, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            p.addQuadCurve(to: .zero, control: CGPoint(x: length * 0.55, y: tip))
            p.closeSubpath()
        }
    }
}

/// The OpenAI logo (the knot ChatGPT and Codex wear), traced from the
/// official 24×24 glyph (Simple Icons "openai"). Fill it with the default
/// (non-zero) rule; it scales to whatever rect it is given.
struct OpenAIMark: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let scale = side / 24
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
        }
        var path = Path()
        path.move(to: p(22.2819, 9.8211))
        path.addCurve(to: p(21.7662, 4.9103), control1: p(22.8248, 8.1862), control2: p(22.6369, 6.3967))
        path.addCurve(to: p(15.2564, 2.0103), control1: p(20.4571, 2.6316), control2: p(17.8260, 1.4595))
        path.addCurve(to: p(9.4920, 0.1311), control1: p(13.8083, 0.3995), control2: p(11.6112, -0.3168))
        path.addCurve(to: p(4.9807, 4.1818), control1: p(7.3728, 0.5789), control2: p(5.6533, 2.1229))
        path.addCurve(to: p(0.9830, 7.0818), control1: p(3.2928, 4.5279), control2: p(1.8360, 5.5847))
        path.addCurve(to: p(1.7257, 14.1784), control1: p(-0.3404, 9.3568), control2: p(-0.0401, 12.2267))
        path.addCurve(to: p(2.2367, 19.0891), control1: p(1.1808, 15.8125), control2: p(1.3670, 17.6022))
        path.addCurve(to: p(8.7513, 21.9892), control1: p(3.5475, 21.3686), control2: p(6.1803, 22.5406))
        path.addCurve(to: p(13.2599, 24.0000), control1: p(9.8948, 23.2770), control2: p(11.5377, 24.0097))
        path.addCurve(to: p(19.0317, 19.7942), control1: p(15.8937, 24.0024), control2: p(18.2271, 22.3021))
        path.addCurve(to: p(23.0294, 16.8941), control1: p(20.7194, 19.4475), control2: p(22.1760, 18.3908))
        path.addCurve(to: p(22.2819, 9.8212), control1: p(24.3368, 14.6231), control2: p(24.0351, 11.7688))
        path.closeSubpath()
        path.move(to: p(13.2599, 22.4292))
        path.addCurve(to: p(10.3835, 21.3884), control1: p(12.2086, 22.4309), control2: p(11.1903, 22.0624))
        path.addLine(to: p(10.5254, 21.3080))
        path.addLine(to: p(15.3037, 18.5498))
        path.addCurve(to: p(15.6964, 17.8685), control1: p(15.5456, 18.4079), control2: p(15.6949, 18.1490))
        path.addLine(to: p(15.6964, 11.1316))
        path.addLine(to: p(17.7164, 12.3002))
        path.addCurve(to: p(17.7544, 12.3522), control1: p(17.7367, 12.3105), control2: p(17.7508, 12.3298))
        path.addLine(to: p(17.7544, 17.9348))
        path.addCurve(to: p(13.2599, 22.4292), control1: p(17.7491, 20.4148), control2: p(15.7399, 22.4240))
        path.closeSubpath()
        path.move(to: p(3.5992, 18.3038))
        path.addCurve(to: p(3.0646, 15.2901), control1: p(3.0720, 17.3934), control2: p(2.8827, 16.3263))
        path.addLine(to: p(3.2066, 15.3753))
        path.addLine(to: p(7.9896, 18.1335))
        path.addCurve(to: p(8.7702, 18.1335), control1: p(8.2306, 18.2749), control2: p(8.5292, 18.2749))
        path.addLine(to: p(14.6130, 14.7650))
        path.addLine(to: p(14.6130, 17.0974))
        path.addCurve(to: p(14.5798, 17.1589), control1: p(14.6119, 17.1219), control2: p(14.5997, 17.1445))
        path.addLine(to: p(9.7400, 19.9502))
        path.addCurve(to: p(3.5992, 18.3038), control1: p(7.5893, 21.1891), control2: p(4.8416, 20.4525))
        path.closeSubpath()
        path.move(to: p(2.3408, 7.8956))
        path.addCurve(to: p(4.7063, 5.9228), control1: p(2.8717, 6.9794), control2: p(3.7096, 6.2805))
        path.addLine(to: p(4.7063, 11.6000))
        path.addCurve(to: p(5.0942, 12.2765), control1: p(4.7026, 11.8793), control2: p(4.8513, 12.1386))
        path.addLine(to: p(10.9086, 15.6308))
        path.addLine(to: p(8.8885, 16.7993))
        path.addCurve(to: p(8.8175, 16.7993), control1: p(8.8663, 16.8111), control2: p(8.8397, 16.8111))
        path.addLine(to: p(3.9872, 14.0128))
        path.addCurve(to: p(2.3408, 7.8720), control1: p(1.8408, 12.7686), control2: p(1.1047, 10.0230))
        path.closeSubpath()
        path.move(to: p(18.9371, 11.7514))
        path.addLine(to: p(13.1038, 8.3640))
        path.addLine(to: p(15.1192, 7.2000))
        path.addCurve(to: p(15.1902, 7.2000), control1: p(15.1414, 7.1882), control2: p(15.1680, 7.1882))
        path.addLine(to: p(20.0205, 9.9913))
        path.addCurve(to: p(22.2531, 14.2580), control1: p(21.5281, 10.8612), control2: p(22.3979, 12.5234))
        path.addCurve(to: p(19.3440, 18.0955), control1: p(22.1083, 15.9926), control2: p(20.9750, 17.4876))
        path.addLine(to: p(19.3440, 12.4183))
        path.addCurve(to: p(18.9370, 11.7513), control1: p(19.3355, 12.1397), control2: p(19.1808, 11.8863))
        path.closeSubpath()
        path.move(to: p(20.9478, 8.7283))
        path.addLine(to: p(20.8058, 8.6431))
        path.addLine(to: p(16.0323, 5.8613))
        path.addCurve(to: p(15.2469, 5.8613), control1: p(15.7898, 5.7190), control2: p(15.4894, 5.7190))
        path.addLine(to: p(9.4090, 9.2297))
        path.addLine(to: p(9.4090, 6.8974))
        path.addCurve(to: p(9.4374, 6.8359), control1: p(9.4065, 6.8732), control2: p(9.4174, 6.8496))
        path.addLine(to: p(14.2677, 4.0493))
        path.addCurve(to: p(19.0877, 4.2578), control1: p(15.7790, 3.1787), control2: p(17.6573, 3.2599))
        path.addCurve(to: p(20.9479, 8.7093), control1: p(20.5182, 5.2556), control2: p(21.2431, 6.9903))
        path.closeSubpath()
        path.move(to: p(8.3065, 12.8630))
        path.addLine(to: p(6.2865, 11.6992))
        path.addCurve(to: p(6.2485, 11.6425), control1: p(6.2660, 11.6869), control2: p(6.2521, 11.6661))
        path.addLine(to: p(6.2485, 6.0742))
        path.addCurve(to: p(8.8397, 2.0054), control1: p(6.2508, 4.3304), control2: p(7.2605, 2.7449))
        path.addCurve(to: p(13.6242, 2.6205), control1: p(10.4190, 1.2659), control2: p(12.2833, 1.5056))
        path.addLine(to: p(13.4822, 2.7010))
        path.addLine(to: p(8.7040, 5.4590))
        path.addCurve(to: p(8.3113, 6.1403), control1: p(8.4621, 5.6009), control2: p(8.3128, 5.8598))
        path.closeSubpath()
        path.move(to: p(9.4041, 10.4976))
        path.addLine(to: p(12.0061, 8.9978))
        path.addLine(to: p(14.6130, 10.4976))
        path.addLine(to: p(14.6130, 13.4970))
        path.addLine(to: p(12.0156, 14.9967))
        path.addLine(to: p(9.4089, 13.4970))
        path.closeSubpath()
        return path
    }
}
