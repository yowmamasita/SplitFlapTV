import SwiftUI

// MARK: - Gear Shape (Side Profile) - used by Canvas renderer

/// Side-profile gear - shows teeth edge-on as on a real split-flap display.
struct SideGearShape: Shape {
    var angle: Double
    let toothCount: Int

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let cx = rect.midX
        let cy = rect.midY
        let halfW = rect.width / 2
        let bodyH = rect.height * 0.28
        let toothH = (rect.height - bodyH) / 2
        let hb = bodyH / 2
        let rad = angle * .pi / 180

        path.addRect(CGRect(x: rect.minX, y: cy - hb,
                            width: rect.width, height: bodyH))

        for i in 0..<toothCount {
            let theta = rad + Double(i) * (2.0 * .pi / Double(toothCount))
            let s = CGFloat(sin(theta))
            let c = CGFloat(cos(theta))
            let x = cx + halfW * 0.92 * s
            let fore = abs(c)
            guard fore > 0.12 else { continue }

            let tw = bodyH * 0.55 * fore
            let th = toothH * fore

            if c > 0 {
                path.addRect(CGRect(x: x - tw / 2, y: cy - hb - th,
                                    width: tw, height: th))
            } else {
                path.addRect(CGRect(x: x - tw / 2, y: cy + hb,
                                    width: tw, height: th))
            }
        }
        return path
    }
}

// MARK: - Per-module mechanical jitter

struct TileJitter {
    let motorSpeed: Double
    let pauseVariation: Double
    let startOffset: Double
    let releaseSpeed: Double
    let soundVolume: Float
    let soundPitch: Float
    let soundVariant: Int

    init() {
        motorSpeed = Double.random(in: 0.88...1.12)
        pauseVariation = Double.random(in: 0.70...1.30)
        startOffset = Double.random(in: 0...0.008)
        releaseSpeed = Double.random(in: 0.85...1.15)
        soundVolume = Float.random(in: 0.60...0.90)
        soundPitch = Float.random(in: 0.90...1.10)
        soundVariant = Int.random(in: 0..<SoundManager.soundFiles.count)
    }
}

// MARK: - Flap Tile Constants

/// Static character data used by DrumCoordinator and compute benchmarks.
enum FlapTileView {
    static let characterSet: [Character] = Array(" !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~")

    static let characterIndex: [Character: Int] = {
        var map = [Character: Int](minimumCapacity: characterSet.count)
        for (i, ch) in characterSet.enumerated() { map[ch] = i }
        return map
    }()
}
