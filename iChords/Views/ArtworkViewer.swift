import SwiftUI

/// What to show and where it grows from. Presented as one item so the frame and
/// the URL always arrive together.
struct ArtworkPresentation: Identifiable {
    let url: URL
    /// The thumbnail's frame in screen coordinates at the moment it was tapped.
    let sourceFrame: CGRect
    var id: String { url.absoluteString }
}

/// Full-screen artwork that grows out of the header thumbnail. Pinch or double-tap
/// to zoom, drag to pan while zoomed, and flick the unzoomed image in any direction
/// to send it away, revealing the thumbnail still sitting underneath.
struct ArtworkViewer: View {
    let presentation: ArtworkPresentation
    @Environment(\.dismiss) private var dismiss
    @State private var expanded = false
    @State private var zoom = ZoomState()

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(expanded ? zoom.backdropOpacity : 0)
                image
                    .frame(width: proxy.size.width, height: proxy.size.width)
                    .clipped()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .modifier(GrowFromThumbnail(progress: expanded ? 1 : 0, source: presentation.sourceFrame))
                    .scaleEffect(zoom.scale)
                    .offset(zoom.offset)
                    .gesture(drag.simultaneously(with: magnify))
                    .onTapGesture(count: 2) { withAnimation(.spring(duration: 0.3)) { zoom.toggleZoom() } }
            }
        }
        .ignoresSafeArea()
        .presentationBackground(.clear)
        .statusBarHidden()
        .onAppear { withAnimation(.spring(duration: 0.35)) { expanded = true } }
    }

    private var image: some View {
        AsyncImage(url: presentation.url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            ProgressView().tint(.white)
        }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { zoom.magnify(to: $0.magnification) }
            .onEnded { _ in withAnimation(.spring(duration: 0.3)) { zoom.endMagnify() } }
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { zoom.drag(to: $0.translation) }
            .onEnded { value in
                if zoom.shouldDismiss(after: value) {
                    flingAway(value)
                } else {
                    withAnimation(.spring(duration: 0.3)) { zoom.endDrag() }
                }
            }
    }

    /// Carries the image on in the flick's direction while the backdrop fades, then
    /// removes the cover without animation so the thumbnail is simply there beneath.
    private func flingAway(_ value: DragGesture.Value) {
        withAnimation(.easeOut(duration: 0.25)) { zoom.fling(along: value) }
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            withTransaction(Transaction.instant) { dismiss() }
        }
    }
}

/// Zooms a full-width image out of the thumbnail's frame: one affine transform per
/// frame, scaling about the image centre and translating towards the thumbnail, so
/// scale and position can never drift apart. Corners stay square throughout.
private struct GrowFromThumbnail: GeometryEffect {
    var progress: CGFloat
    let source: CGRect

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// `size` is the full screen: the image sits centred in a screen-sized frame.
    nonisolated func effectValue(size: CGSize) -> ProjectionTransform {
        let startScale = max(0.01, source.width / size.width)
        let scale = startScale + (1 - startScale) * progress
        let dx = (source.midX - size.width / 2) * (1 - progress)
        let dy = (source.midY - size.height / 2) * (1 - progress)
        let transform = CGAffineTransform(translationX: size.width / 2 + dx, y: size.height / 2 + dy)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -size.width / 2, y: -size.height / 2)
        return ProjectionTransform(transform)
    }
}

extension Transaction {
    /// A transaction with animations disabled, for state changes that must not animate.
    static var instant: Transaction {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return transaction
    }
}

/// Zoom and pan state for `ArtworkViewer`. Below 1× the drag is a dismiss flick;
/// above it the drag pans the image.
struct ZoomState {
    private(set) var scale: CGFloat = 1
    private(set) var offset: CGSize = .zero
    private var settledScale: CGFloat = 1
    private var settledOffset: CGSize = .zero
    private var isFlung = false

    private static let maxScale: CGFloat = 4
    private static let dismissDistance: CGFloat = 120
    private static let dismissSpeed: CGFloat = 900

    var isZoomed: Bool { settledScale > 1 }

    /// Fades the backdrop as an unzoomed image is dragged away.
    var backdropOpacity: Double {
        if isFlung { return 0 }
        guard !isZoomed else { return 1 }
        let distance = hypot(offset.width, offset.height)
        return max(0.3, 1 - Double(distance / 400))
    }

    mutating func magnify(to magnification: CGFloat) {
        scale = min(Self.maxScale, max(0.8, settledScale * magnification))
    }

    mutating func endMagnify() {
        settledScale = max(1, scale)
        scale = settledScale
        if settledScale == 1 { settledOffset = .zero; offset = .zero }
    }

    mutating func toggleZoom() {
        settledScale = isZoomed ? 1 : 2.5
        scale = settledScale
        settledOffset = .zero
        offset = .zero
    }

    mutating func drag(to translation: CGSize) {
        offset = CGSize(width: settledOffset.width + translation.width, height: settledOffset.height + translation.height)
    }

    mutating func endDrag() {
        settledOffset = isZoomed ? offset : .zero
        offset = settledOffset
    }

    /// Sends the image well off screen along the flick, or along the drag if the
    /// flick was too slow to have a clear direction.
    mutating func fling(along value: DragGesture.Value) {
        let speed = hypot(value.velocity.width, value.velocity.height)
        let direction = speed > Self.dismissSpeed ? value.velocity : value.translation
        let length = max(1, hypot(direction.width, direction.height))
        offset = CGSize(width: offset.width + direction.width / length * 1500,
                        height: offset.height + direction.height / length * 1500)
        isFlung = true
    }

    /// A flick or a long drag while unzoomed dismisses the viewer.
    func shouldDismiss(after value: DragGesture.Value) -> Bool {
        guard !isZoomed else { return false }
        let distance = hypot(value.translation.width, value.translation.height)
        let speed = hypot(value.velocity.width, value.velocity.height)
        return distance > Self.dismissDistance || speed > Self.dismissSpeed
    }
}
