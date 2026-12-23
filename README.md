# Starry

Starry is a small graphical program for children written in Swift.
Starry draws a row of animated cartoon stars on a night-sky gradient
and plays "Twinkle Twinkle Little Star" on loop.

Video demo:

<https://github.com/user-attachments/assets/2bcab1f4-7067-4a25-8cb1-55b3f7fbe55a>

The program compiles and runs on macOS Sonoma (14) and later,
and does not require a full Xcode to be installed in order to build.
Only the [Xcode Command-Line Tools][xcode-command-line-tools]
are needed in order to build.

Each star has a dark outline, a colored body, and expressive eyes with irises,
highlights, and blush. The eyes blink and glance sideways, and each star has
an open, tongue-showing mouth that opens and closes.
The stars float up and down, wobble, and pulse, and small white sparkles
twinkle in the background.

The song is written in the GNMIDI[^1] **MIDI ASCII Text** format[^2][^3]
(a readable, text-based MIDI format). `build.sh` compiles it to a Standard
MIDI File and ships the `.mid` in the app bundle; at launch, the app renders
the MIDI offline to WAV data with the system DLS soundbank and loops it with
`NSSound`.

## Requirements

- A Mac running **macOS 14 (Sonoma) or later**
- **Swift 5.9 or later**, available through Xcode or the Command-Line Tools
- A working audio output device

The SwiftUI APIs and `Task.sleep(for:)` used here need macOS 14 or newer,
so this project will not build for older systems
such as macOS 10.13 (High Sierra) without a port to AppKit or Core Animation.

## Building with build.sh

### 1. Install the Command-Line Tools

If you don't have the Xcode Command-Line Tools installed,
open Terminal and run:

```zsh
xcode-select --install
```

Follow the prompts to finish the installation.
Then tell zsh to pick up newly installed commands:

```zsh
rehash
```

Confirm that the Swift compiler is available:

```zsh
swift --version
```

### 2. Run the build script

From the project folder, run:

```zsh
./build.sh
```

The script:

1. Compiles `CompileSong.swift` together with `MIDIASCIICompiler.swift`
   and runs it to turn `twinkle_twinkle_little_star.txt` into
   `twinkle_twinkle_little_star.mid`, validating the result as it is written.
2. Compiles `main.swift`, `CartoonStar.swift`, and `SongRenderer.swift` into
   `Starry.app`.
3. Renders `cartoon-star-icon.svg` to `AppIcon.icns` (using `rsvg-convert`
   from librsvg when it is installed, otherwise QuickLook's `qlmanage`, which
   ships with macOS).
4. Writes `Info.plist` and ad-hoc signs the bundle for local use.

Temporary files live in `.build/` and are removed when the script exits.
The last line of a successful build is `==> Built .../Starry.app`.

### 3. Launch the app

```zsh
open Starry.app
```

You can also double-click `Starry.app` in Finder.
To keep it handy, drag it into `/Applications` or onto the Dock.
Press **Command-Q** to quit.

## How the music works

### At build time

`CompileSong` compiles `twinkle_twinkle_little_star.txt` into Standard MIDI
File bytes, writes them to `twinkle_twinkle_little_star.mid`, and then parses
them back with `SongRenderer.parseSMF` — the same reader the app uses. The
build fails if the SMF does not parse, contains no notes, or has a lead-in
before the first note.

### At launch

`StarMusicPlayer` renders the bundled `.mid` in the background while the
window opens:

1. **Load** `twinkle_twinkle_little_star.mid` from the app bundle.
2. **Parse** the SMF (note-on / note-off events and the tempo map) with
   `SongRenderer.parseSMF`. This avoids `AVAudioSequencer`, which on the
   development machine rejected the SMF with an empty track list.
3. **Render** the notes to 16-bit stereo WAV data by driving
   `AVAudioUnitSampler` from an `AVAudioEngine` running in
   **manual rendering mode**, with Grand Piano (program 0) loaded from the
   system DLS soundbank. Manual rendering does not touch AUHAL, so it avoids
   the `OSStatus -10852` ("failed call=impl->Start") that every real-time
   path (AVAudioEngine, AVAudioSequencer, and AudioToolbox's
   MusicPlayer/DLSSynth) hit on this system.
