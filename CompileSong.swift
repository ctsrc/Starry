//
//  CompileSong.swift
//
//  Build-time tool: compiles the MIDI ASCII source into a Standard MIDI File
//  that gets bundled into Starry.app, then parses the result back with the
//  same reader the app uses so a malformed SMF fails the build.
//
//  Usage: CompileSong <input.txt> <output.mid>
//
import Foundation

@main
struct CompileSong {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 3 else {
            FileHandle.standardError.write(
                Data("usage: CompileSong <input.txt> <output.mid>\n".utf8))
            exit(1)
        }
        do {
            try run(input: args[1], output: args[2])
        } catch {
            FileHandle.standardError.write(Data("CompileSong: \(error)\n".utf8))
            exit(1)
        }
    }

    static func run(input: String, output: String) throws {
        // 1. Compile ASCII MIDI -> SMF bytes.
        let source = try String(contentsOfFile: input, encoding: .utf8)
        let smf = try MIDIASCIICompiler.compile(source)

        // 2. Write the SMF.
        try smf.write(to: URL(fileURLWithPath: output))
        print("CompileSong: wrote \(output) (\(smf.count) bytes)")

        // 3. Self-check: parse the bytes we just wrote with the runtime
        //    parser so a malformed SMF fails the build instead of showing
        //    up as silence (or an error overlay) at launch.
        let notes = try SongRenderer.parseSMF(smf)
        guard !notes.isEmpty else {
            throw SongRenderError("compiled SMF contains no notes")
        }
        let firstStart = notes[0].start
        guard firstStart <= 0.01 else {
            throw SongRenderError(String(
                format: "first note starts at %.2f s (expected 0); compiled SMF has an unexpected lead-in",
                firstStart))
        }
        let songEnd = notes.map(\.end).max() ?? 0
        print(String(format: "CompileSong: SMF OK - %d notes, %.2f s", notes.count, songEnd))
    }
}