//
//  SongRenderer.swift
//
//  Runtime renderer: reads a Standard MIDI File from the app bundle, plays
//  its notes through the system DLS soundbank with AVAudioEngine's offline
//  (manual) rendering mode, and returns the result as 16-bit stereo WAV data
//  that NSSound can play.
//
//  Offline rendering is used instead of real-time AVAudioEngine playback
//  because the engine's output unit fails to start on some machines
//  (OSStatus -10852).
//
import Foundation
import AVFoundation

struct ScheduledNote {
    let start: Double       // seconds from the start of the song
    let end: Double         // seconds
    let note: UInt8
    let velocity: UInt8
    let channel: UInt8
}

private struct ScheduledMIDIMessage { let time: Double; let status: UInt8; let data1: UInt8; let data2: UInt8 }
private struct ParsedSong { let notes: [ScheduledNote]; let messages: [ScheduledMIDIMessage] }

struct SongRenderError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
    init(_ message: String) { self.message = message }
}

enum SongRenderer {
    static let sampleRate: Double = 44_100
    static let tailSeconds: Double = 0.150
    static let fadeSeconds: Double = 0.100

    /// Parse `midi` (SMF bytes) and render it offline to 16-bit stereo WAV data.
    static func wavData(fromMIDI midi: Data) throws -> Data {
        let song = try parseSong(midi)
        let notes = song.notes
        print("Starry: parsed \(notes.count) notes from SMF")
        guard let songEnd = notes.map(\.end).max(), songEnd > 0 else {
            throw SongRenderError("SMF contains no notes")
        }
        let pcm = try render(notes: notes, messages: song.messages, duration: songEnd + tailSeconds)
        return makeWAVData(pcm)
    }

    // MARK: - Offline render

    private static func render(notes: [ScheduledNote], messages: [ScheduledMIDIMessage], duration: Double) throws -> [Float] {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let engine = AVAudioEngine()
        let sampler = AVAudioUnitSampler()
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: format)

        try loadInstrument(into: sampler)

