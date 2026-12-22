//
//  MIDIASCIICompiler.swift
//
//  Compiles MIDI ASCII Text (gnmidi-style syntax) into a Standard MIDI File (SMF).
//  Single-file, no dependencies, macOS 15 / Swift 6 friendly.
//
//  Public API:
//      let smfData = try MIDIASCIICompiler.compile(text)
//      try MIDIASCIICompiler.compileToFile(input: text, output: "song.mid")
//

import Foundation

// MARK: - Public API

public enum MIDIASCIIError: Error, CustomStringConvertible {
    case lexer(String, line: Int, column: Int)
    case parser(String, token: String)
    case unsupported(String)

    public var description: String {
        switch self {
        case .lexer(let msg, let line, let col):
            return "Lexer error at line \(line), column \(col): \(msg)"
        case .parser(let msg, let token):
            return "Parser error: \(msg) (near \(token))"
        case .unsupported(let msg):
            return "Unsupported: \(msg)"
        }
    }
}

public struct MIDIASCIICompiler {
    public struct Options {
        /// Division used when the header has no `unit` directive.
        public var defaultDivision: Int = 192
        public init() {}
    }

    /// Compile MIDI ASCII text into SMF binary data.
    public static func compile(_ text: String, options: Options = Options()) throws -> Data {
        var lexer = Lexer(text: text)
        let tokens = try lexer.tokenize()
        let parser = Parser(tokens: tokens, defaultDivision: options.defaultDivision)
        let song = try parser.parseSong()
        return try SongWriter.write(song)
    }

    /// Compile and write directly to a file.
    public static func compileToFile(input: String, output: String, options: Options = Options()) throws {
        let data = try compile(input, options: options)
        try data.write(to: URL(fileURLWithPath: output))
    }
}

// MARK: - Token

enum Token: Equatable {
    case ident(String)
    case number(Int)
    case float(Double)
    case string(String)
    case symbol(Character)
    case eof
}

// MARK: - Lexer

struct Lexer {
    private let chars: [Character]
    private var pos = 0
    private var line = 1
    private var col = 1

    init(text: String) { chars = Array(text) }

    private func peek(_ offset: Int = 0) -> Character? {
        let i = pos + offset
        return i < chars.count ? chars[i] : nil
    }

    private mutating func advance() {
        if pos < chars.count {
            if chars[pos] == "\n" { line += 1; col = 1 } else { col += 1 }
            pos += 1
        }
    }

    mutating func tokenize() throws -> [Token] {
        var tokens: [Token] = []

        while pos < chars.count {
            let c = chars[pos]

            if c.isWhitespace { advance(); continue }

            // // line comment
            if c == "/" && peek(1) == "/" {
                while pos < chars.count && chars[pos] != "\n" { advance() }
                continue
            }

            // /* block comment */
            if c == "/" && peek(1) == "*" {
                let sl = line, sc = col
                advance(); advance()
                var closed = false
                while pos < chars.count {
                    if chars[pos] == "*" && peek(1) == "/" {
                        advance(); advance(); closed = true; break
                    }
                    advance()
                }
                if !closed {
                    throw MIDIASCIIError.lexer("Unterminated block comment", line: sl, column: sc)
                }
                continue
            }

            // String literal
            if c == "\"" {
                let sl = line, sc = col
                advance()
                var s = ""
                var closed = false
                while pos < chars.count {
                    let ch = chars[pos]
                    if ch == "\"" { advance(); closed = true; break }
                    if ch == "\\" {
                        advance()
                        if pos >= chars.count { break }
                        let e = chars[pos]
                        switch e {
                        case "n": s.append("\n")
                        case "t": s.append("\t")
                        case "r": s.append("\r")
                        case "\\": s.append("\\")
                        case "\"": s.append("\"")
                        default: s.append(e)
                        }
                        advance()
                    } else {
                        s.append(ch)
                        advance()
                    }
                }
                if !closed {
                    throw MIDIASCIIError.lexer("Unterminated string literal", line: sl, column: sc)
                }
                tokens.append(.string(s))
                continue
            }

            // $hex
            if c == "$" {
                let sl = line, sc = col
                advance()
                var hex = ""
                while pos < chars.count && chars[pos].isHexDigit {
                    hex.append(chars[pos]); advance()
                }
                guard !hex.isEmpty, let v = Int(hex, radix: 16) else {
                    throw MIDIASCIIError.lexer("Invalid hex number", line: sl, column: sc)
                }
                tokens.append(.number(v))
                continue
            }

            // Number (dec / hex / float)
            if c.isNumber {
                let sl = line, sc = col
                var digits = ""
                while pos < chars.count && chars[pos].isNumber {
                    digits.append(chars[pos]); advance()
                }

                // 0x / 0X
                if pos < chars.count, chars[pos] == "x" || chars[pos] == "X", digits == "0" {
                    advance()
                    var hex = ""
                    while pos < chars.count && chars[pos].isHexDigit {
                        hex.append(chars[pos]); advance()
                    }
                    guard !hex.isEmpty, let v = Int(hex, radix: 16) else {
                        throw MIDIASCIIError.lexer("Invalid hex number", line: sl, column: sc)
                    }
                    tokens.append(.number(v))
                    continue
                }

                // Bare hex like 7E (hex letter immediately after digits)
                if pos < chars.count, let ch = peek(), ch.isHexDigit, !ch.isNumber {
                    var hex = digits
                    while pos < chars.count && chars[pos].isHexDigit {
                        hex.append(chars[pos]); advance()
                    }
                    guard let v = Int(hex, radix: 16) else {
                        throw MIDIASCIIError.lexer("Invalid hex number", line: sl, column: sc)
                    }
                    tokens.append(.number(v))
                    continue
                }

                // Float
                if pos < chars.count, chars[pos] == ".", let n = peek(1), n.isNumber {
                    advance()
                    var frac = ""
                    while pos < chars.count && chars[pos].isNumber {
                        frac.append(chars[pos]); advance()
                    }
                    guard let v = Double(digits + "." + frac) else {
                        throw MIDIASCIIError.lexer("Invalid float", line: sl, column: sc)
                    }
                    tokens.append(.float(v))
                    continue
                }

                guard let v = Int(digits) else {
                    throw MIDIASCIIError.lexer("Invalid number", line: sl, column: sc)
                }
                tokens.append(.number(v))
                continue
            }

            // Identifier: letters, digits, and . & ! - _ #
            if c.isLetter || c == "_" {
                var ident = ""
                while pos < chars.count {
                    let ch = chars[pos]
                    if ch.isLetter || ch.isNumber || ch == "." || ch == "&"
                        || ch == "!" || ch == "-" || ch == "_" || ch == "#" {
                        ident.append(ch); advance()
                    } else {
                        break
                    }
                }
                tokens.append(.ident(ident))
                continue
            }

            // Symbols
            if "+-;()[]/:#.,".contains(c) {
                tokens.append(.symbol(c))
                advance()
                continue
            }

            throw MIDIASCIIError.lexer("Unexpected character '\(c)'", line: line, column: col)
        }

        tokens.append(.eof)
        return tokens
    }
}

