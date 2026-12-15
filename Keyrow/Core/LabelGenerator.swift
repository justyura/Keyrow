import Foundation

enum LabelGenerator {
    /// Generates `count` prefix-free labels over `alphabet`, preferring short labels.
    /// E.g. with alphabet "SADF" and count 6: ["A","D","F","SS","SA","SD"] (sorted by length).
    static func labels(count: Int, alphabet: [Character]) -> [String] {
        guard count > 0, alphabet.count >= 2 else { return [] }
        var queue: [String] = [""]
        var head = 0
        // Expand the shortest label until we have enough leaves. Always expand the root at least
        // once, so a single target gets a real one-letter label rather than "".
        while queue.count - head < count || head == 0 {
            let x = queue[head]
            head += 1
            for ch in alphabet { queue.append(x + String(ch)) }
        }
        let leaves = Array(queue[head...])
        return Array(leaves.sorted { ($0.count, $0) < ($1.count, $1) }.prefix(count))
    }
}
