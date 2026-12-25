import AppKit
import SwiftUI

/// The single, always-present window. Borderless and non-activating so it
/// never steals focus from whatever app is frontmost. The full backing
/// surface is needed only during interaction and animation. Click-through
/// in `.idle`/`.peeking`, interactive in `.open`
/// (toggled by AppDelegate as it observes `engine.phase`).
@MainActor
final class HostWindow: NSPanel {
    private let engine: HoverEngine
    private var collapse: Task<Void, Never>?

    /// Fixed panel width: generous enough to contain the widest open shape
    /// (the full three-column panel, so a Team or Codex column arriving never
    /// needs a resize) plus room for its drop shadow to blur into. Height is
    /// derived per-screen at init from the geometry's maxOpenPanelHeight, so
    /// the window never caps the account list.
    static func panelWidth(notchWidth: CGFloat) -> CGFloat {
        PanelContent.openWidth(notchWidth: notchWidth, columns: 3) + 80
    }

    /// Size of the open panel shape, pushed by MorphShell whenever its open
    /// target changes. `openPanelRect` gives HoverEngine the REAL panel rect
    /// for its stay-open hit test — the window is taller than a typical
    /// panel, so the raw frame would hold the panel open with the cursor
    /// far below it.
    private var openPanelSize: CGSize = .zero

    var openPanelRect: NSRect {
        guard openPanelSize != .zero else { return frame }
        return NSRect(
            x: frame.midX - openPanelSize.width / 2,
            y: frame.maxY - openPanelSize.height,
            width: openPanelSize.width,
            height: openPanelSize.height
        )
    }

    init(geometry: NotchGeometry, engine: HoverEngine, store: UsageStore, tokens: TokenStore, onQuit: @escaping () -> Void) {
        self.engine = engine

        let frame = Self.idleFrame(for: geometry.notchRect)
        let size = frame.size

        // NSWindow's true designated initializer omits `screen:` — that
        // variant is a convenience initializer, and calling it via
        // `super.init` from a subclass crashes at runtime ("unimplemented
        // initializer") because the designated one is never overridden.
        // `frame` is already in absolute global coordinates (derived from
        // `geometry.screen.frame`), so AppKit places it on the right
        // display without needing the screen parameter.
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        ignoresMouseEvents = true
        // `isFloatingPanel`'s setter internally reassigns the window's raw
        // CGWindowLevel to NSWindow.Level.floating (3) as a side effect —
        // setting it clobbers a `.level` assigned earlier. The spec calls
        // for `.statusBar` (25), so it must be (re-)applied last to win.
        level = .statusBar

        let hosting = NSHostingView(rootView: MorphShell(
            engine: engine, store: store, tokens: tokens, onQuit: onQuit,
            onOpenPanelSize: { [weak self] size in self?.openPanelSize = size }
        ))
        // NSHostingView's default sizingOptions push the SwiftUI content's
        // fitting size onto the window as min/max constraints — on a
        // borderless panel that RESIZES the window to the morph shape's
        // current model size every layout pass, collapsing this "fixed"
        // full-height frame to the 32pt idle pill and then dragging the
        // window (and the content view's anchor inside it) around during
        // every peek/pop animation. That churn is what detached the peek
        // from the screen top and slid the open cutout off the physical
        // notch. Empty sizingOptions + an autoresizing fill keep the window
        // fixed throughout each peek, pop and collapse.
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = CGColor.clear
        contentView = hosting
    }

    /// Centered on the notch band, top flush with that screen's top edge.
    static func frame(for geometry: NotchGeometry) -> NSRect {
        let size = NSSize(
            width: panelWidth(notchWidth: geometry.notchRect.width),
            height: geometry.maxOpenPanelHeight + geometry.notchRect.height + 40
        )
        let origin = NSPoint(
            x: geometry.panelAnchorX - size.width / 2,
            y: geometry.screen.frame.maxY - size.height
        )
        return NSRect(origin: origin, size: size).integral
    }

    /// Keep the same top anchor and a small antialiasing margin around
    /// the idle pill, including the synthetic one on an external screen.
    static func idleFrame(for notch: NSRect) -> NSRect {
        NSRect(x: notch.minX - 4, y: notch.minY - 4, width: notch.width + 8, height: notch.height + 4).integral
    }

    /// The panel stays ordered in so hover still wakes immediately. Expand
    /// before SwiftUI begins the peek. Wait out the close spring before
    /// shrinking the transparent backing surface, cancelling on re-entry.
    func prepare(for phase: PanelPhase) {
        collapse?.cancel()
        collapse = nil
        if phase != .idle {
            let active = Self.frame(for: engine.geometry)
            if frame != active { setFrame(active, display: false) }
        } else if frame != Self.idleFrame(for: engine.geometry.notchRect) {
            collapse = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
                guard let self, self.engine.phase == .idle else { return }
                self.apply(self.engine.geometry)
            }
        }
    }

    /// A screen change resets the engine to idle immediately.
    func apply(_ geometry: NotchGeometry) {
        collapse?.cancel()
        collapse = nil
        setFrame(Self.idleFrame(for: geometry.notchRect), display: true)
    }

    // Borderless windows default to `canBecomeKey == false`; override so
    // the panel can take key status (for Esc / scroll / click) while open,
    // without ever activating the owning app.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // AppKit silently pushes any window's requested frame down so its top
    // edge never overlaps the menu bar — even for borderless panels above
    // `.mainMenu` level. That breaks "top flush with screen top" (the whole
    // point is drawing fused with the notch), so this window's fixed frame
    // must be exempted from that constraint entirely.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func cancelOperation(_ sender: Any?) {
        engine.requestClose()
    }
}