// MARK: - Note name parsing

enum NoteParser {
    /// Parse a note name like C4, Bb3, Cis4, Es4, b3, H4.
    /// Returns MIDI note number, or nil if not a valid note name.
    static func parse(_ s: String) -> Int? {
        let c = Array(s)
        guard c.count >= 2, let base = keyValue(c[0]) else { return nil }

        var i = 1
        var acc = 0

        if i + 1 < c.count && c[i] == "i" && c[i + 1] == "s" {
            acc = 1; i += 2
        } else if i + 1 < c.count && c[i] == "e" && c[i + 1] == "s" {
            acc = -1; i += 2
        } else if i < c.count && c[i] == "s" {
            acc = -1; i += 1
        } else if i < c.count && c[i] == "#" {
            acc = 1; i += 1
        } else if i < c.count && c[i] == "b" {
            acc = -1; i += 1
        }

        guard i < c.count else { return nil }
        let octStr = String(c[i...])
        guard let oct = Int(octStr) else { return nil }

        let note = (oct + 1) * 12 + base + acc
        guard (0...127).contains(note) else { return nil }
        return note
    }

    private static func keyValue(_ c: Character) -> Int? {
        switch c {
        case "C", "c": return 0
        case "D", "d": return 2
        case "E", "e": return 4
        case "F", "f": return 5
        case "G", "g": return 7
        case "A", "a": return 9
        case "H", "h", "B", "b": return 11
        default: return nil
        }
    }
}

// MARK: - Program names

enum ProgramNames {
    static let map: [String: Int] = {
        var m: [String: Int] = [:]

        let newNames: [String] = [
            "GrandPno", "BritePno", "El.Grand", "HnkyTonk", "ElPiano1", "ElPiano2", "Harpsich", "Clavi.",
            "Celesta", "Glocken", "MusicBox", "Vibes", "Marimba", "Xylophon", "TubulBel", "Dulcimer",
            "DrawOrgn", "PercOrgn", "RockOrgn", "ChrcOrgn", "ReedOrgn", "Acordion", "Harmnica", "TangoAcd",
            "NylonGtr", "SteelGtr", "JazzGtr", "CleanGtr", "MuteGtr", "Ovrdrive", "Distortd", "Harmnics",
            "WoodBass", "FngrBass", "PickBass", "Fretless", "SlapBas1", "SlapBas2", "SynBass1", "SynBass2",
            "Violin", "Viola", "Cello", "Contra", "TremStrg", "Pizzicto", "Harp", "Timpani",
            "Ensmble1", "Ensmble2", "SynStrg1", "SynStrg2", "AahChoir", "OohChoir", "SynChoir", "OrchHit",
            "Trumpet", "Trombone", "Tuba", "MuteTrum", "FrenchHr", "BrasSect", "SynBras1", "SynBras2",
            "SprnoSax", "AltoSax", "TenorSax", "BariSax", "Oboe", "EnglHorn", "Bassoon", "Clarinet",
            "Piccolo", "Flute", "Recorder", "PanFlute", "Bottle", "Shakhchi", "Whistle", "Ocarina",
            "SquareLd", "SawLd", "CaliopLd", "ChiffLd", "CharanLd", "VoiceLd", "FifthLd", "Bass&Ld",
            "NewAgePd", "WarmPd", "PolySyPd", "ChoirPd", "BowedPd", "MetalPd", "HaloPd", "SweepPd",
            "Rain", "SoundTrk", "Crystal", "Atmosphr", "Bright", "Goblin", "Echoes", "SciFi",
            "Sitar", "Banjo", "Shamisen", "Koto", "Kalimba", "Bagpipe", "Fiddle", "Shanai",
            "TnklBell", "Agogo", "StlDrum", "WoodBlok", "TaikoDrm", "MelodTom", "SynthTom", "RevCymbl",
            "FretNoiz", "BrthNoiz", "Seashore", "Tweet", "Telphone", "Helicptr", "Applause", "Gunshot"
        ]
        for (i, name) in newNames.enumerated() { m[name] = i }

        let oldNames: [String] = [
            "Piano", "BritePiano", "HammerPiano", "HonkeyTonk", "NewTines", "DigiPiano", "Harpsicord", "Clav",
            "Celesta", "Glocken", "MusicBox", "Vibes", "Marimba", "Xylophon", "Tubular", "Santur",
            "FullOrgan", "PercOrgan", "BX-3Organ", "ChurchPipe", "Positive", "Musette", "Harmonica", "Tango",
            "ClassicGtr", "A.Guitar", "JazzGuitar", "CleanGtr", "MuteGuitar", "OverDrive", "DistGuitar", "RockMonics",
            "JazzBass", "DeepBass", "PickBass", "FretLess", "SlapBass1", "SlapBass2", "SynthBass1", "SynthBass2",
            "Violin", "Viola", "Cello", "ContraBass", "TremoloStr", "Pizzicato", "Harp", "Timpani",
            "Marcato", "SlowString", "AnalogPad", "StringPad", "Choir", "DooVoice", "Voices", "OrchHit",
            "Trumpet", "Trombone", "Tuba", "MutedTrumpet", "FrenchHorn", "Brass", "SynBrass1", "SynBrass2",
            "SopranoSax", "AltoSax", "TenorSax", "BariSax", "SweetOboe", "EnglishHorn", "BasoonOboe", "Clarinet",
            "Piccolo", "Flute", "Recorder", "PanFlute", "Bottle", "Shakuhachi", "Whistle", "Ocarina",
            "SquareWave", "SawWave", "SynCalinope", "SynChiff", "Charang", "AirChorus", "Rezzo4ths", "Bass&Lead",
            "Fantasia", "WarmPad", "PolyPad", "GhostPad", "BowedGlas", "MetalPad", "HaloPad", "Sweep",
            "IceRain", "SoundTrack", "Crystal", "Atmosphere", "Brightness", "Goblin", "EchoDrop", "StarTheme",
            "Sitar", "Banjo", "Shamisen", "Koto", "Kalimba", "Scotland", "Fiddle", "Shanai",
            "MetalBell", "Agogo", "SteelDrums", "Woodblock", "Taiko", "Tom", "SynthTom", "RevCymbal",
            "FretNoise", "NoiseChiff", "Seashore", "Birds", "Telephone", "Helicopter", "Stadium!!", "GunShot"
        ]
        for (i, name) in oldNames.enumerated() where m[name] == nil { m[name] = i }

        for i in 1...8 { m["Dr\(i)"] = i - 1 }

        return m
    }()
}

