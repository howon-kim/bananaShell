import CoreGraphics
import Foundation

struct WorkspaceGroupDragPayload: Equatable {
    let sourceWindow: UUID
    let sourceGroup: Int
}

struct WorkspaceDragPayload: Equatable {
    let sourceWindow: UUID
    let sourceGroup: Int
    let slots: [Int]
    let isPage: Bool
}

/// Where a tab dragged along its row would land, and how the others make room
/// for it. Frames are the row's resting ones, left to right; widths may differ.
enum TabRowReorder {
    /// The new position once the dragged tab's leading edge passes the middle of a
    /// neighbor. A small deadband around each middle keeps boundary hovers steady.
    static func target(_ frames: [CGRect], origin: Int, current: Int, travel: CGFloat) -> Int {
        guard frames.indices.contains(origin) else { return origin }
        let left = frames[origin].minX + travel, right = frames[origin].maxX + travel
        func slack(_ i: Int) -> CGFloat { min(8, frames[i].width * 0.06) }
        let after = frames.indices.filter { $0 > origin && right >= frames[$0].midX + (current < $0 ? slack($0) : -slack($0)) }
        if !after.isEmpty { return origin + after.count }
        return origin - frames.indices.filter { $0 < origin && left <= frames[$0].midX + (current > $0 ? -slack($0) : slack($0)) }.count
    }

    /// How far each tab shifts while the dragged one would land at `target`.
    static func offsets(_ frames: [CGRect], origin: Int, target: Int) -> [CGFloat] {
        guard frames.count > 1, origin != target, frames.indices.contains(origin), frames.indices.contains(target) else {
            return frames.map { _ in 0 }
        }
        let stride = frames[origin].width + frames[1].minX - frames[0].maxX
        return frames.indices.map { i in
            if i == origin {
                return target > origin ? frames[target].maxX - frames[origin].maxX : frames[target].minX - frames[origin].minX
            }
            if i > origin && i <= target { return -stride }
            if i < origin && i >= target { return stride }
            return 0
        }
    }
}

