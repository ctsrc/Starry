# Starry

Starry is a small SwiftUI demo that draws a grid of animated cartoon stars on a night-sky gradient. Each star has a dark outline, a colored body, and cute blinking eyes with blush and a smile. The stars float up and down, wobble, and pulse, and small white sparkles twinkle in the background.

The project is intentionally minimal: two Swift files, no dependencies, and no Xcode project required.

## Features

- Five-pointed stars built from a custom `StarShape`
- Five colors: gold, pink, cyan, lavender, and mint
- Eyes that blink at random intervals
- Floating, wobbling, and pulsing animations with randomized timing
- Twinkling background sparkles over a gradient backdrop

## Project Structure

```
Starry/
├── main.swift        # App entry point and the main view
├── CartoonStar.swift # StarShape, CartoonStar, and Eye views
└── README.md
```

## Requirements

- A Mac running **macOS 14 (Sonoma) or later**
- **Swift 5.9 or later**, available through Xcode or the Command Line Tools
- The SwiftUI APIs and `Task.sleep(for:)` used here need macOS 14 or newer, so this project will not build for older systems such as macOS 10.13 (High Sierra) without a port to AppKit or Core Animation.

## Building from the Command Line

### 1. Install the Command Line Tools

If you don't have Xcode installed, open Terminal and run:

```bash
xcode-select --install
```

Follow the prompts to finish the installation. To confirm that the Swift compiler is available, run:

```bash
swift --version
```

### 2. Get the source files

Put `main.swift` and `CartoonStar.swift` in the same folder. If you start from a file called `StarryApp.swift`, rename it:

```bash
mv StarryApp.swift main.swift
```

### 3. Compile

From the project folder, run:

```bash
swiftc main.swift CartoonStar.swift -o Starry
```

This produces an executable named `Starry`. The `-parse-as-library` flag is not needed here because the entry file is named `main.swift`.

### 4. Run

```bash
./Starry
```

A window opens showing the animated stars. Press **Command-Q** to quit, or press **Control-C** in the Terminal window that launched the app.

## Building in Xcode (Optional)

1. In Xcode, choose **File > New > Project**, select **macOS > App**, and choose **SwiftUI** for the interface.
2. Delete the default `ContentView.swift` and the generated app file.
3. Add `CartoonStar.swift` to the project.
4. Create a new Swift file that contains the `App` struct, the `ContentView` struct, and the `Sparkle` view from `main.swift`. Mark the `App` struct with `@main` and remove the `StarryApp.main()` call, since Xcode provides the entry point.
5. Press **Command-R** to build and run.

## Troubleshooting

- **`error: no such module 'SwiftUI'`**: The compiler is not targeting macOS. Run `swiftc` on a Mac, and confirm that `xcode-select -p` prints a valid developer directory.
- **`'main' attribute cannot be used in a file that contains top-level code`**: The entry file contains both `@main` and top-level code. Use `main.swift` with `StarryApp.main()`, and remove `@main`.
- **`'App' is only available in macOS 11.0 or newer`** or similar availability errors: Your Mac is running an older macOS version than the project supports. Update to macOS 14 or later.
- **The window opens but nothing moves**: Check that you are running macOS 14 or later, and make sure the build did not fail silently.

## License

CC0 1.0 Universal.

<https://creativecommons.org/publicdomain/zero/1.0/>
