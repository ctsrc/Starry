import SwiftUI
import AVFoundation
import Combine

struct StarryApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// MARK: - Music playback

/// Loads `twinkle_twinkle_little_star.txt` from the app bundle, compiles it with
/// `MIDIASCIICompiler`, and plays the resulting SMF via `AVMIDIPlayer`.
final class StarMusicPlayer: ObservableObject {
    private var engine: AVAudioEngine?
    private var sequencer: AVAudioSequencer?
    private var tempFileURL: URL?
    private var loopTimer: Timer?

    @Published private(set) var isPlaying = false
    @Published private(set) var lastError: String?

    private static let soundBankCandidates: [String] = [
        "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls",
        "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments_no_noise_scale.dls"
    ]

    private static func findSoundBank() -> URL? {
        for path in soundBankCandidates {
            if FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    func start() {
        guard engine == nil else { return }  // ignore duplicate onAppear

        do {
            // 1. Load + compile MIDI ASCII
            guard let url = Bundle.main.url(forResource: "twinkle_twinkle_little_star",
                                            withExtension: "txt") else {
                throw NSError(domain: "Starry", code: 1, userInfo: [
                    NSLocalizedDescriptionKey:
                        "twinkle_twinkle_little_star.txt missing from app bundle"
                ])
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            let smfData = try MIDIASCIICompiler.compile(text)
            print("Starry: compiled SMF (\(smfData.count) bytes)")

            // 2. AVAudioSequencer loads from a URL, so write the SMF to temp
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("starry-\(UUID().uuidString).mid")
            try smfData.write(to: tmpURL)
            tempFileURL = tmpURL

            // 3. Explicit soundbank — gs_instruments.dls is the system GM bank
            guard let soundBank = Self.findSoundBank() else {
                throw NSError(domain: "Starry", code: 2, userInfo: [
                    NSLocalizedDescriptionKey:
                        "No DLS soundbank found at expected system paths"
                ])
            }
            print("Starry: soundbank = \(soundBank.path)")

            // 4. Audio graph: sampler -> main mixer -> output
            let engine = AVAudioEngine()
            let sampler = AVAudioUnitSampler()
            engine.attach(sampler)
            engine.connect(sampler, to: engine.mainMixerNode, format: nil)

            // GM bank: MSB 0x79, LSB 0, program 0 = Acoustic Grand Piano
            try sampler.loadSoundBankInstrument(at: soundBank,
                                                program: 0,
                                                bankMSB: 0x79,
                                                bankLSB: 0)
            print("Starry: sampler loaded soundbank")

            // 5. Sequencer attached to the engine; SMF tracks are used as-is
            let sequencer = AVAudioSequencer(audioEngine: engine)
            try sequencer.load(from: tmpURL, options: [])
            sequencer.prepareToPlay()
            let totalSeconds = sequencer.tracks.map { $0.lengthInSeconds }.max() ?? 0
            print("Starry: sequencer loaded, total = \(totalSeconds) s")

            // 6. Start engine, then sequencer
            engine.prepare()
            try engine.start()
            try sequencer.start()
            print("Starry: engine + sequencer started")

            self.engine = engine
            self.sequencer = sequencer
            isPlaying = true

            // 7. Poll for sequence end and rewind to loop
            loopTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                guard let self = self, let sequencer = self.sequencer else { return }
                if !sequencer.isPlaying {
                    sequencer.currentPositionInSeconds = 0
                    try? sequencer.start()
                }
            }
        } catch {
            lastError = String(describing: error)
            isPlaying = false
            print("Starry: failed to start music: \(error)")
        }
    }

    func stop() {
        loopTimer?.invalidate()
        loopTimer = nil
        sequencer?.stop()
        engine?.stop()
        engine = nil
        sequencer = nil
        isPlaying = false
        if let url = tempFileURL {
            try? FileManager.default.removeItem(at: url)
            tempFileURL = nil
        }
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