// MARK: - AST

struct Song {
    var version = 1
    var division = 192
    var mutedChannels: Set<Int> = []
    var soloChannels: Set<Int> = []
    var tracks: [Track] = []
}

struct Track {
    var channel: Int?
    var nodes: [Node]
}

indirect enum Node {
    case delta(Int)
    case print
    case transpose(Int)
    case velocyon(Int)
    case velocyoff(Int)
    case part(name: String, body: [Node])
    case copyPart(String)
    case loop(count: Int, body: [Node])
    case event(channel: Int?, event: MidiEvent)
}

enum MidiEvent {
    case meta(type: UInt8, data: [UInt8])
    case sysex(data: [UInt8])           // data without F0 / F7
    case raw([UInt8])                   // written verbatim (after delta)
    case channel(type: UInt8, data: [UInt8]) // type = 0x8..0xE, channel nibble added by writer
    case noteOn(note: Int, velocity: Int, transpose: Bool)
    case noteOff(note: Int, velocity: Int, transpose: Bool)
    case note(note: Int, velocity: Int, duration: Int, transpose: Bool)
    case pitchBend(value: Int)
    case polyAftertouch(note: Int, pressure: Int, transpose: Bool)
}

// MARK: - Parser

final class Parser {
    private let tokens: [Token]
    private var pos = 0
    private var division: Int

    init(tokens: [Token], defaultDivision: Int) {
        self.tokens = tokens
        self.division = defaultDivision
    }

    // MARK: token helpers

    private var current: Token { tokens[pos] }

    private func peek(_ offset: Int) -> Token {
        let i = pos + offset
        return i < tokens.count ? tokens[i] : .eof
    }

    private func advance() {
        if pos < tokens.count - 1 { pos += 1 }
    }

    private func isEOF() -> Bool {
        if case .eof = current { return true }
        return false
    }

    private func isIdent(_ s: String) -> Bool {
        if case .ident(let v) = current, v == s { return true }
        return false
    }

    private func isIdentAt(_ offset: Int, _ s: String) -> Bool {
        if case .ident(let v) = peek(offset), v == s { return true }
        return false
    }

    private func isSymbol(_ c: Character) -> Bool {
        if case .symbol(let v) = current, v == c { return true }
        return false
    }

    private func expectIdent(_ s: String) throws {
        guard isIdent(s) else { throw error("Expected '\(s)'") }
        advance()
    }

    private func expectSymbol(_ c: Character) throws {
        guard isSymbol(c) else { throw error("Expected '\(c)'") }
        advance()
    }

    private func expectNumber() throws -> Int {
        guard case .number(let n) = current else { throw error("Expected number") }
        advance()
        return n
    }

    private func expectFloat() throws -> Double {
        switch current {
        case .float(let f): advance(); return f
        case .number(let n): advance(); return Double(n)
        default: throw error("Expected number")
        }
    }

    private func expectString() throws -> String {
        guard case .string(let s) = current else { throw error("Expected string literal") }
        advance()
        return s
    }

    private func error(_ msg: String) -> MIDIASCIIError {
        MIDIASCIIError.parser(msg, token: describe(current))
    }

