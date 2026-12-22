import Foundation

struct Key: Codable, Equatable {
    var title: String
    var active = false
}

struct Strip: Codable, Equatable, Identifiable {
    var id: Int
    var name: String
    var running = false
    var level: Double?
    var low = 0.0
    var high = 1.0
    var keys: [Key]

    static func demo(_ index: Int) -> Strip {
        let names = ["Face", "Contre", "Wash", "Beam", "Spot", "Latéral", "LED", "Fond", "Public", "Brouillard", "Sol", "Pont", "Ambre", "Bleu", "Effets"]
        let value = Double((index * 37 + 65) % 101) / 100
        return Strip(id: index, name: names[index % names.count], running: value > 0.4, level: value,
                     keys: [Key(title: "Go"), Key(title: "Go−"), Key(title: "Off")])
    }
}

struct Bank: Equatable {
    var page = 0
    var first = 0
    var count = 6
    var indices: Range<Int> { first..<(first + count) }
}
