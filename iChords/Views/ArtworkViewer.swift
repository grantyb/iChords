import SwiftUI

/// Full-screen artwork: pinch or double-tap to zoom, drag to pan while zoomed,
/// and flick the unzoomed image in any direction to dismiss.
struct ArtworkViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = ZoomState()

    var body: some View {
        ZStack {
            Color.black.opacity(zoom.backdropOpacity).ignoresSafeArea()
            image
                .scaleEffect(zoom.scale)
                .offset(zoom.offset)
                .gesture(drag.simultaneously(with: magnify))
                .onTapGesture(count: 2) { withAnimation(.spring(duration: 0.3)) { zoom.toggleZoom() } }
        }
        .presentationBackground(.clear)
        .statusBarHidden()
    }

    private var image: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: .fit)
        } placeholder: {
            ProgressView().tint(.white)
        }
        .frame(maxWidth: .infinity)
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

    /// Carries the image on in the flick's direction and fades the backdrop, then
    /// dismisses once it is out of sight so the system slide-down is never seen.
    private func flingAway(_ value: DragGesture.Value) {
        withAnimation(.easeOut(duration: 0.25)) { zoom.fling(along: value) }
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            dismiss()
        }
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