    private func describe(_ t: Token) -> String {
        switch t {
        case .ident(let s): return "'\(s)'"
        case .number(let n): return "\(n)"
        case .float(let f): return "\(f)"
        case .string(let s): return "\"\(s)\""
        case .symbol(let c): return "'\(c)'"
        case .eof: return "EOF"
        }
    }

    // MARK: song

    func parseSong() throws -> Song {
        var song = Song()
        song.division = division

        try parseSongOptions(&song)
        try parseMidiHead(&song)
        try parseSongOptions(&song)

        while !isEOF() {
            if isIdent("mtrk") {
                song.tracks.append(try parseTrack(defaultChannel: nil))
            } else {
                throw error("Expected 'mtrk'")
            }
        }

        if song.tracks.isEmpty {
            throw error("No tracks found")
        }
        return song
    }

    private func parseSongOptions(_ song: inout Song) throws {
        while isIdent("mute") || isIdent("solo") {
            let isMute = isIdent("mute")
            advance()
            var count = 0
            while case .number(let n) = current {
                advance()
                guard (1...16).contains(n) else { throw error("Channel out of range: \(n)") }
                if isMute { song.mutedChannels.insert(n) }
                else { song.soloChannels.insert(n) }
                count += 1
            }
            if count == 0 { throw error("Expected at least one channel after mute/solo") }
        }
    }

    private func parseMidiHead(_ song: inout Song) throws {
        try expectIdent("mthd")

        if isIdent("version") {
            advance()
            song.version = try expectNumber()
        }
        if isIdent("unit") {
            advance()
            song.division = try expectNumber()
            self.division = song.division
        }

        try expectIdent("end")
        // The grammar shows a trailing "mthd"; accept it if present.
        if isIdent("mthd") { advance() }
    }

    // MARK: tracks

    private func parseTrack(defaultChannel: Int?) throws -> Track {
        try expectIdent("mtrk")

        var channel = defaultChannel
        if isSymbol("(") {
            advance()
            let ch = try expectNumber()
            guard (1...16).contains(ch) else { throw error("Channel out of range: \(ch)") }
            channel = ch
            try expectSymbol(")")
        }

        let nodes = try parseNodes(until: "mtrk")
        return Track(channel: channel, nodes: nodes)
    }

    private func parseNodes(until endKW: String) throws -> [Node] {
        var nodes: [Node] = []
        while !(isIdent("end") && isIdentAt(1, endKW)) {
            if isEOF() {
                throw error("Unexpected EOF, expected 'end \(endKW)'")
            }
            nodes.append(contentsOf: try parseEvent())
        }
        try expectIdent("end")
        try expectIdent(endKW)
        return nodes
    }

    // MARK: events

    private func parseEvent() throws -> [Node] {
        // Optional [channel] prefix
        var channel: Int? = nil
        if isSymbol("[") {
            advance()
            let ch = try expectNumber()
            guard (1...16).contains(ch) else { throw error("Channel out of range: \(ch)") }
            channel = ch
            try expectSymbol("]")
        }

        // Bare separator
        if isSymbol(";") {
            advance()
            return []
        }

        // Identifier-led constructs
        if case .ident(let kw) = current {
            switch kw {
            case "velocyon":
                advance()
                let v = try expectNumber()
                return [.velocyon(v)]
            case "velocyoff":
                advance()
                let v = try expectNumber()
                return [.velocyoff(v)]
            case "print":
                advance()
                try expectSymbol(";")
                return [.print]
            case "transpose":
                advance()
                var sign = 1
                if isSymbol("+") { advance() }
                else if isSymbol("-") { advance(); sign = -1 }
                let n = try expectNumber()
                try expectSymbol(";")
                return [.transpose(sign * n)]
            case "copy":
                advance()
                try expectIdent("part")
                let name = try expectString()
                return [.copyPart(name)]
            case "part":
                advance()
                let name = try expectString()
                let body = try parseNodes(until: "part")
                let endName = try expectString()
                guard endName == name else {
                    throw error("Part name mismatch: expected '\(name)', got '\(endName)'")
                }
                return [.part(name: name, body: body)]
            case "loop":
                advance()
                let count = try expectNumber()
                let body = try parseNodes(until: "loop")
                return [.loop(count: count, body: body)]
            default:
                break
            }

            if Parser.midiEventKeywords.contains(kw) {
                return try parseMidiEvent(keyword: kw, channel: channel)
            }

            // Note name followed by duration + velocity:  C4 192 100;
            if let note = NoteParser.parse(kw) {
                advance()
                let dur = try parseDuration()
                let vel = try expectNumber()
                try expectSymbol(";")
                return [.event(channel: channel,
                               event: .note(note: note, velocity: vel, duration: dur, transpose: true))]
            }

            throw error("Unknown keyword or note name '\(kw)'")
        }

        // Number: either a duration or a numeric note
        if case .number(let n) = current {
            let next = peek(1)
            if next == .symbol(";") {
                advance(); advance()
                return [.delta(n)]
            }
            if next == .symbol("/") {
                advance(); advance()
                let denom = try expectNumber()
                try expectSymbol(";")
                return [.delta(ticksForFraction(n, denom))]
            }
            // numeric note: 60 192 100;
            advance()
            let dur = try parseDuration()
            let vel = try expectNumber()
            try expectSymbol(";")
            return [.event(channel: channel,
                           event: .note(note: n, velocity: vel, duration: dur, transpose: false))]
        }

        // + / - note on/off
        if isSymbol("+") || isSymbol("-") {
            let on = isSymbol("+")
            advance()
            let (note, named) = try parseNote()
            let vel: Int
            if isIdent("velocyon") || isIdent("velocyoff") {
                advance()
                vel = -1
            } else {
                vel = try expectNumber()
            }
            try expectSymbol(";")
            let ev: MidiEvent = on
                ? .noteOn(note: note, velocity: vel, transpose: named)
                : .noteOff(note: note, velocity: vel, transpose: named)
            return [.event(channel: channel, event: ev)]
        }

        throw error("Unexpected token")
    }