/// A page's arrangement as a split tree, like tmux panes: each terminal is a
/// leaf, and each split lays its children side by side or stacked, sized by
/// weight. Terminals fill the leaves in depth-first order.
indirect enum LayoutNode: Hashable {
    enum Direction: String, Codable { case horizontal, vertical }
    case terminal
    /// Children left to right (horizontal) or top to bottom (vertical); nil weights share evenly.
    case split(Direction, [LayoutNode], [Double]?)

    var leafCount: Int {
        switch self {
        case .terminal: return 1
        case .split(_, let children, _): return children.reduce(0) { $0 + $1.leafCount }
        }
    }

    static func shares(_ weights: [Double]?, count: Int) -> [Double] {
        guard let weights, weights.count == count, weights.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            return Array(repeating: 1 / Double(max(1, count)), count: count)
        }
        let total = weights.reduce(0, +)
        return weights.map { $0 / total }
    }

    /// One form for each arrangement: a split of one child is that child, a split
    /// inside a split of the same direction joins it (keeping every size), and
    /// even weights are dropped.
    func normalized() -> LayoutNode {
        guard case let .split(direction, children, weights) = self, !children.isEmpty else { return .terminal }
        let shares = Self.shares(weights, count: children.count)
        var flat: [LayoutNode] = [], flatShares: [Double] = []
        for (child, share) in zip(children.map { $0.normalized() }, shares) {
            if case let .split(inner, grandchildren, innerWeights) = child, inner == direction {
                for (grandchild, innerShare) in zip(grandchildren, Self.shares(innerWeights, count: grandchildren.count)) {
                    flat.append(grandchild)
                    flatShares.append(share * innerShare)
                }
            } else {
                flat.append(child)
                flatShares.append(share)
            }
        }
        if flat.count == 1 { return flat[0] }
        // Rounded so the same sizes reached different ways compare equal.
        let rounded = flatShares.map { ($0 * 1_000_000).rounded() / 1_000_000 }
        let even = rounded.allSatisfy { abs($0 - rounded[0]) < 0.000_01 }
        return .split(direction, flat, even ? nil : rounded)
    }

    /// The tree without leaf `index`, or nil when this is that leaf.
    func removingLeaf(_ index: Int) -> LayoutNode? {
        guard case let .split(direction, children, weights) = self else { return index == 0 ? nil : self }
        let shares = Self.shares(weights, count: children.count)
        var kept: [LayoutNode] = [], keptShares: [Double] = []
        var offset = 0
        for (child, share) in zip(children, shares) {
            let count = child.leafCount
            if (offset..<offset + count).contains(index) {
                if let rest = child.removingLeaf(index - offset) { kept.append(rest); keptShares.append(share) }
            } else {
                kept.append(child)
                keptShares.append(share)
            }
            offset += count
        }
        return kept.isEmpty ? nil : .split(direction, kept, keptShares)
    }

    /// The tree with leaf `index` replaced by `node`.
    func replacingLeaf(_ index: Int, with node: LayoutNode) -> LayoutNode {
        guard case let .split(direction, children, weights) = self else { return index == 0 ? node : self }
        var offset = 0
        return .split(direction, children.map { child in
            defer { offset += child.leafCount }
            return (offset..<offset + child.leafCount).contains(index) ? child.replacingLeaf(index - offset, with: node) : child
        }, weights)
    }

    /// The tree with the split at `path` (child indices from the root) given new weights.
    func reweighting(at path: ArraySlice<Int>, to weights: [Double]?) -> LayoutNode {
        guard case let .split(direction, children, current) = self else { return self }
        guard let first = path.first else { return .split(direction, children, weights) }
        var updated = children
        if updated.indices.contains(first) {
            updated[first] = updated[first].reweighting(at: path.dropFirst(), to: weights)
        }
        return .split(direction, updated, current)
    }

    /// Child indices from the root down to the split holding leaf `index`, then the leaf itself.
    func path(toLeaf index: Int) -> [Int] {
        guard case let .split(_, children, _) = self else { return [] }
        var offset = 0
        for (i, child) in children.enumerated() {
            if index < offset + child.leafCount { return [i] + child.path(toLeaf: index - offset) }
            offset += child.leafCount
        }
        return []
    }

    func node(at path: ArraySlice<Int>) -> LayoutNode? {
        guard let first = path.first else { return self }
        guard case let .split(_, children, _) = self, children.indices.contains(first) else { return nil }
        return children[first].node(at: path.dropFirst())
    }

    /// Every split's weights dropped, so each splits its space evenly.
    var evened: LayoutNode {
        guard case let .split(direction, children, _) = self else { return self }
        return .split(direction, children.map(\.evened), nil)
    }
    var hasCustomSizes: Bool {
        guard case let .split(_, children, weights) = self else { return false }
        return weights != nil || children.contains(where: \.hasCustomSizes)
    }

    /// The children holding the first `count` leaves, with how many each holds.
    /// Leaves fill in order, so these are always the leading children.
    private static func occupied(_ children: [LayoutNode], count: Int) -> [(child: LayoutNode, count: Int)] {
        var left = count
        var result: [(child: LayoutNode, count: Int)] = []
        for child in children where left > 0 {
            let held = min(left, child.leafCount)
            result.append((child, held))
            left -= held
        }
        return result
    }

    /// The smallest size that keeps each of the first `count` leaves (all by default) at least `minimum`.
    func minimumSize(_ minimum: CGSize, gap: CGFloat, count: Int? = nil) -> CGSize {
        guard case let .split(direction, all, _) = self else { return minimum }
        let children = Self.occupied(all, count: max(1, count ?? leafCount))
        let sizes = children.map { $0.child.minimumSize(minimum, gap: gap, count: $0.count) }
        let gaps = gap * CGFloat(children.count - 1)
        return direction == .horizontal
            ? CGSize(width: sizes.reduce(0) { $0 + $1.width } + gaps, height: sizes.map(\.height).max() ?? 0)
            : CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.reduce(0) { $0 + $1.height } + gaps)
    }

    /// Lays the tree out in `rect`: leaves in fill order, and the gap between each pair of siblings.
    /// Only the first `count` leaves (all by default) take space; the rest close up.
    func place(in rect: CGRect, gap: CGFloat, minimum: CGSize, count: Int? = nil, path: [Int] = [],
               leaf: (CGRect) -> Void, divider: (ActivityTileLayout.Divider) -> Void) {
        guard case let .split(direction, all, weights) = self else { leaf(rect); return }
        let children = Self.occupied(all, count: max(1, count ?? leafCount))
        let shares = Array(Self.shares(weights, count: all.count).prefix(children.count))
        let share = shares.reduce(0, +)
        let horizontal = direction == .horizontal
        let length = max(1, (horizontal ? rect.width : rect.height) - gap * CGFloat(children.count - 1))
        let minimums = children.map { child -> CGFloat in
            let size = child.child.minimumSize(minimum, gap: gap, count: child.count)
            return horizontal ? size.width : size.height
        }
        let sizes = Self.allocate(length, shares: shares.map { $0 / share }, minimums: minimums)
        var position = horizontal ? rect.minX : rect.minY
        for (i, child) in children.enumerated() {
            let frame = horizontal
                ? CGRect(x: position, y: rect.minY, width: sizes[i], height: rect.height)
                : CGRect(x: rect.minX, y: position, width: rect.width, height: sizes[i])
            child.child.place(in: frame, gap: gap, minimum: minimum, count: child.count, path: path + [i], leaf: leaf, divider: divider)
            position += sizes[i]
            if i + 1 < children.count {
                divider(ActivityTileLayout.Divider(
                    path: path, index: i, direction: direction, length: length, share: share, minimums: (minimums[i], minimums[i + 1]),
                    frame: horizontal ? CGRect(x: position, y: rect.minY, width: gap, height: rect.height)
                        : CGRect(x: rect.minX, y: position, width: rect.width, height: gap)))
                position += gap
            }
        }
    }

    /// Sizes by share, raising any child below its minimum and sharing what is
    /// left among the rest; by share alone when the minimums cannot all fit.
    static func allocate(_ length: CGFloat, shares: [Double], minimums: [CGFloat]) -> [CGFloat] {
        guard minimums.reduce(0, +) < length else { return shares.map { CGFloat($0) * length } }
        var fixed = Set<Int>()
        while true {
            let free = length - fixed.reduce(0) { $0 + minimums[$1] }
            let open = shares.indices.filter { !fixed.contains($0) }
            let total = open.reduce(0) { $0 + shares[$1] }
            let sizes = shares.indices.map { fixed.contains($0) ? minimums[$0] : CGFloat(shares[$0] / total) * free }
            let short = open.filter { sizes[$0] < minimums[$0] }
            if short.isEmpty { return sizes }
            fixed.formUnion(short)
        }
    }
}

extension LayoutNode: Codable {
    private enum CodingKeys: String, CodingKey { case split, children, weights }

    init(from decoder: Decoder) throws {
        if (try? decoder.singleValueContainer().decode(String.self)) == "terminal" { self = .terminal; return }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let children = try container.decode([LayoutNode].self, forKey: .children)
        guard !children.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .children, in: container, debugDescription: "Empty split")
        }
        self = .split(try container.decode(Direction.self, forKey: .split), children,
                      try container.decodeIfPresent([Double].self, forKey: .weights))
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .terminal:
            var container = encoder.singleValueContainer()
            try container.encode("terminal")
        case let .split(direction, children, weights):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(direction, forKey: .split)
            try container.encode(children, forKey: .children)
            try container.encodeIfPresent(weights, forKey: .weights)
        }
    }
}

/// How a page arranges its terminals. Built from lines in the layout editor
/// ("columns of 1 and 5") or by dropping terminals onto each other, which
/// splits a single card in two.
struct ActivityGrid: Hashable, Codable {
    enum Axis: String, Codable, CaseIterable { case rows, columns }

    static let maxLines = 6
    static let maxPerLine = 8
    static let maxTerminals = maxLines * maxPerLine

    let root: LayoutNode

    init(_ root: LayoutNode) { self.root = root.normalized() }

