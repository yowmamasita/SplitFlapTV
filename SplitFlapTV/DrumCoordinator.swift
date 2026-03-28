import SwiftUI
import QuartzCore

/// Per-tile display state. Each instance is @Observable so SwiftUI
/// only invalidates the specific FlapTileView whose state changed.
@Observable @MainActor
final class TileDisplayState {
    var topChar: Character = " "
    var bottomChar: Character = " "
    var revealChar: Character = " "
    var flapAngle: Double = 0
    var flapVisible: Bool = false
    var gearAngle: Double = 0
}

/// Centralized animation coordinator that drives all 132 split-flap tiles
/// through a single CADisplayLink loop. Each tile has its own @Observable
/// TileDisplayState, giving SwiftUI per-tile invalidation granularity.
@Observable @MainActor
final class DrumCoordinator {
    let rows: Int
    let columns: Int

    /// Per-tile display state - never reassigned, only mutated in place.
    let tileStates: [TileDisplayState]

    @ObservationIgnored private var tiles: [TileAnim]
    @ObservationIgnored private var jitters: [TileJitter]
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var animStartTime: CFTimeInterval = 0
    @ObservationIgnored private let soundTileIdx: Int
    @ObservationIgnored private var rollingActive = false

    private static let charset = FlapTileView.characterSet
    private static let charIdx = FlapTileView.characterIndex
    private static let gearStep = 360.0 / Double(FlapTileView.characterSet.count)

    // MARK: - Internal types

    private struct TileAnim {
        var charIndex: Int = 0
        var phase: Phase = .idle
        var phaseStart: Double = 0

        var steps: [Step] = []
        var stepIdx: Int = 0

        var motorDur: Double = 0
        var holdDur: Double = 0
        var fallDur: Double = 0
        var pauseDur: Double = 0

        var gearFrom: Double = 0

        var snapToIndex: Int? = nil
        var snapGearAngle: Double = 0

        var initialGearAngle: Double = 0
        var totalGearDelta: Double = 0
    }

    private struct Step {
        let charIndex: Int
        let character: Character
        let isFinal: Bool
    }

    private enum Phase {
        case idle
        case cascadeWait
        case motor
        case hold
        case flapFall
        case interPause
    }

    // MARK: - Init

    init(rows: Int, columns: Int) {
        self.rows = rows
        self.columns = columns
        let n = rows * columns

        tileStates = (0..<n).map { _ in TileDisplayState() }
        jitters = (0..<n).map { _ in TileJitter() }
        tiles = (0..<n).map { _ in TileAnim() }
        soundTileIdx = n - 1
    }

    // MARK: - Transition

    func transition(to grid: [[Character]]) {
        stopLink()

        // Snap any mid-animation tiles to their final target.
        // Guarded writes avoid unnecessary @Observable notifications.
        for i in 0..<tiles.count where tiles[i].phase != .idle {
            let s = tileStates[i]
            if let last = tiles[i].steps.last {
                let ch = last.character
                let ga = tiles[i].initialGearAngle + tiles[i].totalGearDelta
                if s.topChar != ch { s.topChar = ch }
                if s.bottomChar != ch { s.bottomChar = ch }
                if s.revealChar != ch { s.revealChar = ch }
                tiles[i].charIndex = last.charIndex
                if s.gearAngle != ga { s.gearAngle = ga }
            }
            if s.flapVisible { s.flapVisible = false }
            if s.flapAngle != 0 { s.flapAngle = 0 }
            tiles[i].phase = .idle
        }

        var anyActive = false

        for row in 0..<rows {
            for col in 0..<columns {
                let i = row * columns + col
                let target = grid[row][col]

                guard target != tileStates[i].topChar else {
                    tiles[i].steps = []
                    continue
                }

                guard let targetIdx = Self.charIdx[target] else {
                    snapTile(i, char: " ", index: 0)
                    continue
                }

                let curIdx = tiles[i].charIndex
                let total = targetIdx >= curIdx
                    ? targetIdx - curIdx
                    : Self.charset.count - curIdx + targetIdx

                guard total > 0 else { continue }

                buildPlan(i, from: curIdx, total: total)
                tiles[i].initialGearAngle = tileStates[i].gearAngle
                tiles[i].totalGearDelta = Double(total) * Self.gearStep
                tiles[i].stepIdx = 0
                tiles[i].phase = .cascadeWait
                anyActive = true
            }
        }

        guard anyActive else {
            if rollingActive {
                SoundManager.shared.stopRolling()
                rollingActive = false
            }
            return
        }
        animStartTime = CACurrentMediaTime()
        if !rollingActive {
            SoundManager.shared.startRolling()
            rollingActive = true
        }
        startLink()
    }

