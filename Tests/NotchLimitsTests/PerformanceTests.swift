import AppKit
import Testing
@testable import NotchLimits

@Test func droppedRootsShareOneBoundedRepairEvenDuringAnActivePass() throws {
    var repairs = RescanSchedule()
    let start = DispatchTime(uptimeNanoseconds: 10_000_000_000)
    let reserved = repairs.reserve(now: start)
    let first = try #require(reserved)
    #expect(first == start + .milliseconds(300))
    for _ in 0..<100 { #expect(repairs.reserve(now: start) == nil) }
    repairs.begin(now: first)
    // A drop during the walk still needs a trailing pass. A storm of
    // subsequent events must neither start another walk nor postpone it.
    let trailing = repairs.reserve(now: first + .milliseconds(50))
    let second = try #require(trailing)
    #expect(second == first + .seconds(30))
    for s in 1..<30 { #expect(repairs.reserve(now: first + .seconds(s)) == nil) }
    repairs.begin(now: second)
    let quiet = second + .seconds(60)
    #expect(repairs.reserve(now: quiet) == quiet + .milliseconds(300))
}

@MainActor @Test func batchedWalkPreservesPartialAppendsMovesAndDeletedHistory() async throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: dir) }
    let root = dir.appendingPathComponent("projects")
    let first = root.appendingPathComponent("first")
    let moved = root.appendingPathComponent("moved")
    for folder in [first, moved] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
    let roots = LogRoots(claude: ClaudeTokens.existing([root.path]).map(\.path), codex: [])
    let store = TokenStore(stateDirectory: dir) { roots }
    let row = Data("{\"type\":\"assistant\",\"message\":{\"usage\":{\"input_tokens\":4}}}\n".utf8)
    for i in 0..<520 { try row.write(to: first.appendingPathComponent("\(i).jsonl")) }
    let old = first.appendingPathComponent("active.jsonl")
    try row.dropLast().write(to: old)
    await store.catchUp()
    #expect(store.total == 520 * 4)
    let new = moved.appendingPathComponent("active.jsonl")
    try fm.moveItem(at: old, to: new)
    try row.write(to: new)
    await store.catchUp()
    #expect(store.total == 521 * 4)
    try fm.moveItem(at: new, to: old)
    try (row + row).write(to: old)
    async let pass: Void = store.catchUp()
    await store.catchUp()
    await pass
    #expect(store.total == 522 * 4)
    store.save()
    try fm.removeItem(at: root)
    let restored = TokenStore(stateDirectory: dir) { roots }
    await restored.catchUp()
    #expect(restored.total == 522 * 4)
}

@MainActor @Test func compactIdleSurfaceKeepsTheTopAnchorAndCancelsOnReentry() async throws {
    let notch = NSRect(x: -860, y: 1025, width: 185, height: 28)
    let idle = HostWindow.idleFrame(for: notch)
    #expect(idle.contains(notch))
    #expect(idle.midX == notch.midX)
    #expect(idle.maxY == notch.maxY)

    guard let geometry = NotchGeometry.detect() else { return }
    let engine = HoverEngine(geometry: geometry)
    let tokens = TokenStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let window = HostWindow(geometry: geometry, engine: engine, store: UsageStore(), tokens: tokens, onQuit: {})
    let initial = window.frame
    let expanded = HostWindow.frame(for: geometry)
    #expect(initial.width * initial.height < expanded.width * expanded.height / 10)
    window.prepare(for: .peeking(target: 1))
    #expect(window.frame == expanded)
    window.prepare(for: .idle)
    window.prepare(for: .open)
    try await Task.sleep(for: .milliseconds(650))
    #expect(window.frame == expanded)
    window.prepare(for: .idle)
    try await Task.sleep(for: .milliseconds(650))
    #expect(window.frame == initial)
    #expect(!window.isVisible)
}

@MainActor @Test func tokenCanvasFitsTheInkAndHaloInsideAWideToolbar() {
    let face = Odometer.Face(size: 26, ink: .white)
    let width = face.canvasWidth(for: 999_999_999_999)
    #expect(width >= 12 * face.cell + 3 * face.sepWidth + 2 * face.size)
    #expect(width < PanelContent.openWidth(notchWidth: 185, columns: 3) / 3)
    #expect(width < face.canvasWidth(for: 1_000_000_000_000))
}
