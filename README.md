# Starry

Starry is a small graphical program for children written in Swift.

Starry draws a row of animated cartoon stars on a night-sky gradient
and plays "Twinkle Twinkle Little Star" on loop.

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
(a readable, text-based MIDI format) and compiled to Standard MIDI File bytes
at runtime by `MIDIASCIICompiler.swift`. The compiled MIDI is rendered
to a temporary WAV in offline mode and then played with `NSSound`.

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

The script compiles the Swift source files, creates `Starry.app`
and signs the bundle for local use.

### 3. Launch the app

```zsh
open Starry.app
```

You can also double-click `Starry.app` in Finder.

To keep it handy, drag it into `/Applications` or onto the Dock.

Press **Command-Q** to quit.

## How the music works

When the view appears, `StarMusicPlayer.start()` does the following:

1. **Load** `twinkle_twinkle_little_star.txt` from the app bundle.
2. **Compile** it to Standard MIDI File bytes with
   `MIDIASCIICompiler.compile(_:)`.
3. **Parse** the SMF directly (note-on / note-off events and the first
   tempo meta) — this avoids `AVAudioSequencer`, which on the
   development machine rejected the SMF with an empty track list.
4. **Render** the parsed events to a temporary WAV by driving
   `AVAudioUnitSampler` from an `AVAudioEngine` running in
   **manual rendering mode**. Manual rendering does not touch AUHAL,
   so it avoids the `OSStatus -10852` ("failed call=impl->Start") that
   every real-time path (AVAudioEngine, AVAudioSequencer, and
   AudioToolbox's MusicPlayer/DLSSynth) hit on this system.
5. **Play** the WAV with `NSSound`, setting `loops = true`. NSSound
   uses the AudioServices path, which is the same path that plays the
   system alert sound and which is known to work.

On stop, the WAV and the intermediate SMF temp file are deleted.

Known limitations of this pipeline for arbitrary MIDI ASCII files:

- Mid-track tempo changes are not honored; the first tempo is used for
  the whole track. Twinkle has a single tempo at the top, so this is
  sufficient here.
- Program changes, CCs, pitch bend and poly aftertouch are not applied
  during the render; the sampler always uses program 0 (Acoustic
  Grand Piano). Twinkle declares `program GrandPno` and uses no CCs,
  so this is sufficient here.

## Building in Xcode (Optional)

Xcode can build the same app and provides its own `Info.plist` and entry point.

1. In Xcode, choose **File > New > Project**, select **macOS > App**, and choose **SwiftUI** for the interface and **Swift** for the language.
2. Delete the default `ContentView.swift` and the generated app file.
3. Drag `CartoonStar.swift`, `MIDIASCIICompiler.swift`, and `twinkle_twinkle_little_star.txt` into the project, and select **Copy items if needed**. Confirm the `.txt` file is included in **Copy Bundle Resources** for the app target (open the target, then **Build Phases > Copy Bundle Resources**).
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