    /// Lines of terminals: with `.rows` the lines run top to bottom and fill left
    /// to right; with `.columns` they run left to right and fill top to bottom,
    /// so `[1, 5]` in columns puts one tall terminal beside a stack of five.
    init(_ axis: Axis, _ lines: [Int], weights: [Double]? = nil) {
        var lines = Array(lines.prefix(Self.maxLines)).map { min(max(1, $0), Self.maxPerLine) }
        if lines.isEmpty { lines = [1] }
        let outer: LayoutNode.Direction = axis == .rows ? .vertical : .horizontal
        let inner: LayoutNode.Direction = axis == .rows ? .horizontal : .vertical
        self.init(.split(outer, lines.map { .split(inner, Array(repeating: .terminal, count: $0), nil) }, weights))
    }

    // Uniform grids fill row by row, as the original fixed layouts did.
    static let single = ActivityGrid(.rows, [1])
    static let dual = ActivityGrid(.rows, [2])
    static let quad = ActivityGrid(.rows, [2, 2])
    static let six = ActivityGrid(.rows, [3, 3])
    static let sixteen = ActivityGrid(.rows, [4, 4, 4, 4])
    static let presets: [ActivityGrid] = [.single, .dual, .quad, .six, .sixteen]

    /// The even grid for `count` terminals: as square as it gets, wider before
    /// taller, with any longer rows first (5 is a row of three above a row of two).
    static func automatic(_ count: Int) -> ActivityGrid {
        let count = min(max(1, count), maxTerminals)
        var columns = 1
        while columns * columns < count { columns += 1 }
        let rows = min(maxLines, (count + columns - 1) / columns)
        return ActivityGrid(.rows, (0..<rows).map { count / rows + ($0 < count % rows ? 1 : 0) })
    }
    /// An even grid that follows the number of terminals. Layouts made by
    /// dragging terminals or dividers are not, and keep their arrangement.
    var isAutomatic: Bool { self == Self.automatic(capacity) }

    /// The layout with its largest card halved along its longer side, and the new
    /// card's position in fill order. Every other card keeps its place and size.
    func splittingLargest() -> (grid: ActivityGrid, index: Int) {
        var tiles: [CGRect] = []
        root.place(in: CGRect(x: 0, y: 0, width: 1600, height: 1000), gap: 0, minimum: .zero,
                   leaf: { tiles.append($0) }, divider: { _ in })
        var largest = 0
        for i in tiles.indices where tiles[i].width * tiles[i].height > tiles[largest].width * tiles[largest].height + 1 { largest = i }
        let direction: LayoutNode.Direction = tiles[largest].width > tiles[largest].height ? .horizontal : .vertical
        return (ActivityGrid(root.replacingLeaf(largest, with: .split(direction, [.terminal, .terminal], nil))), largest + 1)
    }

    // The values saved before layouts became flexible.
    private static let legacy: [Int: ActivityGrid] = [1: .single, 5: .dual, 2: .quad, 6: .six, 4: .sixteen]

    var capacity: Int { root.leafCount }
    var isPreset: Bool { Self.presets.contains(self) }
    var hasCustomSizes: Bool { root.hasCustomSizes }
    var evened: ActivityGrid { ActivityGrid(root.evened) }

    /// The layout as lines when it is one (each child of the root a single
    /// terminal or a plain row or column of them), for the layout editor.
    var lineForm: (axis: Axis, lines: [Int], weights: [Double]?)? {
        switch root {
        case .terminal: return (.rows, [1], nil)
        case let .split(direction, children, weights):
            var lines: [Int] = []
            for child in children {
                switch child {
                case .terminal: lines.append(1)
                case let .split(_, leaves, _) where leaves.allSatisfy({ $0 == .terminal }): lines.append(leaves.count)
                default: return nil
                }
            }
            // An evenly shared row is one line across; an evenly shared stack is one column.
            if lines.allSatisfy({ $0 == 1 }) && weights == nil {
                return (direction == .horizontal ? .rows : .columns, [lines.count], nil)
            }
            return (direction == .vertical ? .rows : .columns, lines, weights)
        }
    }

    /// "4 terminals", or the shape for custom layouts: "Columns 1 + 5".
    var title: String {
        if isPreset { return capacity == 1 ? "1 terminal" : "\(capacity) terminals" }
        guard let form = lineForm else { return "Custom · \(capacity) terminals" }
        return (form.axis == .columns ? "Columns " : "Rows ") + form.lines.map(String.init).joined(separator: " + ")
    }

    init(from decoder: Decoder) throws {
        if let raw = try? decoder.singleValueContainer().decode(Int.self) {
            guard let grid = Self.legacy[raw] else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown layout \(raw)"))
            }
            self = grid
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try container.decode(LayoutNode.self, forKey: .layout))
    }

    // The fixed layouts keep their old saved form, so earlier versions still read them.
    func encode(to encoder: Encoder) throws {
        if let raw = Self.legacy.first(where: { $0.value == self })?.key {
            var container = encoder.singleValueContainer()
            try container.encode(raw)
            return
        }
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(root, forKey: .layout)
    }

    private enum CodingKeys: String, CodingKey { case layout }
}

/// Where a dragged terminal lands on another one: its middle trades places;
/// an edge splits the target in two, with the dragged terminal on that side.
enum ActivityDropZone: Equatable {
    case swap, left, right, top, bottom
}

// Share the actual pane dimensions with the PTY before the shell prints its first prompt.
struct ActivityTileLayout {
    static let outerInset: CGFloat = 10
    static let gap: CGFloat = 8
    static let header: CGFloat = 34
    static let inset: CGFloat = 8
    static let minimumCard = CGSize(width: 120, height: 88)

    /// The gap between two siblings of a split, which a drag can move.
    struct Divider {
        /// The split's position in the tree, and the sibling before this gap.
        let path: [Int]
        let index: Int
        let direction: LayoutNode.Direction
        /// The split's space, without its gaps, and the two siblings' smallest sizes.
        let length: CGFloat
        /// The part of the split's weights that fills `length`: 1 unless it has empty cards.
        let share: Double
        let minimums: (CGFloat, CGFloat)
        let frame: CGRect
    }

