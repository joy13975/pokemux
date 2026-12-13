import Foundation

struct JumpDestination: Equatable {
    let workspace, surface, workspaceTitle, title: String
}

enum JumpSlot: CaseIterable, Codable {
    case upperLeft, upperRight, lowerLeft, lowerRight

    var leading: Bool { self == .upperLeft || self == .lowerLeft }
    var upper: Bool { self == .upperLeft || self == .upperRight }
}

struct JumpHistory: Codable {
    private var visits: [String] = []
    private var assigned = [String: [JumpSlot: String]]()
    private(set) var attempts = 0, hits = 0, recencyHits = 0

    mutating func visit(_ id: String, eligible: Set<String> = []) {
        guard visits.last != id else { return }
        if let source = visits.last, eligible.contains(id) {
            attempts += 1
            if choices(from: source, eligible: eligible).values.contains(id) { hits += 1 }
            if recent(in: eligible).prefix(JumpSlot.allCases.count).contains(id) { recencyHits += 1 }
        }
        visits.append(id)
        if visits.count > 128 {
            let dropped = visits.removeFirst()
            if !visits.contains(dropped) { assigned[dropped] = nil }
        }
    }

    private func recent(in eligible: Set<String>) -> [String] {
        var remaining = eligible
        return visits.reversed().filter { remaining.remove($0) != nil }
    }

    mutating func choices(from source: String, eligible: Set<String>) -> [JumpSlot: String] {
        let recent = recent(in: eligible.subtracting([source]))
        var picks = Dictionary(uniqueKeysWithValues: zip([JumpSlot.upperLeft, .upperRight], recent))
        var weights = [String: Double]()
        for (age, pair) in zip(visits, visits.dropFirst()).reversed().enumerated() where pair.0 == source {
            weights[pair.1, default: 0] += exp2(-Double(age) / 32)
        }
        let slots: [JumpSlot] = [.lowerLeft, .lowerRight]
        let ranked = recent.dropFirst(picks.count).compactMap { id in weights[id].map { (id, $0) } }
            .sorted { $0.1 > $1.1 }.prefix(slots.count).map(\.0)
        var retained = assigned[source, default: [:]].filter { ranked.contains($0.value) }
        let new = ranked.filter { !retained.values.contains($0) }
        for (slot, id) in zip(slots.filter({ retained[$0] == nil }), new) { retained[slot] = id }
        assigned[source] = retained
        picks.merge(retained) { _, new in new }
        return picks
    }
}