        let maxFrames: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: format,
                                             maximumFrameCount: maxFrames)

        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat,
                                            frameCapacity: maxFrames) else {
            throw SongRenderError("could not allocate render buffer")
        }

        try engine.start()
        defer { engine.stop() }

        struct TimedEvent {
            let frame: Int
            let isOn: Bool
            let note: UInt8
            let velocity: UInt8
            let channel: UInt8
            let message: ScheduledMIDIMessage?
        }

        var events: [TimedEvent] = []
        events.reserveCapacity(notes.count * 2)
        for note in notes {
            events.append(TimedEvent(frame: Int((note.start * sampleRate).rounded()),
                                     isOn: true, note: note.note, velocity: note.velocity, channel: note.channel, message: nil))
            events.append(TimedEvent(frame: Int((note.end * sampleRate).rounded()),
                                     isOn: false, note: note.note, velocity: 0, channel: note.channel, message: nil))
        }
        for message in messages { events.append(TimedEvent(frame: Int((message.time * sampleRate).rounded()), isOn: false, note: 0, velocity: 0, channel: message.status & 0x0F, message: message)) }
        events.sort { a, b in
            if a.frame != b.frame { return a.frame < b.frame }
            if a.isOn != b.isOn { return !a.isOn }   // release before press
            return a.note < b.note
        }

        print(String(format: "Starry: scheduled %d events over %.1f s",
                     events.count, duration))

        let totalFrames = Int((duration * sampleRate).rounded())
        var output: [Float] = []
        output.reserveCapacity(totalFrames * 2)

        var framePos = 0
        var eventIndex = 0

        while framePos < totalFrames {
            while eventIndex < events.count && events[eventIndex].frame <= framePos {
                let event = events[eventIndex]
                if let m = event.message { sampler.sendMIDIEvent(m.status, data1: m.data1, data2: m.data2) }
                else if event.isOn { sampler.startNote(event.note, withVelocity: event.velocity, onChannel: event.channel) }
                else { sampler.stopNote(event.note, onChannel: event.channel) }
                eventIndex += 1
            }

            var frames = min(Int(maxFrames), totalFrames - framePos)
            if eventIndex < events.count {
                let next = events[eventIndex].frame
                if next > framePos {
                    frames = min(frames, next - framePos)
                }
            }
            guard frames > 0 else {
                throw SongRenderError("render loop stalled at frame \(framePos)")
            }

            let status = try engine.renderOffline(AVAudioFrameCount(frames), to: buffer)
            guard status == .success else {
                throw SongRenderError("renderOffline status \(status.rawValue)")
            }
            let rendered = Int(buffer.frameLength)
            guard rendered > 0 else {
                throw SongRenderError("renderOffline produced zero frames")
            }
            guard let channels = buffer.floatChannelData else {
                throw SongRenderError("render buffer has no float channels")
            }
            for i in 0..<rendered {
                output.append(channels[0][i])
                output.append(channels[1][i])
            }
            framePos += rendered
        }

        // Fade the tail so the loop point doesn't click.
        let fadeFrames = Int(fadeSeconds * sampleRate)
        let frameTotal = output.count / 2
        if fadeFrames > 0 && frameTotal > fadeFrames {
            for i in 0..<fadeFrames {
                let gain = Float(fadeFrames - i) / Float(fadeFrames)
                let base = (frameTotal - fadeFrames + i) * 2
                output[base] *= gain
                output[base + 1] *= gain
            }
        }

        return output
    }

    private static func loadInstrument(into sampler: AVAudioUnitSampler) throws {
        let paths = [
            "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls",
            "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments_no_noise_scale.dls",
        ]
        guard let path = paths.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            throw SongRenderError("no DLS soundbank found")
        }
        let url = URL(fileURLWithPath: path)

        // Grand Piano is program 0 on bank 0; some banks expose it on the
        // GM2 piano bank (0x79) instead.
        let attempts: [(program: UInt8, bankMSB: UInt8)] = [(0, 0), (0, 0x79)]
        var lastError: Error?
        for attempt in attempts {
            do {
                try sampler.loadSoundBankInstrument(at: url,
                                                    program: attempt.program,
                                                    bankMSB: attempt.bankMSB,
                                                    bankLSB: 0)
                return
            } catch {
                lastError = error
            }
        }
        throw SongRenderError("could not load instrument from \(path): \(String(describing: lastError))")
    }

    // MARK: - WAV encoding

    private static let wavChannels = 2
    private static let wavBitsPerSample = 16

    private static func makeWAVData(_ interleaved: [Float]) -> Data {
        let rate = Int(sampleRate)
        let blockAlign = wavChannels * wavBitsPerSample / 8
        let byteRate = rate * blockAlign
        let dataSize = interleaved.count * 2

        var data = Data(capacity: 44 + dataSize)
        func ascii(_ s: String) { data.append(contentsOf: s.utf8) }
        func u16(_ v: UInt16) {
            data.append(UInt8(v & 0xFF))
            data.append(UInt8((v >> 8) & 0xFF))
        }
        func u32(_ v: UInt32) {
            data.append(UInt8(v & 0xFF))
            data.append(UInt8((v >> 8) & 0xFF))
            data.append(UInt8((v >> 16) & 0xFF))
            data.append(UInt8((v >> 24) & 0xFF))
        }

        ascii("RIFF")
        u32(UInt32(36 + dataSize))
        ascii("WAVE")
        ascii("fmt ")
        u32(16)
        u16(1)                          // PCM
        u16(UInt16(wavChannels))
        u32(UInt32(rate))
        u32(UInt32(byteRate))
        u16(UInt16(blockAlign))
        u16(UInt16(wavBitsPerSample))
        ascii("data")
        u32(UInt32(dataSize))

        for sample in interleaved {
            let clamped = max(-1.0, min(1.0, sample))
            u16(UInt16(bitPattern: Int16(clamped * 32767)))
        }

        return data
    }

    // MARK: - SMF parser

    private struct RawEvent {
        enum Kind: Equatable { case on, off }
        let tick: Int
        let track: Int
        let order: Int
        let kind: Kind
        let note: UInt8
        let velocity: UInt8
        let channel: UInt8
    }

    /// Parse a Standard MIDI File into scheduled notes (times in seconds).
    /// Also called at build time by `CompileSong` to validate compiler output.
    static func parseSMF(_ data: Data) throws -> [ScheduledNote] { try parseSong(data).notes }

    private static func parseSong(_ data: Data) throws -> ParsedSong {
        let bytes = [UInt8](data)
        var pos = 0

        func need(_ n: Int) throws {
            guard n >= 0, pos + n <= bytes.count else {
                throw SongRenderError("unexpected end of SMF at byte \(pos)")
            }
        }
        func u8() throws -> UInt8 {
            try need(1)
            let value = bytes[pos]
            pos += 1
            return value
        }
        func u16() throws -> Int {
            try need(2)
            let value = Int(bytes[pos]) << 8 | Int(bytes[pos + 1])
            pos += 2
            return value
        }
        func u32() throws -> Int {
            try need(4)
            let value = Int(bytes[pos]) << 24
                      | Int(bytes[pos + 1]) << 16
                      | Int(bytes[pos + 2]) << 8
                      | Int(bytes[pos + 3])
            pos += 4
            return value
        }
        func varlen() throws -> Int {
            var value = 0
            for _ in 0..<4 {
                let byte = try u8()
                value = (value << 7) | Int(byte & 0x7F)
                if byte & 0x80 == 0 { return value }
            }
            throw SongRenderError("varlen quantity longer than four bytes")
        }
        func expect(_ ascii: String) throws {
            let wanted = Array(ascii.utf8)
            try need(wanted.count)
            guard Array(bytes[pos..<pos + wanted.count]) == wanted else {
                throw SongRenderError("expected '\(ascii)' at byte \(pos)")
            }
            pos += wanted.count
        }

        try expect("MThd")
        let headerLength = try u32()
        guard headerLength >= 6 else {
            throw SongRenderError("MThd length \(headerLength) is too short")
        }
        _ = try u16()                       // format
        let trackCount = try u16()
        let division = try u16()
        guard division > 0, division < 0x8000 else {
            throw SongRenderError("unsupported time division \(division)")
        }
        pos += headerLength - 6             // skip anything after the standard 6 bytes

        var rawEvents: [RawEvent] = []
        var rawMessages: [(tick: Int, status: UInt8, d1: UInt8, d2: UInt8)] = []
        var tempos: [(tick: Int, mpq: Int)] = []

        for track in 0..<trackCount {
            try expect("MTrk")
            let chunkLength = try u32()
            let trackEnd = pos + chunkLength
            guard trackEnd <= bytes.count else {
                throw SongRenderError("track \(track) extends past the end of the file")
            }

            var tick = 0
            var order = 0
            var running: UInt8 = 0

            while pos < trackEnd {
                tick += try varlen()
                let first = try u8()

                var status: UInt8
                var pushedBack: UInt8?

                if first & 0x80 != 0 {
                    status = first
                    if status < 0xF0 { running = status }
                } else {
                    guard running != 0 else {
                        throw SongRenderError("running status without a status byte (track \(track), tick \(tick))")
                    }
                    status = running
                    pushedBack = first
                }

                func dataByte() throws -> UInt8 {
                    if let value = pushedBack {
                        pushedBack = nil
                        return value
                    }
                    return try u8()
                }

                switch status {
                case 0x80...0x8F:                       // note off
                    let note = try dataByte()
                    _ = try dataByte()
                    rawEvents.append(RawEvent(tick: tick, track: track, order: order,
                                              kind: .off, note: note, velocity: 0, channel: status & 0x0F))
                    order += 1

                case 0x90...0x9F:                       // note on (velocity 0 == off)
                    let note = try dataByte()
                    let velocity = try dataByte()
                    rawEvents.append(RawEvent(tick: tick, track: track, order: order,
                                              kind: velocity == 0 ? .off : .on,
                                              note: note, velocity: velocity, channel: status & 0x0F))
                    order += 1

                case 0xA0...0xAF, 0xB0...0xBF, 0xE0...0xEF:
                    let d1 = try dataByte(), d2 = try dataByte()
                    rawMessages.append((tick, status, d1, d2))

                case 0xC0...0xCF:
                    let d1 = try dataByte()
                    rawMessages.append((tick, status, d1, 0))

                case 0xD0...0xDF:
                    let d1 = try dataByte()
                    rawMessages.append((tick, status, d1, 0))

                case 0xFF:                              // meta
                    running = 0                         // meta cancels running status
                    let type = try u8()
                    let metaLength = try varlen()
                    guard pos + metaLength <= trackEnd else {
                        throw SongRenderError("meta event extends past the end of track \(track)")
                    }
                    if type == 0x51, metaLength == 3 {
                        let mpq = Int(bytes[pos]) << 16
                                | Int(bytes[pos + 1]) << 8
                                | Int(bytes[pos + 2])
                        tempos.append((tick: tick, mpq: mpq))
                    }
                    pos += metaLength

                case 0xF0, 0xF7:                        // sysex
                    running = 0                         // sysex cancels running status
                    let sysexLength = try varlen()
                    guard pos + sysexLength <= trackEnd else {
                        throw SongRenderError("sysex extends past the end of track \(track)")
                    }
                    pos += sysexLength

                default:
                    throw SongRenderError("unknown status byte 0x\(String(status, radix: 16))")
                }
            }

            guard pos == trackEnd else {
                throw SongRenderError("track \(track) did not end on its chunk boundary (off by \(pos - trackEnd))")
            }
        }

        // Releases sort before presses on the same tick so repeated pitches retrigger.
        rawEvents.sort { a, b in
            if a.tick != b.tick { return a.tick < b.tick }
            if a.kind != b.kind { return a.kind == .off }
            if a.track != b.track { return a.track < b.track }
            return a.order < b.order
        }

        var tempoMap = tempos.sorted { $0.tick < $1.tick }
        if tempoMap.first?.tick != 0 {
            tempoMap.insert((tick: 0, mpq: 500_000), at: 0)
        }

        func seconds(at targetTick: Int) -> Double {
            var elapsed = 0.0
            var lastTick = 0
            var mpq = 500_000
            for change in tempoMap where change.tick < targetTick {
                elapsed += Double(change.tick - lastTick) * Double(mpq)
                         / (Double(division) * 1_000_000)
                lastTick = change.tick
                mpq = change.mpq
            }
            elapsed += Double(targetTick - lastTick) * Double(mpq)
                     / (Double(division) * 1_000_000)
            return elapsed
        }

        var openNotes: [Int: [(tick: Int, velocity: UInt8, channel: UInt8)]] = [:]
        var notes: [ScheduledNote] = []

        for event in rawEvents {
            switch event.kind {
            case .on:
                let key = Int(event.channel) * 128 + Int(event.note)
                openNotes[key, default: []].append((tick: event.tick, velocity: event.velocity, channel: event.channel))
            case .off:
                let key = Int(event.channel) * 128 + Int(event.note)
                guard var queue = openNotes[key], !queue.isEmpty else { continue }
                let start = queue.removeFirst()
                openNotes[key] = queue
                notes.append(ScheduledNote(start: seconds(at: start.tick),
                                           end: seconds(at: event.tick),
                                           note: event.note,
                                           velocity: start.velocity,
                                           channel: start.channel))
            }
        }

        notes.sort { a, b in
            if a.start != b.start { return a.start < b.start }
            return a.note < b.note
        }
        let messages = rawMessages.map { ScheduledMIDIMessage(time: seconds(at: $0.tick), status: $0.status, data1: $0.d1, data2: $0.d2) }
        return ParsedSong(notes: notes, messages: messages)
    }
}