    /// Each occupied card's frame, in fill order, inside the viewport's coordinates.
    let frames: [CGRect]
    /// The extent of the cards and the outer inset; taller than the viewport
    /// only when the cards would fall below their minimum height.
    let contentSize: CGSize
    let dividers: [Divider]
    private let grid: ActivityGrid

    var cardSize: CGSize { frames.first?.size ?? .zero }
    var terminalSize: CGSize { Self.terminalSize(for: cardSize) }
    func terminalSize(at index: Int) -> CGSize {
        Self.terminalSize(for: frames.indices.contains(index) ? frames[index].size : cardSize)
    }
    static func terminalSize(for card: CGSize) -> CGSize {
        CGSize(width: max(1, card.width - 2 * inset), height: max(1, card.height - header - inset))
    }

    /// Lays out the first `count` cards of `grid`, or all of them. Cards left empty,
    /// such as by closing a terminal, close up so the others fill the viewport;
    /// the grid itself keeps them for the next terminals.
    init(viewport: CGSize, grid: ActivityGrid, count: Int? = nil) {
        self.grid = grid
        let inset = Self.outerInset
        let needed = grid.root.minimumSize(Self.minimumCard, gap: Self.gap, count: count)
        let area = CGRect(x: inset, y: inset, width: max(1, viewport.width - 2 * inset),
                          height: max(1, viewport.height - 2 * inset, needed.height))
        var frames: [CGRect] = [], dividers: [Divider] = []
        grid.root.place(in: area, gap: Self.gap, minimum: Self.minimumCard, count: count,
                        leaf: { frames.append($0) }, divider: { dividers.append($0) })
        self.frames = frames
        self.dividers = dividers
        contentSize = CGSize(width: viewport.width, height: area.height + 2 * inset)
    }

    /// Dividers that continue one another across the page, such as the column
    /// gaps of every row in an even grid: drawn and dragged as one line, the way
    /// the gap between two rows already runs the full width.
    struct DividerLine {
        let dividers: [Divider]
        var direction: LayoutNode.Direction { dividers[0].direction }
        var frame: CGRect { dividers.dropFirst().reduce(dividers[0].frame) { $0.union($1.frame) } }
    }

    var dividerLines: [DividerLine] {
        func start(_ divider: Divider) -> CGFloat {
            divider.direction == .horizontal ? divider.frame.minY : divider.frame.minX
        }
        // Whether `next` picks up where `last` ends, across at most one gap.
        func continues(_ last: Divider, _ next: Divider) -> Bool {
            guard last.direction == next.direction else { return false }
            let a = last.frame, b = next.frame, slack: CGFloat = 0.5
            if last.direction == .horizontal {
                let step = b.minY - a.maxY
                return abs(a.minX - b.minX) < slack && abs(a.width - b.width) < slack && step > -slack && step < Self.gap + slack
            }
            let step = b.minX - a.maxX
            return abs(a.minY - b.minY) < slack && abs(a.height - b.height) < slack && step > -slack && step < Self.gap + slack
        }
        var lines: [[Divider]] = []
        for divider in dividers.sorted(by: { start($0) < start($1) }) {
            if let i = lines.firstIndex(where: { continues($0[$0.count - 1], divider) }) { lines[i].append(divider) }
            else { lines.append([divider]) }
        }
        return lines.map(DividerLine.init)
    }

    /// How far `divider` can move each way while both sides keep their smallest size.
    private func range(of divider: Divider) -> ClosedRange<CGFloat> {
        guard let node = grid.root.node(at: divider.path[...]),
              case let .split(_, children, weights) = node, children.indices.contains(divider.index + 1) else { return 0...0 }
        let shares = LayoutNode.shares(weights, count: children.count)
        // Points per whole weight, so shares convert to and from distances.
        let length = Double(divider.length) / divider.share, i = divider.index
        let low = Double(divider.minimums.0) / length, high = Double(divider.minimums.1) / length
        let pair = shares[i] + shares[i + 1]
        guard pair > low + high else { return 0...0 }
        let lower = CGFloat((low - shares[i]) * length), upper = CGFloat((pair - high - shares[i]) * length)
        return min(lower, 0)...max(upper, 0)
    }

    private static func moving(_ root: LayoutNode, _ divider: Divider, by delta: CGFloat) -> LayoutNode {
        guard let node = root.node(at: divider.path[...]),
              case let .split(_, children, weights) = node, children.indices.contains(divider.index + 1) else { return root }
        var shares = LayoutNode.shares(weights, count: children.count)
        let i = divider.index, pair = shares[i] + shares[i + 1]
        shares[i] += Double(delta) / Double(divider.length) * divider.share
        shares[i + 1] = pair - shares[i]
        return root.reweighting(at: divider.path[...], to: shares)
    }

    /// The layout after dragging `divider` by `delta` points; each side keeps its smallest size.
    func resized(_ divider: Divider, by delta: CGFloat) -> ActivityGrid {
        resized(DividerLine(dividers: [divider]), by: delta)
    }

    /// The layout after dragging a whole line by `delta` points: every part moves
    /// the same distance, as far as the tightest one allows, so the line stays straight.
    func resized(_ line: DividerLine, by delta: CGFloat) -> ActivityGrid {
        let ranges = line.dividers.map(range(of:))
        let lower = ranges.map(\.lowerBound).max() ?? 0, upper = ranges.map(\.upperBound).min() ?? 0
        guard lower <= upper else { return grid }
        let delta = min(max(delta, lower), upper)
        guard delta != 0 else { return grid }
        return ActivityGrid(line.dividers.reduce(grid.root) { Self.moving($0, $1, by: delta) })
    }

    /// The layout with the split at `divider` shared evenly again.
    func evened(_ divider: Divider) -> ActivityGrid {
        evened(DividerLine(dividers: [divider]))
    }

    /// The layout with every split along `line` shared evenly again.
    func evened(_ line: DividerLine) -> ActivityGrid {
        ActivityGrid(line.dividers.reduce(grid.root) { $0.reweighting(at: $1.path[...], to: nil) })
    }

}

