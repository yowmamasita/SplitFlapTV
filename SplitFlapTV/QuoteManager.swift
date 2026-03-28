import Foundation

struct QuoteManager {
    private let quotes: [String] = [
        "The only way to do great work is to love what you do",
        "Be the change you wish to see in the world",
        "Stay hungry stay foolish",
        "In the middle of difficulty lies opportunity",
        "Everything you can imagine is real",
        "Simplicity is the ultimate sophistication",
        "Well done is better than well said",
        "The future belongs to those who believe in the beauty of their dreams",
        "It is during our darkest moments that we must focus to see the light",
        "What we think we become",
        "Creativity is intelligence having fun",
        "Do what you can with what you have where you are",
        "Life is what happens when you are busy making other plans",
        "The purpose of our lives is to be happy",
        "Not all those who wander are lost",
        "Turn your wounds into wisdom",
        "The only impossible journey is the one you never begin",
        "Act as if what you do makes a difference it does",
        "Believe you can and you are halfway there",
        "Every moment is a fresh beginning",
        "Nothing is impossible the word itself says I am possible",
        "The best way to predict the future is to create it",
        "What you do today can improve all your tomorrows",
        "Dream big and dare to fail",
        "It always seems impossible until it is done",
    ]

    private var usedIndices: Set<Int> = []
    private var history: [Int] = []
    private var historyPosition: Int = -1

    mutating func next() -> String {
        guard !quotes.isEmpty else { return "" }

        // Discard any forward history if we navigated back then go forward
        if historyPosition < history.count - 1 {
            history.removeSubrange((historyPosition + 1)...)
        }

        if usedIndices.count >= quotes.count {
            // Keep the current quote marked as used so we don't repeat it
            let current = history.last
            usedIndices.removeAll()
            if let current { usedIndices.insert(current) }
        }

        var index: Int
        repeat {
            index = Int.random(in: 0..<quotes.count)
        } while usedIndices.contains(index)

        usedIndices.insert(index)
        history.append(index)
        historyPosition = history.count - 1
        return quotes[index]
    }

    mutating func previous() -> String? {
        guard historyPosition > 0 else { return nil }
        historyPosition -= 1
        return quotes[history[historyPosition]]
    }
}
