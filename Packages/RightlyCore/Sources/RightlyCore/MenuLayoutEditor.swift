/// Edits a Menu Layout by stable item ID. Invalid moves leave the original tree intact.
public struct MenuLayoutEditor {
    public static let maximumSubmenuDepth = 2

    public enum Destination: Equatable {
        case rootEnd
        case before(String)
        case after(String)
        case inside(String)
    }

    public private(set) var nodes: [MenuNode]

    public init(_ nodes: [MenuNode]) {
        self.nodes = nodes
    }

    public func item(_ id: String) -> MenuNode? {
        location(of: id)?.node
    }

    public func depth(of id: String) -> Int? {
        location(of: id).map { $0.path.count - 1 }
    }

    public func exceedsSubmenuDepth(_ id: String, at destination: Destination) -> Bool {
        guard let node = item(id), let placement = placement(for: destination) else { return false }
        return !Self.fits(node, atDepth: placement.parent.count)
    }

    @discardableResult
    public mutating func insert(_ node: MenuNode, at destination: Destination) -> Bool {
        guard item(node.id) == nil, let placement = placement(for: destination),
              Self.fits(node, atDepth: placement.parent.count) else { return false }
        Self.edit(&nodes, at: placement.parent[...]) { $0.insert(node, at: placement.index) }
        return true
    }

    @discardableResult
    public mutating func move(_ id: String, to destination: Destination) -> Bool {
        var candidate = self
        guard let node = candidate.remove(id), candidate.insert(node, at: destination),
              candidate.nodes != nodes else { return false }
        self = candidate
        return true
    }

    public func canMoveAmongSiblings(_ id: String, down: Bool) -> Bool {
        guard let destination = siblingDestination(for: id, down: down) else { return false }
        return !exceedsSubmenuDepth(id, at: destination)
    }

    @discardableResult
    public mutating func moveAmongSiblings(_ id: String, down: Bool) -> Bool {
        guard let destination = siblingDestination(for: id, down: down) else { return false }
        return move(id, to: destination)
    }

    @discardableResult
    public mutating func remove(_ id: String) -> MenuNode? {
        guard let item = location(of: id), let index = item.path.last else { return nil }
        Self.edit(&nodes, at: item.path.dropLast()) { $0.remove(at: index) }
        return item.node
    }

    @discardableResult
    public mutating func update(_ id: String, _ change: (inout MenuNode) -> Void) -> Bool {
        guard let item = location(of: id), let index = item.path.last else { return false }
        var changed = item.node
        change(&changed)
        guard changed.id == id, changed != item.node else { return false }
        let depth = item.path.count - 1
        var originalWithUpdatedProperties = item.node
        originalWithUpdatedProperties.properties = changed.properties
        guard changed == originalWithUpdatedProperties || Self.fits(changed, atDepth: depth) else { return false }
        Self.edit(&nodes, at: item.path.dropLast()) { $0[index] = changed }
        return true
    }

    private func siblingDestination(for id: String, down: Bool) -> Destination? {
        guard let item = location(of: id), let index = item.path.last else { return nil }
        let siblingIndex = index + (down ? 1 : -1)
        guard item.siblings.indices.contains(siblingIndex) else { return nil }
        let sibling = item.siblings[siblingIndex].id
        return down ? .after(sibling) : .before(sibling)
    }

    private func placement(for destination: Destination) -> (parent: [Int], index: Int)? {
        switch destination {
        case .rootEnd:
            return ([], nodes.count)
        case .before(let id), .after(let id):
            guard let item = location(of: id), let index = item.path.last else { return nil }
            return (Array(item.path.dropLast()), index + (destination == .after(id) ? 1 : 0))
        case .inside(let id):
            guard let item = location(of: id), case .group(_, let children) = item.node else { return nil }
            return (item.path, children.count)
        }
    }

    private func location(of id: String) -> (node: MenuNode, path: [Int], siblings: [MenuNode])? {
        func search(_ siblings: [MenuNode], path: [Int]) -> (MenuNode, [Int], [MenuNode])? {
            for (index, node) in siblings.enumerated() {
                let itemPath = path + [index]
                if node.id == id { return (node, itemPath, siblings) }
                if case .group(_, let children) = node, let match = search(children, path: itemPath) { return match }
            }
            return nil
        }
        return search(nodes, path: [])
    }

    private static func fits(_ node: MenuNode, atDepth depth: Int) -> Bool {
        switch node {
        case .group(_, let children):
            return depth < maximumSubmenuDepth && children.allSatisfy { fits($0, atDepth: depth + 1) }
        case .action(_, .newFile):
            return depth < maximumSubmenuDepth
        default:
            return depth <= maximumSubmenuDepth
        }
    }

    private static func edit(_ nodes: inout [MenuNode], at parent: ArraySlice<Int>, _ change: (inout [MenuNode]) -> Void) {
        guard let index = parent.first else {
            change(&nodes)
            return
        }
        guard case let .group(properties, original) = nodes[index] else { return }
        var children = original
        edit(&children, at: parent.dropFirst(), change)
        nodes[index] = .group(properties, children: children)
    }
}