    private func parseNote() throws -> (Int, Bool) {
        switch current {
        case .number(let n):
            advance()
            return (n, false)
        case .ident(let s):
            if let n = NoteParser.parse(s) {
                advance()
                return (n, true)
            }
            throw error("Invalid note name '\(s)'")
        default:
            throw error("Expected note")
        }
    }

    private func parseDuration() throws -> Int {
        let n = try expectNumber()
        if isSymbol("/") {
            advance()
            let d = try expectNumber()
            return ticksForFraction(n, d)
        }
        return n
    }

    /// n/d of a whole note; whole note = 4 * division.
    private func ticksForFraction(_ n: Int, _ d: Int) -> Int {
        guard d > 0 else { return n }
        let num = n * 4 * division
        return (num + d / 2) / d
    }

    private func parseByteToken() throws -> [UInt8] {
        switch current {
        case .number(let n):
            advance()
            guard (0...255).contains(n) else { throw error("Byte out of range: \(n)") }
            return [UInt8(n)]
        case .string(let s):
            advance()
            return Array(s.utf8)
        case .ident(let s):
            if let v = Int(s, radix: 16), (0...255).contains(v) {
                advance()
                return [UInt8(v)]
            }
            throw error("Invalid byte token '\(s)'")
        default:
            throw error("Expected byte")
        }
    }

    private func parseProgramNumber() throws -> Int {
        switch current {
        case .number(let n):
            advance()
            guard (0...127).contains(n) else { throw error("Program out of range: \(n)") }
            return n
        case .ident(let s):
            if let n = ProgramNames.map[s] {
                advance()
                return n
            }
            throw error("Unknown program name '\(s)'")
        default:
            throw error("Expected program")
        }
    }

    private func parseKeySignature(_ s: String) throws -> (Int, Int) {
        let c = Array(s)
        var i = 0
        var sf = 0

        if i < c.count, c[i].isNumber {
            var num = ""
            while i < c.count, c[i].isNumber { num.append(c[i]); i += 1 }
            guard let n = Int(num) else { throw error("Invalid key: \(s)") }
            if i < c.count, c[i] == "b" { sf = -n; i += 1 }
            else if i < c.count, c[i] == "#" { sf = n; i += 1 }
            else { sf = n }
        } else if i < c.count, c[i] == "C" || c[i] == "c" {
            i += 1
            sf = 0
        }

        let rest = String(c[i...])
        let mi: Int
        if rest == "min" { mi = 1 }
        else if rest == "maj" { mi = 0 }
        else { throw error("Invalid key signature: \(s)") }

        return (sf, mi)
    }

    private func ccNode(_ controller: Int, _ value: Int, channel: Int?) -> Node {
        let c = UInt8(max(0, min(127, controller)))
        let v = UInt8(max(0, min(127, value)))
        return .event(channel: channel, event: .channel(type: 0xB, data: [c, v]))
    }

    // MARK: midievent dispatch

