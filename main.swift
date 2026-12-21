import SwiftUI

struct StarryApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    private let palette: [Color] = [
        Color(red: 1.00, green: 0.84, blue: 0.29), // gold
        Color(red: 1.00, green: 0.56, blue: 0.69), // pink
        Color(red: 0.50, green: 0.86, blue: 1.00), // cyan
        Color(red: 0.71, green: 0.61, blue: 1.00), // lavender
        Color(red: 0.55, green: 1.00, blue: 0.77)  // mint
    ]

    // Random normalized positions for background sparkles
    @State private var sparkles: [CGPoint] = (0..<50).map { _ in
        CGPoint(x: CGFloat.random(in: 0...1), y: CGFloat.random(in: 0...1))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.06, green: 0.04, blue: 0.22),
                        Color(red: 0.22, green: 0.10, blue: 0.40)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ForEach(Array(sparkles.enumerated()), id: \.offset) { index, point in
                    Sparkle(delay: Double(index) * 0.1)
                        .position(x: point.x * geo.size.width, y: point.y * geo.size.height)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170))], spacing: 30) {
                    ForEach(Array(palette.enumerated()), id: \.offset) { index, color in
                        CartoonStar(color: color, size: 150, delay: Double(index) * 0.3)
                    }
                    ForEach(Array(palette.enumerated()), id: \.offset) { index, color in
                        CartoonStar(color: color, size: 110, delay: Double(index) * 0.2 + 0.5)
                    }
                }
                .padding(40)
            }
        }
    }
}

struct Sparkle: View {
    let delay: Double
    @State private var on = false

    var body: some View {
        Circle()
            .fill(.white)
            .frame(width: 3, height: 3)
            .opacity(on ? 0.9 : 0.1)
            .onAppear {
                withAnimation(
                    .easeInOut(duration: Double.random(in: 1.0...2.5))
                        .repeatForever(autoreverses: true)
                        .delay(delay)
                ) {
                    on = true
                }
            }
    }
}

StarryApp.main()
