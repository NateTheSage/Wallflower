import XCTest
import SwiftUI
@testable import UI

final class RecursiveViewTests: XCTestCase {
    private struct Node: Identifiable {
        let id: Int
        var children: [Node]?
    }

    private func makeView(_ nodes: [Node]) -> RecursiveView<[Node], Text> {
        RecursiveView(data: nodes, children: \.children) { Text("\($0.id)") }
    }

    func testRowsWithChildrenAreExpandable() {
        let tree = [Node(id: 1, children: [Node(id: 2, children: nil)]),
                    Node(id: 3, children: nil)]
        let view = makeView(tree)
        XCTAssertTrue(view.containsSub(tree[0]))
        XCTAssertFalse(view.containsSub(tree[1]))
    }

    func testAnEmptyChildListStillCountsAsChildren() {
        let node = Node(id: 1, children: [])
        XCTAssertTrue(makeView([node]).containsSub(node))
    }
}
