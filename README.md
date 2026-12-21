# Starry

Starry is a small SwiftUI demo that draws a row of animated cartoon stars on a night-sky gradient. Each star has a dark outline, a colored body, and expressive eyes with irises, highlights, and blush. The eyes blink and glance sideways, and each star has an open, tongue-showing mouth that opens and closes. The stars float up and down, wobble, and pulse, and small white sparkles twinkle in the background.

The project is intentionally minimal: two Swift files, a small build script, no dependencies, and no Xcode project required.

## Features

- Five-pointed stars built from a custom `StarShape`
- Five colors: gold, pink, cyan, lavender, and mint
- Eyes with irises, highlights, and blinking at random intervals
- Eyes that glance in a new direction after each blink
- Animated open mouths with a tongue
- Floating, wobbling, and pulsing animations with randomized timing
- A responsive layout that scales with the window size
- Twinkling background sparkles over a gradient backdrop

## Project Structure

```
Starry/
├── main.swift        # App entry point, layout, and the main view
├── CartoonStar.swift # StarShape, Mouth, CartoonStar, and Eye views
├── build.sh          # Compiles the app and packages it as Starry.app
└── README.md
```

Running `build.sh` creates `Starry.app`, which is not part of the source files.

## Requirements

- A Mac running **macOS 14 (Sonoma) or later**
- **Swift 5.9 or later**, available through Xcode or the Command Line Tools
- The SwiftUI APIs and `Task.sleep(for:)` used here need macOS 14 or newer, so this project will not build for older systems such as macOS 10.13 (High Sierra) without a port to AppKit or Core Animation.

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

The script compiles `main.swift` and `CartoonStar.swift`, creates `Starry.app` with an `Info.plist`, and signs the bundle for local use.

### 3. Launch the app

```bash
open Starry.app
```

You can also double-click `Starry.app` in Finder. To keep it handy, drag it into `/Applications` or onto the Dock. The app appears in Cmd-Tab and the Dock as "Starry." Press **Command-Q** to quit.

## Building in Xcode (Optional)

Xcode can build the same app and provides its own `Info.plist` and entry point.

1. In Xcode, choose **File > New > Project**, select **macOS > App**, and choose **SwiftUI** for the interface and **Swift** for the language.
2. Delete the default `ContentView.swift` and the generated app file.
3. Drag `CartoonStar.swift` into the project, and select **Copy items if needed**.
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

## License

CC0 1.0 Universal.

<https://creativecommons.org/publicdomain/zero/1.0/>