/// One of the app's own pages, which an empty group can show instead of terminals.
enum AppPage: String, Codable, CaseIterable {
    case dashboard, keys, themes, extensions, settings

    var title: String { rawValue.capitalized }
    /// The full name, for tooltips and VoiceOver.
    var label: String {
        switch self {
        case .themes: return "Theme Marketplace"
        case .extensions: return "Extension Marketplace"
        case .dashboard, .keys, .settings: return title
        }
    }
    /// An SF Symbol name.
    var icon: String {
        switch self {
        case .dashboard: return "house"
        case .keys: return "key"
        case .themes: return "paintpalette"
        case .extensions: return "puzzlepiece.extension"
        case .settings: return "gearshape"
        }
    }
}

struct ActivityBoard: Codable, Identifiable, Equatable {
    let id: Int
    /// The layout for new pages, and for pages saved before each page had its own.
    var grid: ActivityGrid = .quad
    var slots: [Int] = [] {
        // A group that gets a terminal is a terminal group again.
        didSet { if !slots.isEmpty { appPage = nil } }
    }
    var page = 0

    // Explicit page starts split the slot list before automatic grid pagination.
    // Optional so older saved boards decode without migration.
    var pageBreaks: [Int]?
    /// Each explicit section's layout: the first entry is for the section before
    /// the first page break, then one per break, in `pageBreaks` order. A section
    /// holding more terminals than its layout fits continues on further pages
    /// with the same layout. Nil or missing entries follow `grid`; optional so
    /// older saved boards decode without migration.
    var pageGrids: [ActivityGrid?]?
    var customTitle: String?
    /// The number on the group's tab, kept by `ActivityBoards`: its place among the
    /// groups that have one. Nil for an app page, and in boards saved before it existed.
    fileprivate(set) var number: Int?
    /// A group nobody named is called by its number.
    var title: String { customTitle ?? appPage?.title ?? "Group \(number ?? id)" }
    /// The group's own terminal colors: an installed theme ID, `TerminalTheme.defaultScheme`,
    /// or nil to follow the current theme.
    var colorScheme: String?
    /// The program logo (a ProgramLogos name) shown before the group's name, or nil for none.
    var icon: String?
    /// The page an empty group shows; it also gives the group its name and icon.
    var appPage: AppPage?
    /// Folded in the vertical tabs. Optional so older saved boards decode without migration.
    var isFolded: Bool?
    /// The explicit sections in slot order, with their layouts. Empty sections
    /// and out-of-range breaks drop out.
    private var sections: [(range: Range<Int>, grid: ActivityGrid)] {
        let grids = pageGrids ?? []
        func layout(_ k: Int) -> ActivityGrid { (grids.indices.contains(k) ? grids[k] : nil) ?? grid }
        var starts = [(start: 0, grid: layout(0))]
        for (k, start) in (pageBreaks ?? []).enumerated() where start > 0 && start < slots.count {
            starts.append((start, layout(k + 1)))
        }
        starts = starts.enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)
        var result: [(range: Range<Int>, grid: ActivityGrid)] = []
        for (i, section) in starts.enumerated() {
            let end = i + 1 < starts.count ? starts[i + 1].start : slots.count
            if end > section.start { result.append((section.start..<end, section.grid)) }
        }
        return result
    }

    private var layoutPages: [(range: Range<Int>, grid: ActivityGrid)] {
        var result: [(range: Range<Int>, grid: ActivityGrid)] = []
        for section in sections {
            var start = section.range.lowerBound
            while start < section.range.upperBound {
                let next = min(start + section.grid.capacity, section.range.upperBound)
                result.append((start..<next, section.grid))
                start = next
            }
        }
        return result
    }
    private var pages: [Range<Int>] { layoutPages.map(\.range) }

    /// The layout of a page; an empty group shows the default.
    func grid(on page: Int) -> ActivityGrid {
        let all = layoutPages
        return all.indices.contains(page) ? all[page].grid : grid
    }
    var visibleGrid: ActivityGrid { grid(on: page) }
    /// Look to focus chooses among up to five terminals; more are too fine to tell apart. This counts
    /// the terminals on the page, not the layout's places: empty places close up and leave the rest larger.
    var followsGaze: Bool { (1...5).contains(visibleSlots.count) }
    /// Every page shows one terminal, so the group reads as a list of terminals.
    var isAllSingle: Bool {
        let all = layoutPages
        return all.isEmpty ? grid == .single : all.allSatisfy { $0.grid == .single }
    }

    var pageCount: Int { max(1, pages.count) }
    // Batch consumers calculate pagination once instead of rebuilding every
    // range separately for each page label, move and drag update.
    var paginatedSlots: [ArraySlice<Int>] {
        let ranges = pages
        return ranges.isEmpty ? [slots[0..<0]] : ranges.map { slots[$0] }
    }
    var visibleSlots: ArraySlice<Int> { slots(on: page) }
    func slots(on page: Int) -> ArraySlice<Int> {
        let ranges = pages
        guard ranges.indices.contains(page) else { return [] }
        return slots[ranges[page]]
    }

    mutating func reveal(_ slot: Int) {
        if let index = slots.firstIndex(of: slot), let target = pages.firstIndex(where: { $0.contains(index) }) { page = target }
    }

    /// Adds a terminal to the current page, whose layout makes room for it, or to a new page.
    mutating func insert(_ slot: Int, startingPage: Bool) {
        var sections = pageSections
        if !startingPage, sections.indices.contains(page), sections[page].slots.count < ActivityGrid.maxTerminals {
            Self.add(slot, to: &sections[page])
            setSections(sections)
        } else {
            if !slots.isEmpty {
                pageBreaks = (pageBreaks ?? []) + [slots.count]
                padGrids(to: pageBreaks?.count ?? 0)
            }
            slots.append(slot)
        }
        reveal(slot)
    }

    /// Puts `slot` on a page, at `index` or the next free card. An even grid becomes
    /// the one for the new count; any other layout splits a card once it is full.
    /// A page that can hold no more keeps its layout, so its last terminal moves on.
    private static func add(_ slot: Int, to page: inout (slots: [Int], grid: ActivityGrid), at index: Int? = nil) {
        guard page.slots.count < ActivityGrid.maxTerminals else {
            page.slots.insert(slot, at: index ?? 0)
            return
        }
        var free = page.slots.count
        if page.grid.isAutomatic {
            page.grid = .automatic(page.slots.count + 1)
        } else if page.slots.count >= page.grid.capacity {
            (page.grid, free) = page.grid.splittingLargest()
        }
        page.slots.insert(slot, at: index ?? free)
    }

    /// Takes `slot` off a page. An even grid follows the new count, but never down to
    /// the one-terminal layout, which lists terminals instead of pages.
    private static func take(_ slot: Int, from page: inout (slots: [Int], grid: ActivityGrid)) {
        guard let index = page.slots.firstIndex(of: slot) else { return }
        let fits = page.slots.count <= page.grid.capacity
        page.slots.remove(at: index)
        if fits, page.grid.isAutomatic, page.grid != .single { page.grid = .automatic(max(2, page.slots.count)) }
    }

    mutating func remove(_ slot: Int) {
        guard slots.contains(slot) else { return }
        let anchor = visibleSlots.first { $0 != slot }
        var remaining = sections.map { (slots: Array(slots[$0.range]), grid: $0.grid) }
        for i in remaining.indices { Self.take(slot, from: &remaining[i]) }
        setSections(remaining)
        page = min(page, pageCount - 1)
        if let anchor { reveal(anchor) }
    }

    // Capture page membership before removing the source so an emptied earlier
    // page cannot change which page receives the terminal.
    @discardableResult
    mutating func place(_ slot: Int, on targetPage: Int, relativeTo target: Int? = nil) -> Bool {
        var sections = pageSections
        guard sections.indices.contains(targetPage) else { return false }
        if let target {
            guard target != slot, let index = sections[targetPage].slots.firstIndex(of: target) else { return false }
            if let from = sections[targetPage].slots.firstIndex(of: slot) {
                // Within the page the terminals only change places.
                sections[targetPage].slots.remove(at: from)
                sections[targetPage].slots.insert(slot, at: index)
            } else {
                for i in sections.indices { Self.take(slot, from: &sections[i]) }
                Self.add(slot, to: &sections[targetPage], at: index)
            }
        } else {
            guard !sections[targetPage].slots.contains(slot) else { return false }
            for i in sections.indices { Self.take(slot, from: &sections[i]) }
            Self.add(slot, to: &sections[targetPage])
        }
        setSections(sections)
        reveal(slot)
        return true
    }

    @discardableResult
    mutating func reorderPage(_ source: Int, to target: Int) -> Bool {
        var sections = pageSections
        guard sections.indices.contains(source), sections.indices.contains(target), source != target else { return false }
        let anchor = visibleSlots.first
        let moved = sections.remove(at: source)
        sections.insert(moved, at: target)
        setSections(sections)
        if let anchor { reveal(anchor) }
        return true
    }

    /// Every page as its own section, keeping its layout.
    private var pageSections: [(slots: [Int], grid: ActivityGrid)] {
        layoutPages.map { (Array(slots[$0.range]), $0.grid) }
    }

    /// Stores sections in order, each with an explicit layout; empty ones drop out.
    private mutating func setSections(_ sections: [(slots: [Int], grid: ActivityGrid)]) {
        let kept = sections.filter { !$0.slots.isEmpty }
        slots = kept.flatMap(\.slots)
        var offset = 0
        pageBreaks = kept.dropLast().map { section in offset += section.slots.count; return offset }
        pageGrids = kept.isEmpty ? nil : kept.map(\.grid)
    }

    /// A break was just appended; new sections follow `grid`.
    mutating func padGrids(to breakCount: Int) {
        guard var grids = pageGrids else { return }
        while grids.count < breakCount + 1 { grids.append(nil) }
        pageGrids = grids
    }

    /// Changes only the page holding `slot`, or the current page. When the page
    /// holds more terminals than the new layout fits, they continue on the
    /// following pages in the same layout. Leaving the one-terminal layout joins
    /// the run of one-terminal pages around it back into one page.
    mutating func setGrid(_ new: ActivityGrid, keeping slot: Int?) {
        // Read the pages first: those without their own layout follow `grid`.
        var sections = pageSections
        let target = slot.flatMap { page(containing: $0) } ?? min(max(0, page), sections.count - 1)
        grid = new
        guard !sections.isEmpty else { page = 0; return }
        var range = target...target
        if sections[target].grid == .single && new != .single {
            var low = target, high = target
            while low > 0 && sections[low - 1].grid == .single { low -= 1 }
            while high + 1 < sections.count && sections[high + 1].grid == .single { high += 1 }
            range = low...high
        }
        let joined = (slots: range.flatMap { sections[$0].slots }, grid: new)
        sections.replaceSubrange(range, with: [joined])
        setSections(sections)
        page = range.lowerBound
        if let anchor = slot ?? joined.slots.first { reveal(anchor) }
    }

    func page(containing slot: Int) -> Int? {
        pages.firstIndex { slots[$0].contains(slot) }
    }

    /// Moves `slot` onto the page holding `target`. A swap trades their places;
    /// an edge splits the target's card in two, the moved terminal on that side,
    /// and closes the gap it leaves. A slot not yet in this group (arriving from
    /// another group or window) takes the target's place on a swap. Cards left
    /// empty on the page drop out, so the terminals fill it. False when the
    /// target is not in this group or the page would hold too many terminals.
    @discardableResult
    mutating func drop(_ slot: Int, onto target: Int, zone: ActivityDropZone) -> Bool {
        guard slot != target else { return false }
        var sections = pageSections
        guard let page = sections.firstIndex(where: { $0.slots.contains(target) }) else { return false }
        let home = sections.firstIndex(where: { $0.slots.contains(slot) })
        if zone == .swap {
            let b = sections[page].slots.firstIndex(of: target)!
            if let home {
                let a = sections[home].slots.firstIndex(of: slot)!
                sections[home].slots[a] = target
                sections[page].slots[b] = slot
            } else {
                Self.add(slot, to: &sections[page], at: b)
            }
            setSections(sections)
            reveal(slot)
            return true
        }
        // The page's leaves in fill order, each holding its terminal or nothing yet.
        var root = sections[page].grid.root
        var leaves: [Int?] = sections[page].slots.map { $0 }
        leaves += Array(repeating: nil, count: max(0, root.leafCount - leaves.count))
        if home == page {
            let index = leaves.firstIndex(of: slot)!
            guard let rest = root.removingLeaf(index) else { return false }
            root = rest
            leaves.remove(at: index)
        } else if let home {
            Self.take(slot, from: &sections[home])
        }
        // Empty cards would leave a blank gap beside the new arrangement.
        while let empty = leaves.lastIndex(of: nil), let rest = root.removingLeaf(empty) {
            root = rest
            leaves.remove(at: empty)
        }
        let index = leaves.firstIndex(of: target)!
        let direction: LayoutNode.Direction = zone == .left || zone == .right ? .horizontal : .vertical
        let first = zone == .left || zone == .top
        root = root.replacingLeaf(index, with: .split(direction, [.terminal, .terminal], nil))
        leaves.insert(slot, at: first ? index : index + 1)
        var grid = ActivityGrid(root)
        // Above or below another card, the terminal joins that column, and every
        // terminal in the column takes the same height.
        if direction == .vertical, let leaf = leaves.firstIndex(of: slot) {
            let column = grid.root.path(toLeaf: leaf).dropLast()
            if case .split(.vertical, _, _) = grid.root.node(at: column) {
                grid = ActivityGrid(grid.root.reweighting(at: column, to: nil))
            }
        }
        guard grid.capacity <= ActivityGrid.maxTerminals else { return false }
        sections[page] = (leaves.compactMap { $0 }, grid)
        setSections(sections)
        reveal(slot)
        return true
    }

    /// Replaces one page's layout with another of the same size, such as a resize,
    /// without moving any terminal.
    mutating func setLayout(_ grid: ActivityGrid, on page: Int) {
        var sections = pageSections
        guard sections.indices.contains(page), sections[page].grid.capacity == grid.capacity else { return }
        sections[page].grid = grid
        let current = self.page
        setSections(sections)
        self.page = current
    }
}