    private func parseMidiEvent(keyword kw: String, channel: Int?) throws -> [Node] {
        switch kw {
        case "seqnumber":
            advance()
            let n = try expectNumber()
            return [.event(channel: nil, event: .meta(type: 0x00,
                                                       data: [UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)]))]
        case "text":
            advance(); let s = try expectString()
            return [.event(channel: nil, event: .meta(type: 0x01, data: Array(s.utf8)))]
        case "copyright":
            advance(); let s = try expectString()
            return [.event(channel: nil, event: .meta(type: 0x02, data: Array(s.utf8)))]
        case "trackname":
            advance(); let s = try expectString()
            return [.event(channel: nil, event: .meta(type: 0x03, data: Array(s.utf8)))]
        case "instrument":
            advance(); let s = try expectString()
            return [.event(channel: nil, event: .meta(type: 0x04, data: Array(s.utf8)))]
        case "lyric":
            advance(); let s = try expectString()
            return [.event(channel: nil, event: .meta(type: 0x05, data: Array(s.utf8)))]

        case "prefixchannel":
            advance(); _ = try expectNumber()
            return [] // No binary representation for meta/sysex channels

        case "prefixport":
            advance(); let p = try expectNumber()
            return [.event(channel: nil, event: .meta(type: 0x21, data: [UInt8(p & 0x7F)]))]

        case "smpteofs":
            advance()
            let mode = try expectNumber()
            let hr = try expectNumber()
            try expectSymbol(":")
            let mn = try expectNumber()
            try expectSymbol(":")
            let se = try expectNumber()
            try expectSymbol(":")
            let fr = try expectNumber()
            try expectSymbol(":")
            let ff = try expectNumber()
            let encodedHr = UInt8(((mode & 0x03) << 5) | (hr & 0x1F))
            return [.event(channel: nil, event: .meta(type: 0x54,
                                                       data: [encodedHr, UInt8(mn & 0xFF), UInt8(se & 0xFF),
                                                              UInt8(fr & 0xFF), UInt8(ff & 0xFF)]))]

        case "tact":
            advance()
            let nn = try expectNumber()
            try expectSymbol("/")
            let denom = try expectNumber()
            // SMF stores log2(denominator); round to nearest power of two.
            let dd = Int(log2(Double(denom)).rounded())
            guard (1 << dd) == denom else {
                throw error("tact denominator must be a power of two, got \(denom)")
            }
            let cc = try expectNumber()
            let bb = try expectNumber()
            return [.event(channel: nil, event: .meta(type: 0x58,
                                                       data: [UInt8(nn & 0xFF), UInt8(dd),
                                                              UInt8(cc & 0xFF), UInt8(bb & 0xFF)]))]

        case "tempo":
            advance()
            let t = try expectNumber()
            return [.event(channel: nil, event: .meta(type: 0x51,
                                                       data: [UInt8((t >> 16) & 0xFF), UInt8((t >> 8) & 0xFF),
                                                              UInt8(t & 0xFF)]))]

        case "beats":
            advance()
            let b = try expectFloat()
            guard b > 0 else { throw error("beats must be > 0") }
            let t = Int((60_000_000.0 / b).rounded())
            return [.event(channel: nil, event: .meta(type: 0x51,
                                                       data: [UInt8((t >> 16) & 0xFF), UInt8((t >> 8) & 0xFF),
                                                              UInt8(t & 0xFF)]))]

        case "key":
            advance()
            let s = try expectString()
            let (sf, mi) = try parseKeySignature(s)
            let sfByte = UInt8(bitPattern: Int8(sf))
            return [.event(channel: nil, event: .meta(type: 0x59, data: [sfByte, UInt8(mi)]))]

        case "event":
            advance()
            var bytes: [UInt8] = []
            while !(isIdent("end") && isIdentAt(1, "event")) {
                if isEOF() { throw error("Unexpected EOF in event") }
                bytes += try parseByteToken()
            }
            advance(); advance()
            return [.event(channel: nil, event: .raw(bytes))]

        case "metaevent":
            advance()
            let type = try expectNumber()
            var bytes: [UInt8] = []
            while !(isIdent("end") && isIdentAt(1, "metaevent")) {
                if isEOF() { throw error("Unexpected EOF in metaevent") }
                bytes += try parseByteToken()
            }
            advance(); advance()
            return [.event(channel: nil, event: .meta(type: UInt8(type & 0x7F), data: bytes))]

        case "psrmeta":
            // Best-effort: emit as sequencer-specific meta 0x7F.
            advance()
            try expectIdent("chord")
            let chord = try expectString()
            var data = Array(chord.utf8)
            if isIdent("basschord") {
                advance()
                let bass = try expectString()
                data.append(0)
                data += Array(bass.utf8)
            }
            return [.event(channel: nil, event: .meta(type: 0x7F, data: data))]

        case "sysevent":
            advance()
            var bytes: [UInt8] = []
            while !(isIdent("end") && isIdentAt(1, "sysevent")) {
                if isEOF() { throw error("Unexpected EOF in sysevent") }
                bytes += try parseByteToken()
            }
            advance(); advance()
            return [.event(channel: nil, event: .sysex(data: bytes))]

        case "syshex":
            advance()
            var bytes: [UInt8] = []
            while !isIdent("eox") {
                if isEOF() { throw error("Unexpected EOF in syshex") }
                switch current {
                case .number(let n):
                    advance()
                    if n >= 0 && n <= 255 {
                        bytes.append(UInt8(n))
                    } else if n > 255 {
                        var v = n
                        var tmp: [UInt8] = []
                        while v > 0 { tmp.append(UInt8(v & 0xFF)); v >>= 8 }
                        bytes.append(contentsOf: tmp.reversed())
                    }
                case .string(let s):
                    advance()
                    bytes += Array(s.utf8)
                case .ident(let s):
                    if let v = Int(s, radix: 16), (0...255).contains(v) {
                        advance()
                        bytes.append(UInt8(v))
                    } else {
                        throw error("Invalid hex byte '\(s)'")
                    }
                default:
                    throw error("Unexpected token in syshex")
                }
            }
            advance() // consume eox
            return [.event(channel: nil, event: .sysex(data: bytes))]

        case "gmreset":
            advance()
            return [.event(channel: nil, event: .sysex(data: [0x7E, 0x7F, 0x09, 0x01]))]

        case "gsreset", "gsenter":
            advance()
            return [.event(channel: nil, event: .sysex(data: [0x41, 0x10, 0x42, 0x12, 0x40, 0x00, 0x7F, 0x00, 0x41]))]

        case "gsexit":
            advance()
            return [.event(channel: nil, event: .sysex(data: [0x41, 0x10, 0x42, 0x12, 0x40, 0x00, 0x7F, 0x00, 0x40]))]

        case "program":
            advance()
            if case .ident(let s) = current, ["A", "B", "C", "D"].contains(s), case .number = peek(1) {
                advance()
                let prog = try expectNumber()
                let bankIndex: Int
                switch s {
                case "A": bankIndex = 0
                case "B": bankIndex = 1
                case "C": bankIndex = 2
                default: bankIndex = 3
                }
                return [
                    ccNode(0, bankIndex, channel: channel),
                    .event(channel: channel, event: .channel(type: 0xC, data: [UInt8(prog & 0x7F)]))
                ]
            }
            let prog = try parseProgramNumber()
            return [.event(channel: channel, event: .channel(type: 0xC, data: [UInt8(prog & 0x7F)]))]

        case "control":
            advance()
            let c = try expectNumber()
            let v = try expectNumber()
            return [ccNode(c, v, channel: channel)]

        case "hbank":
            advance(); let v = try expectNumber()
            return [ccNode(0, v, channel: channel)]

        case "lbank":
            advance(); let v = try expectNumber()
            return [ccNode(32, v, channel: channel)]

        case "banka":
            advance(); return [ccNode(0, 0, channel: channel)]
        case "bankb":
            advance(); return [ccNode(0, 1, channel: channel)]
        case "bankc":
            advance(); return [ccNode(0, 2, channel: channel)]
        case "bankd":
            advance(); return [ccNode(0, 3, channel: channel)]
        case "bankdrum":
            advance(); return [ccNode(0, 4, channel: channel)]

        case "balance":
            advance()
            let v: Int
            if isIdent("left") { advance(); v = 0 }
            else if isIdent("right") { advance(); v = 127 }
            else { v = try expectNumber() }
            return [ccNode(10, v, channel: channel)]

        case "hold":
            advance()
            let v: Int
            if isIdent("on") { advance(); v = 127 }
            else if isIdent("off") { advance(); v = 0 }
            else { v = try expectNumber() }
            return [ccNode(64, v, channel: channel)]

        case "pitchbendrange":
            advance()
            let v = try expectNumber()
            return [
                ccNode(101, 0, channel: channel),
                ccNode(100, 0, channel: channel),
                ccNode(6, v, channel: channel),
                ccNode(38, 0, channel: channel)
            ]

        case "localon":
            advance(); return [ccNode(122, 127, channel: channel)]
        case "localoff":
            advance(); return [ccNode(122, 0, channel: channel)]
        case "silent":
            advance(); return [ccNode(120, 0, channel: channel)]
        case "allnotesoff":
            advance(); return [ccNode(123, 0, channel: channel)]
        case "omnioff":
            advance(); return [ccNode(124, 0, channel: channel)]
        case "omnion":
            advance(); return [ccNode(125, 0, channel: channel)]
        case "monoon":
            advance(); return [ccNode(126, 0, channel: channel)]
        case "polyon":
            advance(); return [ccNode(127, 0, channel: channel)]

        case "songpos":
            advance()
            let v = try expectNumber()
            return [.event(channel: nil, event: .raw([0xF2, UInt8(v & 0x7F), UInt8((v >> 7) & 0x7F)]))]

        case "songselect":
            advance()
            let v = try expectNumber()
            return [.event(channel: nil, event: .raw([0xF3, UInt8(v & 0x7F)]))]

        case "tunerequest":
            advance(); return [.event(channel: nil, event: .raw([0xF6]))]
        case "timingclock":
            advance(); return [.event(channel: nil, event: .raw([0xF8]))]
        case "start":
            advance(); return [.event(channel: nil, event: .raw([0xFA]))]
        case "continue":
            advance(); return [.event(channel: nil, event: .raw([0xFB]))]
        case "stop":
            advance(); return [.event(channel: nil, event: .raw([0xFC]))]
        case "activesensing":
            advance(); return [.event(channel: nil, event: .raw([0xFE]))]

        case "polyaftertouch":
            advance()
            let (note, named) = try parseNote()
            let pressure = try expectNumber()
            return [.event(channel: channel,
                           event: .polyAftertouch(note: note, pressure: pressure, transpose: named))]

        case "aftertouch":
            advance()
            let v = try expectNumber()
            return [.event(channel: channel,
                           event: .channel(type: 0xD, data: [UInt8(max(0, min(127, v)))]))]

        case "pitch":
            advance()
            try expectIdent("bend")
            let v = try expectNumber()
            return [.event(channel: channel, event: .pitchBend(value: v))]

        default:
            if let cc = Parser.simpleCC[kw] {
                advance()
                let v = try expectNumber()
                return [ccNode(cc, v, channel: channel)]
            }
            throw error("Unhandled keyword '\(kw)'")
        }
    }

    private static let midiEventKeywords: Set<String> = [
        "seqnumber", "text", "copyright", "trackname", "instrument", "lyric",
        "prefixchannel", "prefixport", "smpteofs", "tact", "tempo", "beats", "key",
        "event", "metaevent", "psrmeta", "sysevent", "syshex",
        "gmreset", "gsreset", "gsenter", "gsexit",
        "program", "control", "hbank", "lbank", "banka", "bankb", "bankc", "bankd", "bankdrum",
        "balance", "hold", "reverb", "chorus", "brightness", "expression",
        "pitchmodulation", "wheel", "breath", "foot", "portamentotime", "portamento",
        "data", "volume", "sustain", "sostenuto", "softpedal", "datainc", "datadec",
        "highRPN", "lowRPN", "pitchbendrange", "localon", "localoff", "silent",
        "allnotesoff", "omnioff", "omnion", "monoon", "polyon",
        "songpos", "songselect", "tunerequest", "timingclock", "start", "continue", "stop",
        "activesensing", "polyaftertouch", "aftertouch", "pitch"
    ]

    private static let simpleCC: [String: Int] = [
        "reverb": 91, "chorus": 93, "brightness": 74, "expression": 11,
        "pitchmodulation": 1, "wheel": 1, "breath": 2, "foot": 4,
        "portamentotime": 5, "portamento": 65, "data": 6, "volume": 7,
        "sustain": 64, "sostenuto": 66, "softpedal": 67,
        "datainc": 96, "datadec": 97, "highRPN": 101, "lowRPN": 100
    ]
}

