import SwiftUI

// A five-pointed star. innerRatio controls how deep the notches are.
struct StarShape: Shape {
    var innerRatio: CGFloat = 0.52

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * innerRatio

        var path = Path()
        for i in 0..<10 {
            let radius = i.isMultiple(of: 2) ? outer : inner
            let angle = CGFloat(i) * .pi / 5 - .pi / 2 // point the top tip upward
            let point = CGPoint(x: center.x + cos(angle) * radius,
                                y: center.y + sin(angle) * radius)
            if i == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

struct CartoonStar: View {
    let color: Color
    let size: CGFloat
    let delay: Double

    @State private var floating = false // vertical bob and tilt
    @State private var twinkle = false  // pulsing scale
    @State private var blink = false    // eyelids

    var body: some View {
        ZStack {
            // Dark outline, then the colored body, then a rounded edge
            StarShape()
                .stroke(Color.black, style: StrokeStyle(lineWidth: size * 0.07, lineJoin: .round))
            StarShape()
                .fill(color)
            StarShape()
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.035, lineJoin: .round))

            face
        }
        .frame(width: size, height: size)
        .scaleEffect(twinkle ? 1.08 : 0.94)
        .rotationEffect(.degrees(floating ? 5 : -5))
        .offset(y: floating ? -size * 0.08 : size * 0.04)
        .shadow(color: color.opacity(0.8), radius: twinkle ? 14 : 4)
        .onAppear {
            withAnimation(.easeInOut(duration: Double.random(in: 1.6...2.4))
                .repeatForever(autoreverses: true)) {
                floating = true
            }
            withAnimation(.easeInOut(duration: Double.random(in: 0.8...1.4))
                .repeatForever(autoreverses: true)
                .delay(delay)) {
                twinkle = true
            }
        }
        .task {
            // Blink at random intervals
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 2.0...4.5)))
                withAnimation(.easeInOut(duration: 0.08)) { blink = true }
                try? await Task.sleep(for: .milliseconds(130))
                withAnimation(.easeInOut(duration: 0.08)) { blink = false }
            }
        }
    }

    private var face: some View {
        ZStack {
            // Blush
            Ellipse()
                .fill(Color.pink.opacity(0.55))
                .frame(width: size * 0.1, height: size * 0.06)
                .offset(x: -size * 0.26, y: size * 0.12)
            Ellipse()
                .fill(Color.pink.opacity(0.55))
                .frame(width: size * 0.1, height: size * 0.06)
                .offset(x: size * 0.26, y: size * 0.12)

            VStack(spacing: size * 0.02) {
                HStack(spacing: size * 0.08) {
                    Eye(size: size * 0.18, blink: blink)
                    Eye(size: size * 0.18, blink: blink)
                }
                // Smile: the lower half of a circle
                Circle()
                    .trim(from: 0, to: 0.5)
                    .stroke(Color.black, style: StrokeStyle(lineWidth: size * 0.025, lineCap: .round))
                    .frame(width: size * 0.2, height: size * 0.2)
            }
            .offset(y: size * 0.08)
        }
    }
}

struct Eye: View {
    let size: CGFloat
    let blink: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(.white)
            Circle()
                .fill(.black)
                .frame(width: size * 0.55)
                .offset(x: size * 0.05, y: size * 0.05)
            Circle()
                .fill(.white) // shine
                .frame(width: size * 0.2)
                .offset(x: size * 0.12, y: -size * 0.02)
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(Color.black, lineWidth: size * 0.06))
        .scaleEffect(y: blink ? 0.1 : 1)
    }
}
