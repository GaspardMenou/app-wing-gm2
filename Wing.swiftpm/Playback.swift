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
}

struct Bank: Equatable {
    var page = 0
    var first = 0
    var count = 6
    var indices: Range<Int> { first..<(first + count) }
}
