import SwiftUI
import Observation

@Observable @MainActor
class BoardViewModel {
    static let rows = 6
    static let columns = 22

    var grid: [[Character]]

    @ObservationIgnored private var quoteManager = QuoteManager()
    @ObservationIgnored private var timerTask: Task<Void, Never>?

    /// Direct callback to DrumCoordinator - bypasses SwiftUI onChange which can miss rapid updates.
    var onGridChange: (([[Character]]) -> Void)?

    init() {
        grid = Array(
            repeating: Array(repeating: Character(" "), count: Self.columns),
            count: Self.rows
        )
    }

    func start() async {
        try? await Task.sleep(for: .seconds(1.5))
        showNextQuote()
        restartTimer()
    }

    func skipToNext() {
        showNextQuote()
        restartTimer()
    }

    func skipToPrevious() {
        guard let quote = quoteManager.previous() else { return }
        showQuote(quote)
        restartTimer()
    }

    private func restartTimer() {
        timerTask?.cancel()
        timerTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(45))
                guard !Task.isCancelled else { break }
                showNextQuote()
            }
        }
    }

    private func showNextQuote() {
        let quote = quoteManager.next()
        showQuote(quote)
    }

    /// Fill the entire grid with a single character (for benchmark worst-case tests).
    func setBenchmarkGrid(_ fill: Character) {
        grid = Array(
            repeating: Array(repeating: fill, count: Self.columns),
            count: Self.rows
        )
        onGridChange?(grid)
    }

    func showQuote(_ quote: String) {
        let lines = wrapText(quote.uppercased(), maxWidth: Self.columns)

        var newGrid = Array(
            repeating: Array(repeating: Character(" "), count: Self.columns),
            count: Self.rows
        )

        let startRow = max(0, (Self.rows - lines.count) / 2)

        for (i, line) in lines.enumerated() {
            let row = startRow + i
            guard row < Self.rows else { break }

            let padding = max(0, (Self.columns - line.count) / 2)
            for (j, char) in line.enumerated() {
                let col = padding + j
                guard col < Self.columns else { break }
                newGrid[row][col] = char
            }
        }

        grid = newGrid
        onGridChange?(newGrid)
    }

    func wrapText(_ text: String, maxWidth: Int) -> [[Character]] {
        let words = text.split(separator: " ").map(String.init)
        var lines: [[Character]] = []
        var currentLine: [Character] = []

        for word in words {
            let wordChars = Array(word)

            if currentLine.isEmpty {
                currentLine = wordChars
            } else if currentLine.count + 1 + wordChars.count <= maxWidth {
                currentLine.append(" ")
                currentLine.append(contentsOf: wordChars)
            } else {
                lines.append(currentLine)
                currentLine = wordChars
            }
        }

        if !currentLine.isEmpty {
            lines.append(currentLine)
        }

        return lines
    }
}
