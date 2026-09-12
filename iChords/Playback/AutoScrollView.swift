import SwiftUI
import QuartzCore

/// A vertically scrolling sheet that advances at a steady points-per-second rate
/// while playing. The user can drag freely at any time; auto-scroll pauses during
/// the drag and resumes from wherever they let go.
///
/// Scrolling is driven by setting the underlying `UIScrollView`'s content offset
/// directly rather than through `ScrollPosition`. UIKit never cancels a touch for
/// a direct offset change, so a user drag always takes over cleanly.
struct AutoScrollView<Content: View>: View {
    let controller: AutoScrollController
    @ViewBuilder let content: () -> Content

    @State private var metrics = ScrollMetrics()
    @State private var scroller = ScrollViewHandle()
    @State private var ticker = FrameTicker()

    var body: some View {
        ScrollView {
            content().background(ScrollViewResolver { scroller.scrollView = $0 })
        }
        .onScrollGeometryChange(for: ScrollMetrics.self, of: ScrollMetrics.init) { _, new in
            metrics = new
            restoreOffsetIfPending()
        }
        .onScrollPhaseChange { _, phase in
            if phase == .idle { controller.offset = metrics.offset }
        }
        .onChange(of: controller.isPlaying) { syncTicker() }
        .onAppear { ticker.onFrame = advance }
        .onDisappear { ticker.stop() }
    }

    private func syncTicker() {
        if controller.isPlaying {
            ticker.start()
        } else {
            ticker.stop()
            controller.offset = metrics.offset
        }
    }

    private func advance(_ dt: TimeInterval) {
        guard !scroller.userIsInteracting else { return }
        let target = metrics.offset + CGFloat(controller.pointsPerSecond * dt)
        if target >= metrics.maxOffset {
            scroller.scrollTo(y: metrics.maxOffset)
            controller.reachedEnd()
        } else {
            scroller.scrollTo(y: target)
        }
    }

    private func restoreOffsetIfPending() {
        guard let pending = controller.pendingRestoreOffset, metrics.maxOffset > 0 else { return }
        scroller.scrollTo(y: min(pending, metrics.maxOffset))
        controller.pendingRestoreOffset = nil
    }
}

private struct ScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var maxOffset: CGFloat = 0

    init() {}

    /// Offsets are in content coordinates (0 = top of content); `contentOffset`
    /// itself is inset-relative.
    init(_ geometry: ScrollGeometry) {
        let insets = geometry.contentInsets
        offset = geometry.contentOffset.y + insets.top
        let visibleHeight = geometry.containerSize.height - insets.top - insets.bottom
        maxOffset = max(0, geometry.contentSize.height - visibleHeight)
    }
}

/// Holds a weak reference to the `UIScrollView` behind the SwiftUI `ScrollView`.
@MainActor
final class ScrollViewHandle {
    weak var scrollView: UIScrollView?

    var userIsInteracting: Bool {
        guard let scrollView else { return false }
        return scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
    }

    /// `y` is in content coordinates (0 = top of content).
    func scrollTo(y: CGFloat) {
        guard let scrollView else { return }
        let inset = scrollView.adjustedContentInset.top
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y - inset), animated: false)
    }
}

/// Zero-size view that locates its enclosing `UIScrollView` once it is in the hierarchy.
private struct ScrollViewResolver: UIViewRepresentable {
    let onResolve: (UIScrollView) -> Void

    func makeUIView(context: Context) -> ResolverView { ResolverView(onResolve: onResolve) }
    func updateUIView(_ uiView: ResolverView, context: Context) {}

    final class ResolverView: UIView {
        let onResolve: (UIScrollView) -> Void

        init(onResolve: @escaping (UIScrollView) -> Void) {
            self.onResolve = onResolve
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let scrollView = enclosingScrollView() { onResolve(scrollView) }
        }

        private func enclosingScrollView() -> UIScrollView? {
            var view = superview
            while let current = view {
                if let scrollView = current as? UIScrollView { return scrollView }
                view = current.superview
            }
            return nil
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
