import XCTest
@testable import SplitFlapTV

/// XCTest performance benchmarks for pure computation paths.
/// Run via: xcodebuild test -scheme SplitFlapTVBenchmarks -destination 'platform=tvOS Simulator,name=Apple TV'
@MainActor
final class ComputeBenchmarks: XCTestCase {

    // MARK: - Text Wrapping

    func testWrapShortText() {
        let vm = BoardViewModel()
        measure {
            for _ in 0..<1000 {
                _ = vm.wrapText("DREAM BIG", maxWidth: 22)
            }
        }
    }

    func testWrapMediumText() {
        let vm = BoardViewModel()
        let text = "THE ONLY WAY TO DO GREAT WORK IS TO LOVE WHAT YOU DO"
        measure {
            for _ in 0..<1000 {
                _ = vm.wrapText(text, maxWidth: 22)
            }
        }
    }

    func testWrapLongText() {
        let vm = BoardViewModel()
        let text = "THE FUTURE BELONGS TO THOSE WHO BELIEVE IN THE BEAUTY OF THEIR DREAMS AND PURSUE THEM WITH UNWAVERING DETERMINATION EACH AND EVERY DAY"
        measure {
            for _ in 0..<1000 {
                _ = vm.wrapText(text, maxWidth: 22)
            }
        }
    }

    // MARK: - Grid Generation

    func testGridGeneration() {
        let vm = BoardViewModel()
        let quotes = [
            "DREAM BIG",
            "THE ONLY WAY TO DO GREAT WORK IS TO LOVE WHAT YOU DO",
            "EVERYTHING YOU CAN IMAGINE IS REAL",
            "BE THE CHANGE YOU WISH TO SEE IN THE WORLD",
        ]
        measure {
            for _ in 0..<500 {
                for quote in quotes {
                    vm.showQuote(quote)
                }
            }
        }
    }

    // MARK: - Character Set Lookup

    func testCharacterIndexDictionary() {
        let index = FlapTileView.characterIndex
        let targets: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ~!@#")
        measure {
            for _ in 0..<5000 {
                for ch in targets {
                    _ = index[ch]
                }
            }
        }
    }

    // MARK: - Drum Step Calculation

    func testDrumStepCalculation() {
        let count = FlapTileView.characterSet.count
        measure {
            var total = 0
            for _ in 0..<100_000 {
                let current = Int.random(in: 0..<count)
                let target = Int.random(in: 0..<count)
                if target >= current {
                    total &+= target - current
                } else {
                    total &+= count - current + target
                }
            }
            _ = total
        }
    }

    // MARK: - Tile Jitter Creation

    func testTileJitterBatchCreation() {
        measure {
            for _ in 0..<500 {
                var jitters: [TileJitter] = []
                jitters.reserveCapacity(132)
                for _ in 0..<132 {
                    jitters.append(TileJitter())
                }
            }
        }
    }

    // MARK: - Gear Shape Path Computation

    func testGearShapePathComputation() {
        let rect = CGRect(x: 0, y: 0, width: 20, height: 13)
        measure {
            for angle in stride(from: 0.0, to: 3600.0, by: 0.1) {
                let shape = SideGearShape(angle: angle, toothCount: 6)
                _ = shape.path(in: rect)
            }
        }
    }

    // MARK: - Quote Manager

    func testQuoteManagerFullCycle() {
        measure {
            var qm = QuoteManager()
            for _ in 0..<1000 {
                _ = qm.next()
            }
        }
    }

    func testQuoteManagerWithNavigation() {
        measure {
            var qm = QuoteManager()
            for _ in 0..<500 {
                _ = qm.next()
                _ = qm.next()
                _ = qm.previous()
                _ = qm.next()
            }
        }
    }
}
