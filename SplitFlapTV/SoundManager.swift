import AVFoundation

/// Manages split-flap audio:
/// - Pre-mixed rolling sound via AVAudioEngine (one play/stop per transition)
/// - Single click via AVAudioPlayer pool (final backstop impact)
@MainActor
class SoundManager {
    static let shared = SoundManager()

    static let soundFiles = [
        "vintage_mechanical_v1",
        "vintage_mechanical_v2",
        "vintage_mechanical_v3",
        "metal_premium_v1",
        "metal_premium_v2",
        "metal_premium_v3",
    ]

    /// Single-click pool for the final settle sound.
    private var pools: [[AVAudioPlayer]] = []
    private var poolIndices: [Int] = []
    private let poolSize = 2

    /// Rolling sound via AVAudioEngine (plays PCM buffer directly, no file I/O).
    private var engine: AVAudioEngine?
    private var rollNode: AVAudioPlayerNode?
    private var rollBuffer: AVAudioPCMBuffer?

    private init() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: .mixWithOthers)
            try session.setActive(true)
        } catch {
            NSLog("SoundManager: audio session failed: %@", "\(error)")
        }

        var totalLoaded = 0
        for name in Self.soundFiles {
            var players: [AVAudioPlayer] = []
            guard let url = Bundle.main.url(forResource: name, withExtension: "m4a") else {
                NSLog("SoundManager: missing %@.m4a", name)
                pools.append([])
                poolIndices.append(0)
                continue
            }
            for _ in 0..<poolSize {
                do {
                    let player = try AVAudioPlayer(contentsOf: url)
                    player.enableRate = true
                    player.prepareToPlay()
                    players.append(player)
                    totalLoaded += 1
                } catch {
                    NSLog("SoundManager: player init failed for %@: %@", name, "\(error)")
                }
            }
            pools.append(players)
            poolIndices.append(0)
        }
        NSLog("SoundManager: loaded %d/%d players across %d variants", totalLoaded, Self.soundFiles.count * poolSize, Self.soundFiles.count)

        prepareRollingSound()
    }

    // MARK: - Rolling sound (pre-mixed via AVAudioEngine)

    /// Build a ~3s PCM buffer with accel/decel motor curves, then set up
    /// AVAudioEngine to play it directly from memory.
    private func prepareRollingSound() {
        // Load all click variants as PCM
        var clickBuffers: [AVAudioPCMBuffer] = []
        var format: AVAudioFormat?

        for name in Self.soundFiles {
            guard let url = Bundle.main.url(forResource: name, withExtension: "m4a"),
                  let file = try? AVAudioFile(forReading: url) else { continue }
            if format == nil { format = file.processingFormat }
            let count = AVAudioFrameCount(file.length)
            guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count) else { continue }
            do { try file.read(into: buf) } catch { continue }
            clickBuffers.append(buf)
        }

        guard !clickBuffers.isEmpty, let fmt = format else {
            NSLog("SoundManager: could not load click buffers for rolling sound")
            return
        }

        NSLog("SoundManager: loaded %d click buffers (sr=%.0f, ch=%d)", clickBuffers.count, fmt.sampleRate, fmt.channelCount)

        let sampleRate = fmt.sampleRate
        let rollDuration: Double = 3.0
        let accelEnd: Double = 0.4
        let decelStart: Double = 2.5
        let minInterval: Double = 0.06
        let maxInterval: Double = 0.25
        let totalFrames = AVAudioFrameCount(rollDuration * sampleRate)

        guard let rollBuf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: totalFrames) else {
            NSLog("SoundManager: could not allocate roll buffer")
            return
        }
        rollBuf.frameLength = totalFrames

        // Zero-fill
        for ch in 0..<Int(fmt.channelCount) {
            guard let ptr = rollBuf.floatChannelData?[ch] else { continue }
            memset(ptr, 0, Int(totalFrames) * MemoryLayout<Float>.size)
        }

        // Place clicks with accel/decel timing curve
        var clickCount = 0
        var time: Double = 0.01
        while time < rollDuration - 0.03 {
            let factor: Double
            if time < accelEnd {
                let p = 1.0 - time / accelEnd
                factor = p * p
            } else if time > decelStart {
                let p = (time - decelStart) / (rollDuration - decelStart)
                factor = p * p
            } else {
                factor = 0.0
            }

            let interval = minInterval + (maxInterval - minInterval) * factor
            let volume = Float(0.15 + 0.40 * (1.0 - factor))

            let startFrame = Int(time * sampleRate)
            guard let click = clickBuffers.randomElement() else { break }
            let framesToCopy = min(Int(click.frameLength), Int(totalFrames) - startFrame)
            guard framesToCopy > 0 else { break }

            for ch in 0..<Int(fmt.channelCount) {
                guard let src = click.floatChannelData?[ch],
                      let dst = rollBuf.floatChannelData?[ch] else { continue }
                for i in 0..<framesToCopy {
                    dst[startFrame + i] += src[i] * volume
                }
            }

            clickCount += 1
            time += interval + Double.random(in: -0.01...0.01)
        }

        // Set up AVAudioEngine to play the buffer directly
        let eng = AVAudioEngine()
        let node = AVAudioPlayerNode()
        eng.attach(node)
        eng.connect(node, to: eng.mainMixerNode, format: fmt)

        do {
            try eng.start()
            engine = eng
            rollNode = node
            rollBuffer = rollBuf
            NSLog("SoundManager: rolling sound ready (%.1fs, %d clicks)", rollDuration, clickCount)
        } catch {
            NSLog("SoundManager: engine start failed: %@", "\(error)")
        }
    }

    /// Start playing the rolling mechanical sound. Call once per transition.
    func startRolling() {
        guard let node = rollNode, let buffer = rollBuffer else {
            NSLog("SoundManager: startRolling - no engine/buffer available")
            return
        }
        node.stop()
        node.scheduleBuffer(buffer, at: nil)
        node.play()
    }

    /// Stop the rolling sound (cuts it wherever the transition ended).
    func stopRolling() {
        rollNode?.stop()
    }

    // MARK: - Single click (final settle)

    /// Play a backstop impact click using the given sound variant.
    func playClick(variant: Int, volumeBase: Float = 0.5, pitchBase: Float = 1.0) {
        let idx = variant % pools.count
        let pool = pools[idx]
        guard !pool.isEmpty else { return }

        let pi = poolIndices[idx]
        poolIndices[idx] = (pi + 1) % pool.count

        let player = pool[pi]
        player.currentTime = 0
        player.volume = volumeBase * Float.random(in: 0.85...1.15)
        player.rate = pitchBase * Float.random(in: 0.97...1.03)
        player.play()
    }
}
