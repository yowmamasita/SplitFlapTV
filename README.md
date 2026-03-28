# SplitFlapTV

A split-flap display screensaver for Apple TV. Displays rotating inspirational quotes with realistic mechanical animation, gear movement, and sound - inspired by classic [Solari boards](https://en.wikipedia.org/wiki/Split-flap_display) found in airports and train stations, and modern products like [Vestaboard](https://www.vestaboard.com/).

![SplitFlapTV](screenshots/screensaver.png)

## Features

- **Split-flap animation** - 132 tiles (6x22 grid) with forward-only drum rotation through 94 printable ASCII characters
- **Mechanical sound** - Pre-mixed rolling audio with acceleration/deceleration curves, plus a final backstop click
- **Side-profile gears** - Animated gear teeth visible on each tile seam, rotating in sync with character changes
- **OLED-friendly** - True black backgrounds, dark tile colors, reduced brightness text
- **Remote control** - Navigate quotes with Siri Remote (left/right to change, select to advance)
- **Auto-rotation** - Cycles through 25 quotes every 45 seconds

## Requirements

- Xcode 15+
- tvOS 17.0+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Build & Run

```bash
brew install xcodegen   # if needed
xcodegen generate
open SplitFlapTV.xcodeproj
```

Select the **SplitFlapTV** scheme and an Apple TV destination, then build and run.

### Benchmark Mode

Add `-benchmark` as a launch argument (Edit Scheme > Run > Arguments) to run an automated 4-phase performance test (~85 seconds). Results are written to the app's Documents directory as JSON and a human-readable summary.

## Architecture

### Rendering

The entire 132-tile board is drawn in a single SwiftUI `Canvas` - one imperative draw call per frame, zero view tree diffing. Text is pre-resolved per unique character. The flap-fall effect approximates 3D rotation with vertical scaling.

### Animation

A single `CADisplayLink` drives all 132 tiles through a centralized `DrumCoordinator` state machine. Each tile has its own `@Observable` display state for granular invalidation. Animation is wall-clock-based, not frame-count-based.

Per drum step: `cascadeWait` > `motor` > `hold` > `flapFall` > `interPause`

### Audio

At launch, `SoundManager` loads 6 click variants as PCM, mixes them into a 3-second `AVAudioPCMBuffer` with acceleration/deceleration timing curves, and plays via `AVAudioEngine`. One `play()` per transition, one `stop()` when tiles finish.

### Files

| File | Role |
|---|---|
| `DrumCoordinator.swift` | Display-link animation engine with per-tile state machines |
| `BoardView.swift` | Canvas renderer - draws all 132 tiles imperatively |
| `FlapTileView.swift` | Character set, gear shape path, jitter constants |
| `BoardViewModel.swift` | Quote management, text wrapping, grid layout |
| `ScreensaverView.swift` | Entry view, remote control handling |
| `SoundManager.swift` | Pre-mixed rolling audio via AVAudioEngine + click pool |
| `QuoteManager.swift` | 25-quote rotation with history navigation |
| `PerformanceMonitor.swift` | Real-time FPS/CPU/memory tracking, phase-aware benchmarking |
| `BenchmarkRunner.swift` | Automated 4-phase stress test orchestrator |
| `BenchmarkView.swift` | Benchmark mode UI with results overlay |

## Performance

Measured on Apple TV 4K simulator (Xcode 16.1, Debug):

| Scenario | Avg FPS | Min FPS | Dropped Frames |
|---|---|---|---|
| Sustained (idle between quotes) | 59.3 | 53.9 | 21 |
| Rapid transitions (every 3s) | 56.9 | 50.0 | 94 |
| Worst-case burst (all 132 tiles) | 55.3 | 44.5 | 74 |

Peak CPU: 40.6% | Peak memory: 59 MB

## Controls

| Input | Action |
|---|---|
| Right arrow / Select | Next quote |
| Left arrow | Previous quote |

Quotes auto-advance every 45 seconds.

## License

MIT - see [LICENSE](LICENSE).
