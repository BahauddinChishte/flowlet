import Foundation

public struct Quote: Codable, Hashable, Identifiable {
    public var text: String
    public var author: String
    public var id: String { text + "|" + author }
    public init(text: String, author: String = "") { self.text = text; self.author = author }
}

public enum QuoteLibrary {
    /// Real, attributed lines only. No apocryphal quotes.
    public static let builtIn: [Quote] = [
        Quote(text: "To be everywhere is to be nowhere.", author: "Seneca"),
        Quote(text: "It is not that we have a short time to live, but that we waste a lot of it.", author: "Seneca"),
        Quote(text: "While we are postponing, life speeds by.", author: "Seneca"),
        Quote(text: "We suffer more often in imagination than in reality.", author: "Seneca"),
        Quote(text: "Putting things off is the biggest waste of life.", author: "Seneca"),
        Quote(text: "Waste no more time arguing about what a good man should be. Be one.", author: "Marcus Aurelius"),
        Quote(text: "How much time he gains who does not look to see what his neighbor says or does or thinks.", author: "Marcus Aurelius"),
        Quote(text: "What stands in the way becomes the way.", author: "Marcus Aurelius"),
        Quote(text: "First say to yourself what you would be; and then do what you have to do.", author: "Epictetus"),
        Quote(text: "Focusing is about saying no.", author: "Steve Jobs"),
        Quote(text: "How we spend our days is, of course, how we spend our lives.", author: "Annie Dillard"),
        Quote(text: "Knowledge and productivity are like compound interest.", author: "Richard Hamming"),
        Quote(text: "If information was the answer, then we'd all be billionaires with perfect abs.", author: "Derek Sivers"),
        Quote(text: "Make something people want.", author: "Paul Graham"),
        Quote(text: "Lost time is never found again.", author: "Benjamin Franklin"),
    ]

    /// Picks a quote, avoiding `avoiding` when there is any other choice.
    public static func pick(from pool: [Quote], avoiding: Quote?, randomIndex: (Int) -> Int) -> Quote? {
        guard !pool.isEmpty else { return nil }
        let candidates = pool.count > 1 ? pool.filter { $0.id != avoiding?.id } : pool
        guard !candidates.isEmpty else { return pool[0] }
        let i = randomIndex(candidates.count)
        return candidates[min(max(i, 0), candidates.count - 1)]
    }
}