// Stable storage slots keep board membership intact across window restoration.
// Visible shortcut numbers are derived from the current page's order.
struct ActivityBoards: Codable, Equatable {
    private(set) var boards = [ActivityBoard(id: 1)] { didSet { renumber() } }
    private(set) var selected = 1
    private var index: Int { boards.firstIndex { $0.id == selected } ?? 0 }
    var current: ActivityBoard { boards[index] }

    init() { renumber() }

    private mutating func renumber() {
        var next = 1
        for i in boards.indices {
            let number = boards[i].appPage == nil ? next : nil
            if number != nil { next += 1 }
            if boards[i].number != number { boards[i].number = number }
        }
    }

    /// The groups that have a number and a shortcut: all but those showing an app page.
    var numbered: [ActivityBoard] { boards.filter { $0.appPage == nil } }

    init(board: ActivityBoard) {
        boards = [board]
        selected = board.id
        renumber()
    }

    // Detaching transfers the whole board, including explicit pages and layout.
    // The source keeps an empty board when its last group is moved out.
    mutating func detach(_ id: Int) -> ActivityBoard? {
        guard let i = boards.firstIndex(where: { $0.id == id }) else { return nil }
        let board = boards.remove(at: i)
        if boards.isEmpty { boards = [ActivityBoard(id: 1)] }
        if selected == id { selected = boards[min(i, boards.count - 1)].id }
        return board
    }

