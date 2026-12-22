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

/// Compiles the bundled `twinkle_twinkle_little_star.txt` into SMF with
/// `MIDIASCIICompiler`, renders the SMF to a temporary WAV using
/// AVAudioEngine in manual rendering mode, and plays the WAV with NSSound
/// (looping).
///
/// Real-time playback through AVAudioEngine / AVAudioSequencer / MusicPlayer
/// was tried first and failed on the development machine with OSStatus
/// -10852 ("failed call=impl->Start") from the output unit's Start method.
/// NSSound uses the AudioServices path, which works.
final class StarMusicPlayer: ObservableObject {
    private var sound: NSSound?
    private var tempFiles: [URL] = []

    @Published private(set) var isPlaying = false
    @Published private(set) var lastError: String?

    private struct SMFNote {
        let tick: Int
        let note: UInt8
        let velocity: UInt8
        let isNoteOn: Bool
    }

    private struct SMFParsed {
        let notes: [SMFNote]
        let division: Int
        let usPerQuarter: Int
    }

    private static let soundBankCandidates: [String] = [
        "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls",
        "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments_no_noise_scale.dls"
    ]

    private static func findSoundBank() -> URL? {
        for path in soundBankCandidates where FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    func start() {
        guard sound == nil else { return }  // ignore duplicate onAppear

        do {
            // 1. Load + compile MIDI ASCII
            guard let url = Bundle.main.url(forResource: "twinkle_twinkle_little_star",
                                            withExtension: "txt") else {
                throw NSError(domain: "Starry", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "twinkle_twinkle_little_star.txt missing"
                ])
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            let smfData = try MIDIASCIICompiler.compile(text)
            print("Starry: compiled SMF (\(smfData.count) bytes)")

            // 2. Write SMF to temp
            let midURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("starry-\(UUID().uuidString).mid")
            try smfData.write(to: midURL)
            tempFiles.append(midURL)

            // 3. Offline render to WAV
            let wavURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("starry-\(UUID().uuidString).wav")
            tempFiles.append(wavURL)
            try renderOffline(smfURL: midURL, outputURL: wavURL)

            let attrs = try FileManager.default.attributesOfItem(atPath: wavURL.path)
            let size = attrs[.size] as? Int ?? 0
            print("Starry: rendered WAV, \(size) bytes")

            // 4. Play with NSSound (AudioServices — verified working)
            guard let sound = NSSound(contentsOf: wavURL, byReference: false) else {
                throw NSError(domain: "Starry", code: 5, userInfo: [
                    NSLocalizedDescriptionKey: "NSSound failed to load rendered WAV"
                ])
            }
            sound.loops = true
            self.sound = sound
            let started = sound.play()
            isPlaying = started
            print("Starry: NSSound.play() returned \(started)")
        } catch {
            lastError = String(describing: error)
            isPlaying = false
            print("Starry: failed: \(error)")
        }
    }

    private func renderOffline(smfURL: URL, outputURL: URL) throws {
        let smfData = try Data(contentsOf: smfURL)
        let parsed = try parseSMF(smfData)

        guard !parsed.notes.isEmpty else {
            throw NSError(domain: "Starry", code: 102, userInfo: [
                NSLocalizedDescriptionKey: "SMF parsed but produced no note events"
            ])
        }

        let engine = AVAudioEngine()
        let sampler = AVAudioUnitSampler()
        engine.attach(sampler)

        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        engine.connect(sampler, to: engine.mainMixerNode, format: format)

        guard let soundBank = Self.findSoundBank() else {
            throw NSError(domain: "Starry", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "no soundbank found at expected paths"
            ])
        }
        // gs_instruments.dls is a Roland GS DLS, where melodic instruments
        // live at MSB=0 LSB=0. 0x79 is the GM2 melodic bank. Try GS first,
        // fall back to GM2 in case a system ships a GM2-layout DLS.
        let banks: [(UInt8, UInt8, String)] = [
            (0, 0, "GS melodic (MSB=0)"),
            (0x79, 0, "GM2 melodic (MSB=0x79)"),
        ]
        var loaded = false
        var attemptMessages: [String] = []
        for (msb, lsb, label) in banks {
            do {
                try sampler.loadSoundBankInstrument(at: soundBank,
                                                    program: 0,
                                                    bankMSB: msb,
                                                    bankLSB: lsb)
                loaded = true
                break
            } catch {
                attemptMessages.append("\(label): \(error)")
            }
        }
        if !loaded {
            throw NSError(domain: "Starry", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "soundbank load failed:\n" +
                    attemptMessages.joined(separator: "\n")
            ])
        }