// MARK: - Track writer

final class TrackWriter {
    var data = Data()
    var pendingDelta = 0
    var transpose = 0
    var velocityOn = 127
    var velocityOff = 0
    var defaultChannel = 1
    let song: Song

    init(song: Song) {
        self.song = song
    }

    func execute(_ nodes: [Node], parts: [String: [Node]]) throws {
        for node in nodes {
            switch node {
            case .delta(let d):
                pendingDelta += d
            case .print:
                break
            case .transpose(let t):
                transpose = t
            case .velocyon(let v):
                velocityOn = v
            case .velocyoff(let v):
                velocityOff = v
            case .part:
                break // already collected
            case .copyPart(let name):
                guard let body = parts[name] else {
                    throw MIDIASCIIError.parser("Unknown part '\(name)'", token: "")
                }
                try execute(body, parts: parts)
            case .loop(let count, let body):
                if count > 0 {
                    for _ in 0..<count {
                        try execute(body, parts: parts)
                    }
                }
            case .event(let ch, let ev):
                try emit(ev, channel: ch ?? defaultChannel)
            }
        }
    }

    func writeEndOfTrack() {
        writeEvent([0xFF, 0x2F, 0x00])
    }

    private func isActive(_ channel: Int) -> Bool {
        if !song.soloChannels.isEmpty {
            return song.soloChannels.contains(channel)
        }
        return !song.mutedChannels.contains(channel)
    }