    // Keep a transferred group separate, with the name it was given, layout and selected page.
    // Only window-local IDs and storage slots need to change on collision.
    mutating func receiveGroup(_ board: ActivityBoard, slots: [Int]) {
        precondition(slots.count == board.slots.count && Set(slots).count == slots.count)
        precondition(Set(boards.flatMap(\.slots)).isDisjoint(with: slots))
        let id = boards.contains(where: { $0.id == board.id }) ? (boards.map(\.id).max() ?? 0) + 1 : board.id
        boards.append(ActivityBoard(id: id, grid: board.grid, slots: slots, page: board.page,
                                    pageBreaks: board.pageBreaks, pageGrids: board.pageGrids, customTitle: board.customTitle,
                                    colorScheme: board.colorScheme, icon: board.icon, appPage: board.appPage, isFolded: board.isFolded))
        selected = id
    }

    mutating func select(_ id: Int) {
        if boards.contains(where: { $0.id == id }) { selected = id }
    }

    mutating func rename(_ id: Int, to text: String) {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = boards.firstIndex(where: { $0.id == id }) else { return }
        boards[i].customTitle = name
    }

    mutating func setFolded(_ id: Int, _ folded: Bool) {
        guard let i = boards.firstIndex(where: { $0.id == id }) else { return }
        boards[i].isFolded = folded ? true : nil
    }

    mutating func setIcon(_ id: Int, to icon: String?) {
        guard let i = boards.firstIndex(where: { $0.id == id }) else { return }
        boards[i].icon = icon
    }

    /// Makes the current group show `page`, or its layout choices for nil.
    mutating func setAppPage(_ page: AppPage?) {
        guard current.slots.isEmpty else { return }
        boards[index].appPage = page
    }

    mutating func setColorScheme(_ id: Int, to scheme: String?) {
        guard let i = boards.firstIndex(where: { $0.id == id }) else { return }
        boards[i].colorScheme = scheme
    }

    mutating func reorder(_ slot: Int, to target: Int) {
        guard let from = current.slots.firstIndex(of: slot), let to = current.slots.firstIndex(of: target), from != to else { return }
        boards[index].slots.remove(at: from)
        boards[index].slots.insert(slot, at: to)
    }

