import SwiftUI

struct BoardView: View {
    let coordinator: DrumCoordinator
    let rows: Int
    let columns: Int

    private let spacing: CGFloat = 5

    var body: some View {
        GeometryReader { geometry in
            let tileSize = calculateTileSize(in: geometry.size)
            let boardWidth = CGFloat(columns) * tileSize.width + CGFloat(columns - 1) * spacing
            let boardHeight = CGFloat(rows) * tileSize.height + CGFloat(rows - 1) * spacing

            BoardCanvas(
                coordinator: coordinator,
                rows: rows, columns: columns,
                tileSize: tileSize, spacing: spacing
            )
            .frame(width: boardWidth, height: boardHeight)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
    }

    private func calculateTileSize(in size: CGSize) -> CGSize {
        let aspectRatio: CGFloat = 1.35
        let maxTileWidth = (size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let maxTileHeight = (size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)
        if maxTileWidth * aspectRatio <= maxTileHeight {
            return CGSize(width: maxTileWidth, height: maxTileWidth * aspectRatio)
        } else {
            return CGSize(width: maxTileHeight / aspectRatio, height: maxTileHeight)
        }
    }
}

// MARK: - Single Board Canvas

/// Draws ALL 132 tiles in one Canvas - one draw call, one render pass,
/// zero SwiftUI view diffing. Minimal clipping and flat fills for speed.
private struct BoardCanvas: View {
    let coordinator: DrumCoordinator
    let rows: Int
    let columns: Int
    let tileSize: CGSize
    let spacing: CGFloat

    // OLED-friendly flat colors (no gradients for speed)
    private let tileBotColor = Color(red: 0.08, green: 0.08, blue: 0.09)
    private let tileTopColor = Color(red: 0.11, green: 0.11, blue: 0.12)
    private let flapColor = Color(red: 0.12, green: 0.12, blue: 0.13)
    private let charColor = Color(red: 0.88, green: 0.88, blue: 0.85)
    private let seamColor = Color.black.opacity(0.6)
    private let gearFill = Color(white: 0.18)
    private let gearRecess = Color(white: 0.02)
    private let gearAxle = Color(white: 0.06)
    private let flapEdge = Color(white: 0.16)

    private var halfH: CGFloat { tileSize.height / 2 }
    private var gearDiam: CGFloat { tileSize.height * 0.10 }

    private struct Snap {
        let top: Character; let bot: Character; let rev: Character
        let angle: Double; let visible: Bool; let gear: Double
    }

    var body: some View {
        // Snapshot ALL tile states - registers @Observable dependencies
        let n = rows * columns
        let tiles: [Snap] = (0..<n).map { i in
            let s = coordinator.tileStates[i]
            return Snap(top: s.topChar, bot: s.bottomChar, rev: s.revealChar,
                        angle: s.flapAngle, visible: s.flapVisible, gear: s.gearAngle)
        }

        let font = Font.system(size: tileSize.height * 0.55, weight: .heavy, design: .monospaced)

        Canvas { context, size in
            // Pre-resolve unique characters
            var charSet = Set<Character>()
            for t in tiles { charSet.insert(t.top); charSet.insert(t.bot); charSet.insert(t.rev) }
            var rt: [Character: GraphicsContext.ResolvedText] = [:]
            for ch in charSet {
                rt[ch] = context.resolve(Text(String(ch)).font(font).foregroundStyle(charColor))
            }

            let midY = halfH

            for row in 0..<rows {
                for col in 0..<columns {
                    let i = row * columns + col
                    let tile = tiles[i]
                    let x = CGFloat(col) * (tileSize.width + spacing)
                    let y = CGFloat(row) * (tileSize.height + spacing)
                    let rect = CGRect(x: x, y: y, width: tileSize.width, height: tileSize.height)
                    let tileMidY = y + midY

                    // Tile clip
                    var tc = context
                    tc.clip(to: Path(CGRect(x: rect.minX + 2, y: rect.minY + 2,
                                            width: rect.width - 4, height: rect.height - 4)))

                    // Bottom half (flat fill)
                    let botRect = CGRect(x: rect.minX, y: tileMidY, width: tileSize.width, height: halfH)
                    tc.fill(Path(botRect), with: .color(tileBotColor))
                    if let r = rt[tile.bot] { tc.draw(r, at: CGPoint(x: rect.midX, y: tileMidY)) }

                    // Top half (flat fill)
                    let topRect = CGRect(x: rect.minX, y: rect.minY, width: tileSize.width, height: midY)
                    let topCh = tile.visible ? tile.rev : tile.top
                    var uc = tc
                    uc.clip(to: Path(topRect))
                    uc.fill(Path(topRect), with: .color(tileTopColor))
                    if let r = rt[topCh] { uc.draw(r, at: CGPoint(x: rect.midX, y: tileMidY)) }

                    // Flap
                    if tile.visible {
                        let progress = abs(tile.angle) / 90.0
                        let scaleY = CGFloat(cos(progress * .pi / 2))
                        if scaleY > 0.01 {
                            let flapH = midY * scaleY
                            let flapRect = CGRect(x: rect.minX, y: tileMidY - flapH,
                                                  width: tileSize.width, height: flapH)

                            // Shadow
                            tc.fill(Path(CGRect(x: rect.minX, y: tileMidY,
                                                width: tileSize.width, height: 2)),
                                    with: .color(.black.opacity(0.25)))

                            // Flap body + char
                            var fc = tc
                            fc.clip(to: Path(flapRect))
                            fc.fill(Path(flapRect), with: .color(flapColor))
                            var ftc = fc
                            ftc.translateBy(x: 0, y: tileMidY)
                            ftc.scaleBy(x: 1, y: scaleY)
                            ftc.translateBy(x: 0, y: -tileMidY)
                            if let r = rt[tile.top] { ftc.draw(r, at: CGPoint(x: rect.midX, y: tileMidY)) }

                            // Edge line
                            tc.fill(Path(CGRect(x: rect.minX + 2, y: tileMidY - 1,
                                                width: tileSize.width - 4, height: 1.5)),
                                    with: .color(flapEdge))
                        }
                    }

                    // Seam
                    tc.fill(Path(CGRect(x: rect.minX, y: tileMidY - 1,
                                        width: tileSize.width, height: 2)),
                            with: .color(seamColor))

                    // Gears (outside tile clip)
                    let gH = gearDiam * 0.65
                    drawGear(in: &context, cx: rect.minX + gearDiam * 0.32, cy: tileMidY, gH: gH, angle: tile.gear)
                    drawGear(in: &context, cx: rect.maxX - gearDiam * 0.32, cy: tileMidY, gH: gH, angle: tile.gear)
                }
            }
        }
    }

    private func drawGear(in context: inout GraphicsContext,
                          cx: CGFloat, cy: CGFloat, gH: CGFloat, angle: Double) {
        let rr = CGRect(x: cx - gearDiam * 0.54, y: cy - gH * 0.575,
                        width: gearDiam * 1.08, height: gH * 1.15)
        context.fill(RoundedRectangle(cornerRadius: 1).path(in: rr), with: .color(gearRecess))

        let gr = CGRect(x: cx - gearDiam / 2, y: cy - gH / 2, width: gearDiam, height: gH)
        context.fill(SideGearShape(angle: angle, toothCount: 6).path(in: gr), with: .color(gearFill))

        let a = gH * 0.18
        context.fill(Circle().path(in: CGRect(x: cx - a / 2, y: cy - a / 2, width: a, height: a)),
                     with: .color(gearAxle))
    }
}
