import SwiftUI
import QuartzCore

/// A vertically scrolling sheet that advances at a steady points-per-second rate
/// while playing. The user can drag freely at any time; auto-scroll pauses during
/// the drag and resumes from wherever they let go.
struct AutoScrollView<Content: View>: View {
    let controller: AutoScrollController
    @ViewBuilder let content: () -> Content

    @State private var position = ScrollPosition(edge: .top)
    @State private var metrics = ScrollMetrics()
    @State private var userIsScrolling = false
    @State private var ticker = FrameTicker()

    var body: some View {
        ScrollView { content() }
            .scrollPosition($position)
            .onScrollGeometryChange(for: ScrollMetrics.self, of: ScrollMetrics.init) { _, new in
                metrics = new
                restoreOffsetIfPending()
            }
            .onScrollPhaseChange { _, phase in
                userIsScrolling = phase.isUserDriven
                syncTicker()
            }
            .onChange(of: controller.isPlaying) { syncTicker() }
            .onAppear { ticker.onFrame = advance }
            .onDisappear { ticker.stop() }
    }

    private func syncTicker() {
        if controller.isPlaying && !userIsScrolling {
            ticker.start()
        } else {
            ticker.stop()
            controller.offset = metrics.offset
        }
    }

    private func advance(_ dt: TimeInterval) {
        let target = metrics.offset + CGFloat(controller.pointsPerSecond * dt)
        if target >= metrics.maxOffset {
            position.scrollTo(y: metrics.maxOffset)
            controller.reachedEnd()
        } else {
            position.scrollTo(y: target)
        }
    }

    private func restoreOffsetIfPending() {
        guard let pending = controller.pendingRestoreOffset, metrics.maxOffset > 0 else { return }
        position.scrollTo(y: min(pending, metrics.maxOffset))
        controller.pendingRestoreOffset = nil
    }
}

private struct ScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var maxOffset: CGFloat = 0

    init() {}

    /// Offsets are in content coordinates (0 = top of content), which is what
    /// `ScrollPosition.scrollTo(y:)` expects; `contentOffset` itself is inset-relative.
    init(_ geometry: ScrollGeometry) {
        let insets = geometry.contentInsets
        offset = geometry.contentOffset.y + insets.top
        let visibleHeight = geometry.containerSize.height - insets.top - insets.bottom
        maxOffset = max(0, geometry.contentSize.height - visibleHeight)
    }
}

private extension ScrollPhase {
    var isUserDriven: Bool {
        switch self {
        case .tracking, .interacting, .decelerating: return true
        case .idle, .animating: return false
        @unknown default: return false
        }
    }
}

/// Wraps CADisplayLink and reports the frame interval to `onFrame`.
@MainActor
final class FrameTicker {
    var onFrame: ((TimeInterval) -> Void)?
    private var link: CADisplayLink?

    func start() {
        guard link == nil else { return }
        let target = Target { [weak self] dt in self?.onFrame?(dt) }
        let link = CADisplayLink(target: target, selector: #selector(Target.step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    private final class Target: NSObject {
        let handler: (TimeInterval) -> Void
        init(handler: @escaping (TimeInterval) -> Void) { self.handler = handler }
        @objc func step(_ link: CADisplayLink) { handler(link.targetTimestamp - link.timestamp) }
    }
}
