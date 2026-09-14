import SwiftUI
import UIKit

// MARK: - Tab line renderer

struct TabLineView: View {
    let text: String

    var body: some View {
        let font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let cw = ("0" as NSString).size(withAttributes: [.font: font]).width
        let ch = font.lineHeight
        let chars = Array(text)

        GeometryReader { geo in
        Canvas { context, size in
            guard !chars.isEmpty, size.width > 0 else { return }

            let naturalWidth = CGFloat(chars.count) * cw
            if naturalWidth > size.width {
                context.concatenate(CGAffineTransform(scaleX: size.width / naturalWidth, y: 1))
            }

            let midY = size.height / 2
            var i = 0

            while i < chars.count {
                let x = CGFloat(i) * cw
                let c = chars[i]

                if c == "-" {
                    var j = i
                    while j < chars.count && chars[j] == "-" { j += 1 }
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: midY))
                    p.addLine(to: CGPoint(x: CGFloat(j) * cw, y: midY))
                    context.stroke(p, with: .color(Color.secondary.opacity(0.5)), lineWidth: 0.75)
                    i = j

                } else if c == "|" {
                    var p = Path()
                    p.move(to: CGPoint(x: x + cw / 2, y: 0))
                    p.addLine(to: CGPoint(x: x + cw / 2, y: size.height))
                    context.stroke(p, with: .color(Color.secondary.opacity(0.5)), lineWidth: 0.75)
                    i += 1

                } else if c.isNumber {
                    var j = i
                    while j < chars.count && chars[j].isNumber { j += 1 }
                    let numStr = String(chars[i..<j])
                    let numWidth = CGFloat(j - i) * cw

                    var p = Path()
                    p.move(to: CGPoint(x: x, y: midY))
                    p.addLine(to: CGPoint(x: x + numWidth, y: midY))
                    context.stroke(p, with: .color(Color.secondary.opacity(0.2)), lineWidth: 0.75)

                    let numColor = Color.primary
                    let label = context.resolve(
                        Text(numStr)
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundColor(numColor)
                    )
                    context.draw(label, at: CGPoint(x: x + numWidth / 2, y: midY), anchor: .center)
                    i = j

                } else {
                    let label = context.resolve(
                        Text(String(c))
                            .font(.system(size: 13, weight: .regular, design: .monospaced))
                            .foregroundColor(Color.secondary)
                    )
                    context.draw(label, at: CGPoint(x: x + cw / 2, y: midY), anchor: .center)
                    i += 1
                }
            }
        }
        } // GeometryReader
        .frame(maxWidth: .infinity, minHeight: ch, maxHeight: ch)
    }
}

// MARK: - Corner radius helper

extension View {
    func cornerRadius(_ radius: CGFloat, corners: UIRectCorner) -> some View {
        clipShape(RoundedCorner(radius: radius, corners: corners))
    }
}

struct RoundedCorner: Shape {
    var radius: CGFloat
    var corners: UIRectCorner

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}

/// Brief bottom-of-screen notice that fades in and out as `text` comes and goes.
struct ToastView: View {
    let text: String?

    var body: some View {
        ZStack {
            if let text {
                Text(text)
                    .font(.subheadline)
                    .foregroundColor(Color.primary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(.tertiarySystemBackground), in: Capsule())
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
                    .padding(.horizontal, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: text)
        .allowsHitTesting(false)
    }
}
