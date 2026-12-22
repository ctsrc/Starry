# Starry

Starry is a small SwiftUI demo that draws a row of animated cartoon stars on a night-sky gradient while playing "Twinkle Twinkle Little Star" on loop. Each star has a dark outline, a colored body, and expressive eyes with irises, highlights, and blush. The eyes blink and glance sideways, and each star has an open, tongue-showing mouth that opens and closes. The stars float up and down, wobble, and pulse, and small white sparkles twinkle in the background.

The song is written in **MIDI ASCII Text** (a readable, text-based MIDI format) and compiled to Standard MIDI File bytes at runtime by `MIDIASCIICompiler.swift`. The compiled MIDI is rendered to a temporary WAV in offline mode and then played with `NSSound`, which avoids a class of audio-device problems that affected `AVAudioEngine` and `MusicPlayer` on some machines.

The project is intentionally minimal: three Swift files, one text file, a small build script, no dependencies, and no Xcode project required.

## Features

- Five-pointed stars built from a custom `StarShape`
- Five colors: gold, pink, cyan, lavender, and mint
- Eyes with irises, highlights, and blinking at random intervals
- Eyes that glance in a new direction after each blink
- Animated open mouths with a tongue
- Floating, wobbling, and pulsing animations with randomized timing
- A responsive layout that scales with the window size
- Twinkling background sparkles over a gradient backdrop
- "Twinkle Twinkle Little Star" compiled from MIDI ASCII Text and played on loop

## Project Structure

```
Starry/
├── main.swift                        # App entry point, layout, and music playback
├── CartoonStar.swift                 # StarShape, Mouth, CartoonStar, and Eye views
├── MIDIASCIICompiler.swift           # MIDI ASCII Text -> SMF binary compiler
├── twinkle_twinkle_little_star.txt   # The song, in MIDI ASCII Text
├── build.sh                          # Compiles the app and packages it as Starry.app
└── README.md
```

Running `build.sh` creates `Starry.app`, which is not part of the source files.

## Requirements

- A Mac running **macOS 14 (Sonoma) or later**
- **Swift 5.9 or later**, available through Xcode or the Command Line Tools
- A working audio output device

The SwiftUI APIs and `Task.sleep(for:)` used here need macOS 14 or newer, so this project will not build for older systems such as macOS 10.13 (High Sierra) without a port to AppKit or Core Animation.

## Building with build.sh

### 1. Install the Command Line Tools

If you don't have Xcode installed, open Terminal and run:

```bash
xcode-select --install
```

Follow the prompts to finish the installation. To confirm that the Swift compiler is available, run:

```bash
swift --version
```

### 2. Run the build script

From the project folder, run:

```bash
./build.sh
```

The script compiles `main.swift`, `CartoonStar.swift`, and `MIDIASCIICompiler.swift`, creates `Starry.app` with an `Info.plist`, copies `twinkle_twinkle_little_star.txt` into `Contents/Resources/`, and signs the bundle for local use.

### 3. Launch the app

```bash
open Starry.app
```

You can also double-click `Starry.app` in Finder. To keep it handy, drag it into `/Applications` or onto the Dock. The app appears in Cmd-Tab and the Dock as "Starry." Press **Command-Q** to quit.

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

## Troubleshooting

- **`./build.sh: Permission denied`**: The script isn't marked as executable. Run `chmod +x build.sh`, then try again.
- **`error: no such module 'SwiftUI'`**: The Swift compiler can't find the macOS SDK. Run `xcode-select --install`, then confirm that `xcode-select -p` prints a valid developer directory.
- **`redefinition of module 'SwiftBridging'`**: The Command Line Tools have a mismatch between the Swift compiler and the macOS SDK. Run `sudo rm -rf /Library/Developer/CommandLineTools`, then `xcode-select --install` to reinstall them.
- **`codesign` fails with "resource fork, Finder information, or similar detritus not allowed"**: The project folder has extended attributes, often from iCloud Drive or Desktop sync. Move the project to a folder outside iCloud, or run `xattr -cr Starry.app` and then `./build.sh` again.
- **The app doesn't come to the front or doesn't appear in Cmd-Tab**: Launch it with `open Starry.app` instead of running the binary from Terminal. If it still doesn't come forward, add an `init()` to `StarryApp` in `main.swift` that calls `NSApplication.shared.setActivationPolicy(.regular)` and `NSApplication.shared.activate(ignoringOtherApps: true)`, and add `import AppKit` at the top of the file.
- **`'main' attribute cannot be used in a file that contains top-level code`** (Xcode): The entry file is named `main.swift`, or it still contains the `StarryApp.main()` call. Follow step 4 and step 5 in the Xcode section.
- **`'App' is only available in macOS 11.0 or newer`** or similar availability errors: Your Mac is running an older macOS version than the project supports. Update to macOS 14 or later.
- **The window opens but nothing moves**: Check that you are running macOS 14 or later, and rebuild with `./build.sh` to make sure the compile step didn't fail silently.
- **The window opens, the stars animate, but there is no music**: Look for a red caption banner at the bottom of the window — it shows any error from the music pipeline. Also check Console.app filtered to `Starry`; the pipeline logs `compiled SMF`, `scheduled … events over … s`, `rendered WAV`, and `NSSound.play() returned …`. If the last line is missing, the failure happened earlier and the banner explains why. If `NSSound.play()` returned `true` but you still hear nothing, NSSound respects the **alert volume** (System Settings > Sound > Alert volume), not the general output volume; raise the alert volume and check that the output device is correct.
- **The music is too loud or too quiet relative to other apps**: NSSound plays at the system **alert volume**. Adjust it in System Settings > Sound > Alert volume.
- **The music has a gap when it loops**: The loop restart is handled by `NSSound.loops = true` and is normally gapless, but if you notice a short silence, that is the WAV boundary crossing. A future change to `AVPlayer` with an `AVComposition` or a longer rendered file could smooth it out.

## License

CC0 1.0 Universal.

<https://creativecommons.org/publicdomain/zero/1.0/>
