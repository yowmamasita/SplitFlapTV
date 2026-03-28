# Performance Benchmarks - 2026-03-27

Simulator: Apple TV 4K (tvOS Simulator, Xcode 16.1, Debug build)
Thermal: nominal

## Optimization Progression

### Overall Metrics

| Metric | Original | +Audio Fix | +Coordinator | +Render Opts | **Improvement** |
|---|---|---|---|---|---|
| Avg FPS | 27.8 | 44.1 | 53.7 | **57.1** | **+105%** |
| Min FPS | 0.5 | 2.1 | 17.3 | **18.0** | **+3500%** |
| P5 FPS | 1.1 | 3.5 | 27.9 | **45.1** | **+4000%** |
| P95 Frame | 195.2ms | 52.1ms | 34.3ms | **16.7ms** | **-91%** |
| P99 Frame | 551.6ms | 156.3ms | 50.5ms | **37.4ms** | **-93%** |
| Drops | 3,228 | 1,429 | 522 | **238** | **-93%** |
| Peak CPU | 99.2% | 97.1% | 53.7% | **72.2%** | **-27%** |
| Peak Mem | 87.2MB | 84.7MB | 84.2MB | **71.0MB** | **-19%** |

### Per-Phase FPS (Avg)

| Phase | Original | +Audio | +Coordinator | +Render Opts |
|---|---|---|---|---|
| Warmup | 34.8 | 52.6 | 57.3 | **58.5** |
| Rapid Transitions | 11.2 | 41.2 | 54.0 | **57.9** |
| Worst-Case Burst | 4.2 | 24.3 | 44.8 | **51.1** |
| Sustained | 49.1 | 54.2 | 57.3 | **59.1** |

### Frame Time Distribution (Latest)

| Bucket | Count | % |
|---|---|---|
| 8–16.67ms (60fps) | 4,449 | **95.6%** |
| 16.67–20ms | 1 | 0.0% |
| 20–33ms | 36 | 0.8% |
| 33–50ms | 160 | 3.4% |
| >50ms | 10 | **0.2%** |

## Optimizations Applied

1. **Single audio play** - 1 click per transition instead of 132 AVAudioPlayer.play() calls
2. **DrumCoordinator** - single CADisplayLink drives all tiles; zero Task.sleep, zero withAnimation
3. **O(1) character lookup** - dictionary instead of linear scan (19x compute speedup)
4. **Per-tile @Observable TileDisplayState** - per-tile view invalidation instead of all-132
5. **Row-level .drawingGroup()** - 6 Metal render targets instead of 132
6. **Mask elimination** - .frame(alignment:) + .clipped() replaces 396 offscreen mask passes
7. **Conditional flap rendering** - rotation3DEffect only in view tree when flap is visible

## Compute Benchmarks (XCTest)

| Test | Avg (s) | Iterations |
|---|---|---|
| wrapShortText | 0.004 | 1,000/iter |
| wrapMediumText | 0.011 | 1,000/iter |
| wrapLongText | 0.016 | 1,000/iter |
| gridGeneration | 0.022 | 2,000/iter |
| characterIndexDictionary | 0.019 | 200,000/iter |
| drumStepCalculation | 0.049 | 100,000/iter |
| tileJitterBatchCreation | 0.111 | 66,000/iter |
| gearShapePathComputation | 0.058 | 36,000/iter |
| quoteManagerFullCycle | 0.001 | 1,000/iter |
| quoteManagerWithNavigation | 0.001 | 2,000/iter |