    @discardableResult
    mutating func reorderGroup(_ id: Int, to target: Int) -> Bool {
        guard let from = boards.firstIndex(where: { $0.id == id }),
              let to = boards.firstIndex(where: { $0.id == target }), from != to else { return false }
        let board = boards.remove(at: from)
        boards.insert(board, at: to)
        return true
    }

    @discardableResult
    mutating func reorderPage(in id: Int, from source: Int, to target: Int) -> Bool {
        guard let i = boards.firstIndex(where: { $0.id == id }) else { return false }
        return boards[i].reorderPage(source, to: target)
    }

    mutating func add() {
        selected = (boards.map(\.id).max() ?? 0) + 1
        boards.append(ActivityBoard(id: selected))
    }

    // The owner ends this group's sessions before removing its membership.
    // Moving a group uses detach/receiveGroup, never the close action.
    mutating func close(_ id: Int) {
        _ = detach(id)
    }

    mutating func insert(_ slot: Int, startingPage: Bool = false) {
        boards[index].insert(slot, startingPage: startingPage)
    }

    mutating func remove(_ slot: Int) {
        if let i = boards.firstIndex(where: { $0.slots.contains(slot) }) { boards[i].remove(slot) }
    }

    mutating func move(_ slot: Int, to id: Int) {
        guard let i = boards.firstIndex(where: { $0.id == id }), !boards[i].slots.contains(slot) else { return }
        remove(slot)
        boards[i].slots.append(slot)
        boards[i].reveal(slot)
    }

    // Pages arrive as a separate section even when the target page has space.
    // One with more terminals than the group's layout holds gets an even grid, so it stays one page.
    mutating func receive(_ slots: [Int], in id: Int, asPage: Bool, on page: Int? = nil, relativeTo target: Int? = nil) {
        guard !slots.isEmpty, let i = boards.firstIndex(where: { $0.id == id }) else { return }
        if let target, !boards[i].slots.contains(target) { return }
        if let page = target.flatMap({ boards[i].page(containing: $0) }) ?? page {
            guard !asPage, slots.count == 1, boards[i].place(slots[0], on: page, relativeTo: target) else { return }
            selected = id
            return
        }
        let incoming = slots.filter { !boards[i].slots.contains($0) }
        guard let first = incoming.first else { return }
        if asPage {
            let offset = boards[i].slots.count
            if offset > 0 {
                boards[i].pageBreaks = (boards[i].pageBreaks ?? []) + [offset]
                boards[i].padGrids(to: boards[i].pageBreaks?.count ?? 0)
            }
            boards[i].slots += incoming
            if incoming.count > boards[i].grid.capacity {
                var grids = boards[i].pageGrids ?? []
                let section = boards[i].pageBreaks?.count ?? 0
                while grids.count <= section { grids.append(nil) }
                grids[section] = .automatic(incoming.count)
                boards[i].pageGrids = grids
            }
        } else {
            for slot in incoming { boards[i].insert(slot, startingPage: false) }
        }
        boards[i].reveal(first)
        selected = id
    }

    @discardableResult
    mutating func transfer(_ slots: [Int], from source: Int, to destination: Int, asPage: Bool, on page: Int? = nil, relativeTo terminal: Int? = nil) -> Bool {
        guard !slots.isEmpty, Set(slots).count == slots.count,
              let board = boards.first(where: { $0.id == source }),
              slots.allSatisfy(board.slots.contains), let target = boards.firstIndex(where: { $0.id == destination }) else { return false }
        if let terminal, !boards[target].slots.contains(terminal) { return false }
        if let page = terminal.flatMap({ boards[target].page(containing: $0) }) ?? page {
            guard !asPage, slots.count == 1, (0..<boards[target].pageCount).contains(page),
                  terminal != slots[0], terminal != nil || !boards[target].slots(on: page).contains(slots[0]) else { return false }
            if source != destination { remove(slots[0]) }
            guard boards[target].place(slots[0], on: page, relativeTo: terminal) else { return false }
            selected = destination
            return true
        }
        guard source != destination else { return false }
        for slot in slots { remove(slot) }
        receive(slots, in: destination, asPage: asPage)
        return true
    }

    mutating func reveal(_ slot: Int) {
        guard let i = boards.firstIndex(where: { $0.slots.contains(slot) }) else { return }
        selected = boards[i].id
        boards[i].reveal(slot)
    }

    mutating func setGrid(_ grid: ActivityGrid, keeping slot: Int?) {
        boards[index].setGrid(grid, keeping: slot)
    }

    mutating func setLayout(_ grid: ActivityGrid, on page: Int) {
        boards[index].setLayout(grid, on: page)
    }

    /// Drops a terminal onto another, from the same group or another one in
    /// this window; see `ActivityBoard.drop`. Slots in no group arrive from
    /// another window.
    @discardableResult
    mutating func drop(_ slot: Int, onto target: Int, zone: ActivityDropZone) -> Bool {
        guard let i = boards.firstIndex(where: { $0.slots.contains(target) }) else { return false }
        var board = boards[i]
        guard board.drop(slot, onto: target, zone: zone) else { return false }
        if !boards[i].slots.contains(slot) { remove(slot) }
        boards[i] = board
        selected = board.id
        return true
    }

    /// Whether `drop` would take a terminal from elsewhere onto `target`.
    func accepts(onto target: Int, zone: ActivityDropZone) -> Bool {
        guard var board = boards.first(where: { $0.slots.contains(target) }) else { return false }
        let incoming = (Set(boards.flatMap(\.slots)).max() ?? 0) + 1
        return board.drop(incoming, onto: target, zone: zone)
    }

    mutating func setPage(_ page: Int) {
        boards[index].page = min(max(0, page), current.pageCount - 1)
    }

    mutating func reconcile(with slots: [Int]) {
        var remaining = Set(slots)
        if boards.isEmpty { boards = [ActivityBoard(id: 1)] }
        selected = current.id
        for i in boards.indices {
            for slot in boards[i].slots where remaining.remove(slot) == nil { boards[i].remove(slot) }
            boards[i].page = min(max(0, boards[i].page), boards[i].pageCount - 1)
        }
        boards[index].slots += slots.filter(remaining.contains)
    }
}
