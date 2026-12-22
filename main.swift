import SwiftUI
import AVFoundation
import Combine
import AppKit

struct StarryApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// MARK: - Music playback

/// Loads `twinkle_twinkle_little_star.mid` from the app bundle and renders it
/// to WAV data at runtime with `SongRenderer` (AVAudioEngine offline rendering
/// of the system DLS soundbank), then loops that WAV with NSSound.
///
/// Rendering runs off the main thread so the window appears immediately.
/// `start()` remembers that it was asked to play and starts the sound as soon
/// as rendering finishes.
///
/// Rendering is offline rather than a live AVAudioEngine because the engine's
/// output unit refuses to start on some machines (OSStatus -10852); NSSound
/// goes through the AudioServices path, which works there.
final class StarMusicPlayer: ObservableObject {
    private var sound: NSSound?
    private var wantsToPlay = false

    @Published private(set) var isPlaying = false
    @Published private(set) var lastError: String?

    init() {
        guard let url = Bundle.main.url(forResource: "twinkle_twinkle_little_star",
                                        withExtension: "mid") else {
            let message = "twinkle_twinkle_little_star.mid missing from bundle"
            lastError = message
            print("Starry: failed: \(message)")
            return
        }
        let midiURL = url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let midi = try Data(contentsOf: midiURL)
                let wav = try SongRenderer.wavData(fromMIDI: midi)
                print("Starry: rendered WAV, \(wav.count) bytes")
                DispatchQueue.main.async {
                    guard let self else { return }
                    guard let loaded = NSSound(data: wav) else {
                        let message = "could not create sound from rendered MIDI"
                        self.lastError = message
                        print("Starry: failed: \(message)")
                        return
                    }
                    loaded.loops = true
                    self.sound = loaded
                    if self.wantsToPlay {
                        self.wantsToPlay = false
                        self.play(loaded)
                    }
                }
            } catch {
                print("Starry: failed: \(error)")
                DispatchQueue.main.async {
                    self?.lastError = "\(error)"
                }
            }
        }
    }

    /// Start `player` and record the outcome. If NSSound refuses to start,
    /// `isPlaying` stays false and `lastError` explains why, so a later
    /// `start()` (next `onAppear`) can try again.
    private func play(_ player: NSSound) {
        let started = player.play()
        isPlaying = started
        if !started {
            let message = "NSSound.play() returned false"
            lastError = message
            print("Starry: failed: \(message)")
        }
        print("Starry: NSSound.play() returned \(started)")
    }

    func start() {
        guard !isPlaying else { return }
        wantsToPlay = true
        if let sound {
            wantsToPlay = false
            play(sound)
        }
    }

    func stop() {
        wantsToPlay = false
        sound?.stop()
        isPlaying = false
    }
}

// MARK: - Stars

// Each star's position is a fraction of the window (0...1), so the layout scales.
struct StarSpec {
    let colorIndex: Int
    let x: CGFloat
    let y: CGFloat
    let scale: CGFloat
}

struct ContentView: View {
    @StateObject private var music = StarMusicPlayer()

    private let palette: [Color] = [
        Color(red: 1.00, green: 0.84, blue: 0.29), // gold
        Color(red: 1.00, green: 0.56, blue: 0.69), // pink
        Color(red: 0.50, green: 0.86, blue: 1.00), // cyan
        Color(red: 0.71, green: 0.61, blue: 1.00), // lavender
        Color(red: 0.55, green: 1.00, blue: 0.77)  // mint
    ]

    // A top row of five and a lower row of four, staggered between them
    private let stars: [StarSpec] = [
        StarSpec(colorIndex: 0, x: 0.10, y: 0.30, scale: 1.0),
        StarSpec(colorIndex: 1, x: 0.30, y: 0.30, scale: 1.0),
        StarSpec(colorIndex: 2, x: 0.50, y: 0.30, scale: 1.0),
        StarSpec(colorIndex: 3, x: 0.70, y: 0.30, scale: 1.0),
        StarSpec(colorIndex: 4, x: 0.90, y: 0.30, scale: 1.0),
        StarSpec(colorIndex: 4, x: 0.20, y: 0.72, scale: 0.8),
        StarSpec(colorIndex: 0, x: 0.40, y: 0.72, scale: 0.8),
        StarSpec(colorIndex: 1, x: 0.60, y: 0.72, scale: 0.8),
        StarSpec(colorIndex: 2, x: 0.80, y: 0.72, scale: 0.8)
    ]

    // Random normalized positions for background sparkles
    @State private var sparkles: [CGPoint] = (0..<50).map { _ in
        CGPoint(x: CGFloat.random(in: 0...1), y: CGFloat.random(in: 0...1))
    }

    var body: some View {
        GeometryReader { geo in
            // Size stars from the smaller dimension so they fit at any window shape
            let unit = min(geo.size.width * 0.15, geo.size.height * 0.24)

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

                ForEach(Array(stars.enumerated()), id: \.offset) { index, spec in
                    CartoonStar(
                        color: palette[spec.colorIndex],
                        size: unit * spec.scale,
                        delay: Double(index) * 0.3
                    )
                    .position(x: spec.x * geo.size.width, y: spec.y * geo.size.height)
                }
            }
        }
        .onAppear { music.start() }
        .onDisappear { music.stop() }
        .overlay(alignment: .bottom) {
            if let err = music.lastError {
                Text(err)
                    .font(.caption)
                    .padding(8)
                    .background(Color.red.opacity(0.85))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .padding()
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
