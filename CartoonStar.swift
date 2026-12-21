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

// A mouth that stays a smile at low openness and becomes a wide open D-shape at high openness.
// The top edge is straight, and the bottom edge is a quadratic curve whose depth grows with openness.
struct Mouth: Shape {
    var openness: CGFloat

    var animatableData: CGFloat {
        get { openness }
        set { openness = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let depth = rect.height * (0.25 + 0.75 * openness)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.minY + 2 * depth)
        )
        path.closeSubpath()
        return path
    }
}

struct CartoonStar: View {
    let color: Color
    let size: CGFloat
    let delay: Double

    @State private var floating = false  // vertical bob and tilt
    @State private var twinkle = false   // pulsing scale
    @State private var blink = false     // eyelids
    @State private var lookX: CGFloat = 0 // fraction of size, eyes glance sideways
    @State private var mouthOpen: CGFloat = 0.3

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
            withAnimation(.easeInOut(duration: Double.random(in: 0.9...1.5))
                .repeatForever(autoreverses: true)
                .delay(delay)) {
                mouthOpen = 1.0
            }
        }
        .task {
            // Blink at random intervals, and glance in a new direction after each blink
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 2.0...4.5)))
                withAnimation(.easeInOut(duration: 0.08)) { blink = true }
                try? await Task.sleep(for: .milliseconds(130))
                withAnimation(.easeInOut(duration: 0.08)) {
                    blink = false
                    lookX = CGFloat.random(in: -0.03...0.03)
                }
            }
        }
    }

    private var face: some View {
        ZStack {
            // Blush
            Ellipse()
                .fill(Color.pink.opacity(0.6))
                .frame(width: size * 0.1, height: size * 0.05)
                .offset(x: -size * 0.25, y: size * 0.11)
            Ellipse()
                .fill(Color.pink.opacity(0.6))
                .frame(width: size * 0.1, height: size * 0.05)
                .offset(x: size * 0.25, y: size * 0.11)

            VStack(spacing: size * 0.03) {
                HStack(spacing: size * 0.06) {
                    Eye(size: size * 0.17, blink: blink, lookX: lookX * size)
                    Eye(size: size * 0.17, blink: blink, lookX: lookX * size)
                }

                // Open mouth with a tongue, clipped to the mouth shape
                ZStack {
                    Mouth(openness: mouthOpen)
                        .fill(Color(red: 0.36, green: 0.06, blue: 0.20))
                    Ellipse()
                        .fill(Color(red: 1.0, green: 0.45, blue: 0.6))
                        .frame(width: size * 0.12, height: size * 0.07)
                        .offset(y: size * 0.05)
                }
                .frame(width: size * 0.2, height: size * 0.14)
                .clipShape(Mouth(openness: mouthOpen))
            }
            .offset(y: size * 0.06)
        }
    }
}

struct Eye: View {
    let size: CGFloat
    let blink: Bool
    let lookX: CGFloat

    private let iris = Color(red: 0.30, green: 0.18, blue: 0.55)

    var body: some View {
        ZStack {
            Ellipse()
                .fill(.white)

            // Iris, pupil, and two highlights, shifted together to glance sideways
            ZStack {
                Circle()
                    .fill(iris)
                    .frame(width: size * 0.8)
                Circle()
                    .fill(.black)
                    .frame(width: size * 0.4)
                Circle()
                    .fill(.white)
                    .frame(width: size * 0.24)
                    .offset(x: size * 0.14, y: -size * 0.14)
                Circle()
                    .fill(.white)
                    .frame(width: size * 0.1)
                    .offset(x: -size * 0.14, y: size * 0.12)
            }
            .offset(x: lookX, y: size * 0.08)
            .clipShape(Ellipse())

            Ellipse()
                .stroke(Color.black, lineWidth: size * 0.09)
        }
        .frame(width: size, height: size * 1.15)
        .scaleEffect(y: blink ? 0.08 : 1)
    }
}