        // Tick -> frame conversion. Uses the first tempo for the whole
        // track; Twinkle has a single tempo at the top, so this is
        // sufficient for the bundled file.
        let framesPerTick = format.sampleRate
            * (Double(parsed.usPerQuarter) / 1_000_000.0)
            / Double(parsed.division)

        struct ScheduledEvent {
            let frame: Int
            let note: UInt8
            let velocity: UInt8
            let isNoteOn: Bool
            let order: Int  // original index; used for stable sort on ties
        }

        var events: [ScheduledEvent] = parsed.notes.enumerated().map { (i, n) in
            ScheduledEvent(frame: Int(Double(n.tick) * framesPerTick),
                           note: n.note,
                           velocity: n.velocity,
                           isNoteOn: n.isNoteOn,
                           order: i)
        }
        events.sort {
            if $0.frame != $1.frame { return $0.frame < $1.frame }
            return $0.order < $1.order
        }

        let lastFrame = events.map { $0.frame }.max() ?? 0
        let totalFrames = lastFrame + Int(format.sampleRate) * 2  // +2 s release tail
        print(String(format: "Starry: scheduled %d events over %.1f s",
                     events.count, Double(totalFrames) / format.sampleRate))

        // Manual rendering never touches AUHAL, so the -10852 from the
        // output unit's Start cannot occur here.
        let maxFrames: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: format,
                                             maximumFrameCount: maxFrames)

        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let outputFile = try AVAudioFile(forWriting: outputURL, settings: outputSettings)

        engine.prepare()
        try engine.start()

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maxFrames) else {
            throw NSError(domain: "Starry", code: 5, userInfo: [
                NSLocalizedDescriptionKey: "could not allocate render buffer"
            ])
        }

        var frameCursor = 0
        var eventIdx = 0
        let maxFramesInt = Int(maxFrames)

        while frameCursor < totalFrames {
            // Emit every event whose time has arrived.
            while eventIdx < events.count && events[eventIdx].frame <= frameCursor {
                let e = events[eventIdx]
                if e.isNoteOn {
                    sampler.startNote(e.note, withVelocity: e.velocity, onChannel: 0)
                } else {
                    sampler.stopNote(e.note, onChannel: 0)
                }
                eventIdx += 1
            }

            // Render exactly up to the next event boundary so timing is
            // sample-accurate (the event fires on the first frame of the
            // next renderOffline call).
            let nextEventFrame = eventIdx < events.count ? events[eventIdx].frame : totalFrames
            let remainingTotal = totalFrames - frameCursor
            let framesUntilNextEvent = nextEventFrame - frameCursor
            let chunk: Int
            if framesUntilNextEvent > 0 {
                chunk = min(maxFramesInt, min(framesUntilNextEvent, remainingTotal))
            } else {
                chunk = min(maxFramesInt, remainingTotal)
            }
            if chunk <= 0 { break }

            let status = try engine.renderOffline(AVAudioFrameCount(chunk), to: buffer)
            switch status {
            case .success:
                let written = Int(buffer.frameLength)
                if written > 0 {
                    try outputFile.write(from: buffer)
                    frameCursor += written
                } else {
                    print("Starry: renderOffline .success with 0 frames at \(frameCursor), bailing")
                    break
                }
            case .insufficientDataFromInputNode, .cannotDoInCurrentContext:
                frameCursor += chunk
            case .error:
                throw NSError(domain: "Starry", code: 6, userInfo: [
                    NSLocalizedDescriptionKey: "renderOffline returned .error at \(frameCursor)"
                ])
            @unknown default:
                frameCursor += chunk
            }
        }

        engine.stop()
    }

    private func parseSMF(_ data: Data) throws -> SMFParsed {
        guard data.count >= 14,
              data.prefix(4) == Data("MThd".utf8) else {
            throw NSError(domain: "Starry", code: 100, userInfo: [
                NSLocalizedDescriptionKey: "not an SMF (missing MThd header)"
            ])
        }

        let division = (Int(data[12]) << 8) | Int(data[13])
        guard division > 0 && division < 0x8000 else {
            throw NSError(domain: "Starry", code: 101, userInfo: [
                NSLocalizedDescriptionKey:
                    "unsupported SMF division \(division) (SMPTE or zero)"
            ])
        }

        var pos = 14
        var notes: [SMFNote] = []
        var usPerQuarter = 500000

        func readVLQ() -> Int {
            var value = 0
            while pos < data.count {
                let b = data[pos]; pos += 1
                value = (value << 7) | Int(b & 0x7F)
                if (b & 0x80) == 0 { break }
            }
            return value
        }

        while pos + 8 <= data.count {
            guard data[pos..<pos+4] == Data("MTrk".utf8) else { break }
            let trackLen = (Int(data[pos+4]) << 24) | (Int(data[pos+5]) << 16)
                | (Int(data[pos+6]) << 8) | Int(data[pos+7])
            pos += 8
            let trackEnd = min(pos + trackLen, data.count)
            var tick = 0
            var runningStatus: UInt8 = 0

            while pos < trackEnd {
                tick += readVLQ()
                if pos >= trackEnd { break }
                let b = data[pos]
                var status: UInt8
                if (b & 0x80) != 0 {
                    status = b
                    runningStatus = b
                    pos += 1
                } else {
                    status = runningStatus
                    // pos unchanged; b is the first data byte
                }

                switch status & 0xF0 {
                case 0x80, 0x90, 0xA0, 0xB0, 0xE0:
                    // 2 data bytes
                    guard pos + 1 < trackEnd else { pos = trackEnd; break }
                    let d1 = data[pos]
                    let d2 = data[pos + 1]
                    pos += 2
                    if status & 0xF0 == 0x90 && d2 > 0 {
                        notes.append(SMFNote(tick: tick, note: d1, velocity: d2, isNoteOn: true))
                    } else if status & 0xF0 == 0x90 && d2 == 0 {
                        notes.append(SMFNote(tick: tick, note: d1, velocity: 0, isNoteOn: false))
                    } else if status & 0xF0 == 0x80 {
                        notes.append(SMFNote(tick: tick, note: d1, velocity: 0, isNoteOn: false))
                    }
                case 0xC0, 0xD0:
                    // 1 data byte
                    guard pos < trackEnd else { pos = trackEnd; break }
                    pos += 1
                case 0xF0:
                    if status == 0xFF {
                        runningStatus = 0
                        guard pos < trackEnd else { pos = trackEnd; break }
                        let metaType = data[pos]; pos += 1
                        let len = readVLQ()
                        if metaType == 0x51 && len == 3 && pos + 2 < trackEnd {
                            let us = (Int(data[pos]) << 16)
                                | (Int(data[pos+1]) << 8)
                                | Int(data[pos+2])
                            usPerQuarter = us
                        }
                        pos += len
                    } else if status == 0xF0 || status == 0xF7 {
                        runningStatus = 0
                        let len = readVLQ()
                        pos += len
                    } else {
                        pos += 1
                    }
                default:
                    pos += 1
                }
            }
            pos = trackEnd
        }

        return SMFParsed(notes: notes, division: division, usPerQuarter: usPerQuarter)
    }

    func stop() {
        sound?.stop()
        sound = nil
        isPlaying = false
        for url in tempFiles {
            try? FileManager.default.removeItem(at: url)
        }
        tempFiles = []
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