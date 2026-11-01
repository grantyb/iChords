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
    /// When set, pulling down past the top runs this and shows the system spinner.
    var onRefresh: (() async -> Void)? = nil
    @ViewBuilder let content: () -> Content

    @State private var metrics = ScrollMetrics()
    @State private var scroller = ScrollViewHandle()
    @State private var ticker = FrameTicker()

    var body: some View {
        scrollView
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

    /// The resolver sits behind the scroll view, not inside its content: a UIKit view
    /// inside the content breaks pull-to-refresh's inset bookkeeping when the view
    /// re-renders mid-refresh, leaving a blank gap above the content.
    @ViewBuilder
    private var scrollView: some View {
        let base = ScrollView { content() }.background(ScrollViewResolver { scroller.scrollView = $0 })
        if let onRefresh {
            base.refreshable { await onRefresh() }
        } else {
            base
        }
    }

    private func syncTicker() {
        if controller.isPlaying {
            scroller.resync()
            ticker.start()
        } else {
            ticker.stop()
            controller.offset = metrics.offset
        }
    }

    /// Advances an accumulated target rather than the reported offset: at low speeds a
    /// frame moves less than a device pixel, which the scroll view rounds away, and
    /// re-reading the offset each frame would never let those fractions add up.
    private func advance(_ dt: TimeInterval) {
        guard scroller.beginFrame(reportedOffset: metrics.offset) else { return }
        let target = scroller.target + CGFloat(controller.pointsPerSecond * dt)
        let end = scroller.maxOffset ?? metrics.maxOffset
        if target >= end {
            scroller.scrollTo(y: end)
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

/// Holds a weak reference to the `UIScrollView` behind the SwiftUI `ScrollView` and
/// the sub-pixel offset auto-scroll is aiming for.
@MainActor
final class ScrollViewHandle {
    weak var scrollView: UIScrollView?
    /// Content offset auto-scroll is driving towards, in content coordinates.
    private(set) var target: CGFloat = 0
    private var needsResync = true

    var userIsInteracting: Bool {
        guard let scrollView else { return false }
        return scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
    }

    /// The furthest a user drag can rest, in content coordinates: the same limit
    /// UIKit applies, so auto-scroll ends exactly where a manual scroll would.
    var maxOffset: CGFloat? {
        guard let scrollView else { return nil }
        let inset = scrollView.adjustedContentInset
        let end = scrollView.contentSize.height + inset.bottom + inset.top - scrollView.bounds.height
        return max(0, end)
    }

    /// Forget the accumulated target; the next frame starts from the real offset.
    func resync() { needsResync = true }

    /// Returns false while the user has hold of the sheet. Once they let go, the
    /// target restarts from wherever they left it.
    func beginFrame(reportedOffset: CGFloat) -> Bool {
        if userIsInteracting { needsResync = true; return false }
        if needsResync { target = reportedOffset; needsResync = false }
        return true
    }

    /// `y` is in content coordinates (0 = top of content).
    func scrollTo(y: CGFloat) {
        target = y
        guard let scrollView else { return }
        let inset = scrollView.adjustedContentInset.top
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y - inset), animated: false)
    }
}

/// Zero-size view that locates the nearest `UIScrollView` around it once it is in the hierarchy.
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

        private var resolved = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            resolveIfNeeded()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            resolveIfNeeded()
        }

        private func resolveIfNeeded() {
            guard !resolved, window != nil, let scrollView = nearestScrollView() else { return }
            resolved = true
            onResolve(scrollView)
        }

        /// Searches only the nearest few ancestors. Pushed screens stay in the navigation
        /// hierarchy, so climbing all the way up could latch onto another song's scroll
        /// view before this one's sibling scroll view exists; unresolved, we retry on the
        /// next layout instead.
        private func nearestScrollView() -> UIScrollView? {
            var view = superview
            for _ in 0..<3 {
                guard let current = view else { return nil }
                if let found = current.firstScrollViewDescendant(excluding: self, depth: 4) { return found }
                view = current.superview
            }
            return nil
        }
    }
}

private extension UIView {
    func firstScrollViewDescendant(excluding excluded: UIView, depth: Int) -> UIScrollView? {
        if self === excluded || depth < 0 { return nil }
        if let scrollView = self as? UIScrollView { return scrollView }
        for sub in subviews {
            if let found = sub.firstScrollViewDescendant(excluding: excluded, depth: depth - 1) { return found }
        }
        return nil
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