    private func buildPlan(_ i: Int, from curIdx: Int, total: Int) {
        var steps: [Step] = []
        let maxVisible = 5

        if total > maxVisible {
            var idx = curIdx
            for _ in 0..<2 {
                idx = (idx + 1) % Self.charset.count
                steps.append(Step(charIndex: idx, character: Self.charset[idx], isFinal: false))
            }
            let skipCount = total - maxVisible
            let snapIdx = (curIdx + 2 + skipCount) % Self.charset.count
            tiles[i].snapToIndex = snapIdx
            tiles[i].snapGearAngle = tileStates[i].gearAngle + Double(2 + skipCount) * Self.gearStep

            idx = snapIdx
            for s in 0..<3 {
                idx = (idx + 1) % Self.charset.count
                steps.append(Step(charIndex: idx, character: Self.charset[idx], isFinal: s == 2))
            }
        } else {
            tiles[i].snapToIndex = nil
            var idx = curIdx
            for s in 0..<total {
                idx = (idx + 1) % Self.charset.count
                steps.append(Step(charIndex: idx, character: Self.charset[idx], isFinal: s == total - 1))
            }
        }

        tiles[i].steps = steps
    }

    private func snapTile(_ i: Int, char: Character, index: Int) {
        let s = tileStates[i]
        if s.topChar != char { s.topChar = char }
        if s.bottomChar != char { s.bottomChar = char }
        if s.revealChar != char { s.revealChar = char }
        tiles[i].charIndex = index
        if s.flapVisible { s.flapVisible = false }
        if s.flapAngle != 0 { s.flapAngle = 0 }
        tiles[i].phase = .idle
    }

    // MARK: - Display Link