4. **Play** the WAV data with `NSSound(data:)`, setting `loops = true`.
   NSSound uses the AudioServices path, which is the same path that plays
   the system alert sound and which is known to work.

Rendering runs off the main thread, so the window appears immediately;
`start()` latches the play request until the render finishes. Nothing is
written to disk at runtime. `stop()` stops playback but keeps the rendered
sound, so the view can reappear without re-rendering.

The song is 12 bars at 120 BPM, just over 24 seconds. The render ends with
a 150 ms release tail and a 100 ms fade-out, so the loop point neither
clicks nor pauses audibly.

`StarMusicPlayer` and `SongRenderer` print a few progress and error lines
(note count, scheduled event count, WAV size, `NSSound.play()` result) to
the console.

Channel program changes, control changes, pitch bend, channel pressure, and
polyphonic aftertouch are forwarded to the sampler at their scheduled times.
The sampler begins with the system Grand Piano preset (program 0); a program
change in the MIDI stream replaces it for that channel.

## Inspecting the compiled SMF

`tools/dump_smf.py` prints every event in a Standard MIDI File — its delta
time, tick, status, and bytes — which is handy when editing
`twinkle_twinkle_little_star.txt`:

```zsh
python3 tools/dump_smf.py Starry.app/Contents/Resources/twinkle_twinkle_little_star.mid
```

## Repository layout

- `main.swift` — app entry point, SwiftUI views, and `StarMusicPlayer`
- `CartoonStar.swift` — the star shape, eyes, mouth, and animation
- `SongRenderer.swift` — SMF parser, offline renderer, WAV encoder
- `MIDIASCIICompiler.swift` — MIDI ASCII Text → Standard MIDI File compiler
- `CompileSong.swift` — build-time tool that runs the compiler and validates the SMF
- `twinkle_twinkle_little_star.txt` — the song, in MIDI ASCII Text
- `cartoon-star-icon.svg` — app icon source; `build.sh` renders it to `.icns`
- `build.sh` — builds `Starry.app`
- `tools/dump_smf.py` — SMF event dumper

## Building in Xcode (Optional)

Xcode can build the same app and provides its own `Info.plist` and entry point.

1. In Xcode, choose **File > New > Project**, select **macOS > App**, and choose **SwiftUI** for the interface and **Swift** for the language.
2. Delete the default `ContentView.swift` and the generated app file.
3. Run `./build.sh` once in Terminal so that `twinkle_twinkle_little_star.mid` exists (it lands in `Starry.app/Contents/Resources/`). Then drag `CartoonStar.swift`, `SongRenderer.swift`, and that `.mid` file into the project, selecting **Copy items if needed**. Confirm the `.mid` file is included in **Copy Bundle Resources** for the app target (open the target, then **Build Phases > Copy Bundle Resources**). `MIDIASCIICompiler.swift` and `CompileSong.swift` are only used by `build.sh` and do not need to be added.
4. Create a new Swift file named `StarryApp.swift`, and paste in the contents of `main.swift`. Don't name the file `main.swift`, because Xcode treats that name as top-level code, which conflicts with `@main`.
5. In `StarryApp.swift`, remove the `StarryApp.main()` call at the bottom of the file, and add `@main` above `struct StarryApp: App`.
6. Press **Command-R** to build and run.

## License

CC0 1.0 Universal.

<https://creativecommons.org/publicdomain/zero/1.0/>

## Footnotes

[xcode-command-line-tools]: https://developer.apple.com/documentation/xcode/command-line-tools "Command-line tools | Apple Developer Documentation"

[^1]: https://www.gnmidi.com/handbook/english/about_gnmidi.htm "About the GNMIDI project"
[^2]: https://www.gnmidi.com/handbook/english/midi2txt.htm "MIDI to ASCII Text"
[^3]: https://www.gnmidi.com/handbook/english/bnf.htm "ASCII Text syntax"