    private func emit(_ ev: MidiEvent, channel: Int) throws {
        switch ev {
        case .meta(let type, let data):
            writeEvent([0xFF, type] + vlqBytes(data.count) + data)

        case .sysex(let data):
            var bytes: [UInt8] = [0xF0]
            bytes += vlqBytes(data.count + 1)
            bytes += data
            bytes.append(0xF7)
            writeEvent(bytes)

        case .raw(let bytes):
            writeEvent(bytes)

        case .channel(let type, let data):
            guard isActive(channel) else { return }
            let status = (type << 4) | UInt8((channel - 1) & 0x0F)
            writeEvent([status] + data)

        case .noteOn(let note, let velocity, let useTranspose):
            guard isActive(channel) else { return }
            let n = clampNote(useTranspose ? note + transpose : note)
            let v = velocity < 0 ? velocityOn : velocity
            writeEvent([0x90 | UInt8((channel - 1) & 0x0F), UInt8(n), UInt8(clamp7(v))])

        case .noteOff(let note, let velocity, let useTranspose):
            guard isActive(channel) else { return }
            let n = clampNote(useTranspose ? note + transpose : note)
            let v = velocity < 0 ? velocityOff : velocity
            writeEvent([0x80 | UInt8((channel - 1) & 0x0F), UInt8(n), UInt8(clamp7(v))])

        case .note(let note, let velocity, let duration, let useTranspose):
            if !isActive(channel) {
                pendingDelta += duration
                return
            }
            let n = clampNote(useTranspose ? note + transpose : note)
            let v = velocity < 0 ? velocityOn : velocity
            writeEvent([0x90 | UInt8((channel - 1) & 0x0F), UInt8(n), UInt8(clamp7(v))])
            pendingDelta = duration
            writeEvent([0x80 | UInt8((channel - 1) & 0x0F), UInt8(n), 0])

        case .pitchBend(let value):
            guard isActive(channel) else { return }
            let v = max(0, min(16383, value))
            writeEvent([0xE0 | UInt8((channel - 1) & 0x0F), UInt8(v & 0x7F), UInt8((v >> 7) & 0x7F)])

        case .polyAftertouch(let note, let pressure, let useTranspose):
            guard isActive(channel) else { return }
            let n = clampNote(useTranspose ? note + transpose : note)
            writeEvent([0xA0 | UInt8((channel - 1) & 0x0F), UInt8(n), UInt8(clamp7(pressure))])
        }
    }

    private func writeEvent(_ bytes: [UInt8]) {
        writeVLQ(pendingDelta)
        pendingDelta = 0
        data.append(contentsOf: bytes)
    }

    private func writeVLQ(_ value: Int) {
        data.append(contentsOf: vlqBytes(value))
    }

    private func vlqBytes(_ value: Int) -> [UInt8] {
        var v = max(0, value)
        var buf: [UInt8] = [UInt8(v & 0x7F)]
        v >>= 7
        while v > 0 {
            buf.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        return buf.reversed()
    }

    private func clampNote(_ n: Int) -> Int { max(0, min(127, n)) }
    private func clamp7(_ n: Int) -> Int { max(0, min(127, n)) }
}

// MARK: - Song writer (SMF container)

enum SongWriter {
    static func write(_ song: Song) throws -> Data {
        var out = Data()

        // Header chunk
        out.append(contentsOf: Array("MThd".utf8))
        out.append(contentsOf: [0, 0, 0, 6])
        out.append(UInt8((song.version >> 8) & 0xFF))
        out.append(UInt8(song.version & 0xFF))
        out.append(UInt8((song.tracks.count >> 8) & 0xFF))
        out.append(UInt8(song.tracks.count & 0xFF))
        out.append(UInt8((song.division >> 8) & 0xFF))
        out.append(UInt8(song.division & 0xFF))

        for track in song.tracks {
            let tw = TrackWriter(song: song)
            tw.defaultChannel = track.channel ?? 1

            var parts: [String: [Node]] = [:]
            collectParts(track.nodes, into: &parts)

            try tw.execute(track.nodes, parts: parts)
            tw.writeEndOfTrack()

            let trackData = tw.data
            out.append(contentsOf: Array("MTrk".utf8))
            let len = trackData.count
            out.append(UInt8((len >> 24) & 0xFF))
            out.append(UInt8((len >> 16) & 0xFF))
            out.append(UInt8((len >> 8) & 0xFF))
            out.append(UInt8(len & 0xFF))
            out.append(trackData)
        }

        return out
    }

    private static func collectParts(_ nodes: [Node], into parts: inout [String: [Node]]) {
        for node in nodes {
            switch node {
            case .part(let name, let body):
                parts[name] = body
                collectParts(body, into: &parts)
            case .loop(_, let body):
                collectParts(body, into: &parts)
            default:
                break
            }
        }
    }
}