    nonisolated private func startLink() {
        let link = CADisplayLink(target: LinkProxy(coordinator: self),
                                 selector: #selector(LinkProxy.tick(_:)))
        link.add(to: .main, forMode: .common)
        MainActor.assumeIsolated {
            displayLink = link
        }
    }

    private func stopLink() {
        if displayLink != nil {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    nonisolated func handleTick(_ link: CADisplayLink) {
        MainActor.assumeIsolated {
            tick(link)
        }
    }

    // MARK: - Tick (no array copies - mutates TileDisplayState in place)

    private func tick(_ link: CADisplayLink) {
        let elapsed = link.timestamp - animStartTime

        var anyActive = false

        for i in 0..<tiles.count where tiles[i].phase != .idle {
            anyActive = true
            advance(i, elapsed: elapsed)
        }

        if !anyActive {
            if rollingActive {
                SoundManager.shared.stopRolling()
                rollingActive = false
            }
            stopLink()
        }
    }

    // MARK: - Per-Tile State Machine

    private func advance(_ i: Int, elapsed: Double) {
        let s = tileStates[i]

        switch tiles[i].phase {
        case .cascadeWait:
            let delay = Double(i) * 0.008 + jitters[i].startOffset
            if elapsed >= delay {
                beginStep(i, at: elapsed)
            }

        case .motor:
            let t = min((elapsed - tiles[i].phaseStart) / tiles[i].motorDur, 1.0)
            let newGear = tiles[i].gearFrom + Self.gearStep * (t >= 1.0 ? 1.0 : t)
            if s.gearAngle != newGear { s.gearAngle = newGear }
            if t >= 1.0 {
                tiles[i].phase = .hold
                tiles[i].phaseStart = elapsed
            }

        case .hold:
            if elapsed - tiles[i].phaseStart >= tiles[i].holdDur {
                if !s.flapVisible { s.flapVisible = true }
                if s.flapAngle != 0 { s.flapAngle = 0 }
                tiles[i].phase = .flapFall
                tiles[i].phaseStart = elapsed
            }

        case .flapFall:
            let t = min((elapsed - tiles[i].phaseStart) / tiles[i].fallDur, 1.0)
            let step = tiles[i].steps[tiles[i].stepIdx]

            let eased = step.isFinal ? settleEase(t) : (t * t)
            let newAngle = -90.0 * (t >= 1.0 ? 1.0 : eased)
            if s.flapAngle != newAngle { s.flapAngle = newAngle }

            if t >= 0.5 && s.bottomChar != step.character {
                s.bottomChar = step.character
            }

            if t >= 1.0 {
                commitStep(i, elapsed: elapsed)
            }

        case .interPause:
            if elapsed - tiles[i].phaseStart >= tiles[i].pauseDur {
                tiles[i].stepIdx += 1
                beginStep(i, at: elapsed)
            }

        case .idle:
            break
        }
    }

    private func beginStep(_ i: Int, at time: Double) {
        let step = tiles[i].steps[tiles[i].stepIdx]
        let j = jitters[i]

        let base = step.isFinal ? 0.11 : 0.075
        let stepTime = base * j.motorSpeed

        tiles[i].motorDur = stepTime
        tiles[i].holdDur = stepTime * 0.15 * j.releaseSpeed
        tiles[i].fallDur = stepTime * 0.55
        tiles[i].pauseDur = 0.022 * j.pauseVariation

        if tileStates[i].revealChar != step.character { tileStates[i].revealChar = step.character }
        tiles[i].gearFrom = tileStates[i].gearAngle
        tiles[i].phase = .motor
        tiles[i].phaseStart = time
    }

    private func commitStep(_ i: Int, elapsed: Double) {
        let step = tiles[i].steps[tiles[i].stepIdx]
        let s = tileStates[i]

        if step.isFinal && i == soundTileIdx {
            SoundManager.shared.playClick(
                variant: jitters[i].soundVariant,
                volumeBase: jitters[i].soundVolume,
                pitchBase: jitters[i].soundPitch
            )
        }

        if s.topChar != step.character { s.topChar = step.character }
        tiles[i].charIndex = step.charIndex
        tiles[i].gearFrom = s.gearAngle
        if s.flapVisible { s.flapVisible = false }
        if s.flapAngle != 0 { s.flapAngle = 0 }

        if tiles[i].stepIdx == 1, let snapIdx = tiles[i].snapToIndex {
            let snapChar = Self.charset[snapIdx]
            if s.topChar != snapChar { s.topChar = snapChar }
            if s.bottomChar != snapChar { s.bottomChar = snapChar }
            if s.revealChar != snapChar { s.revealChar = snapChar }
            tiles[i].charIndex = snapIdx
            let snapGA = tiles[i].snapGearAngle
            if s.gearAngle != snapGA { s.gearAngle = snapGA }
            tiles[i].gearFrom = snapGA
        }

        if step.isFinal {
            tiles[i].phase = .idle
        } else {
            tiles[i].phase = .interPause
            tiles[i].phaseStart = elapsed
        }
    }

    // MARK: - Easing

    private func settleEase(_ t: Double) -> Double {
        if t < 0.65 {
            let p = t / 0.65
            return p * p * 1.08
        } else {
            let p = (t - 0.65) / 0.35
            return 1.08 - 0.08 * p
        }
    }
}

// MARK: - Display Link Proxy

private class LinkProxy: NSObject {
    unowned let coordinator: DrumCoordinator

    init(coordinator: DrumCoordinator) {
        self.coordinator = coordinator
    }

    @objc func tick(_ link: CADisplayLink) {
        coordinator.handleTick(link)
    }
}
