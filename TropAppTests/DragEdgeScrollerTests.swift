import UIKit
import XCTest
@testable import Trop

@MainActor
final class DragEdgeScrollerTests: XCTestCase {
    private let source = Rows()

    private final class Rows: NSObject, UICollectionViewDataSource {
        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 200 }
        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            collectionView.dequeueReusableCell(withReuseIdentifier: "row", for: indexPath)
        }
    }

    func testARowDraggedPastAnEdgeScrollsToTheEndOfTheList() {
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 300, height: 60)
        let list = UICollectionView(frame: CGRect(x: 0, y: 0, width: 300, height: 600), collectionViewLayout: layout)
        list.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "row")
        list.dataSource = source
        list.contentInset = UIEdgeInsets(top: 100, left: 0, bottom: 80, right: 0)
        list.layoutIfNeeded()
        list.contentOffset.y = 5000
        let scroller = DragEdgeScroller()

        scroller.step(list, fingerY: 300, seconds: 0.1)
        XCTAssertEqual(list.contentOffset.y, 5000, "a row in the middle doesn't scroll")

        for _ in 0..<200 { scroller.step(list, fingerY: -40, seconds: 0.1) }
        XCTAssertEqual(list.contentOffset.y, -100, "above the screen it scrolls to the first song")

        for _ in 0..<200 { scroller.step(list, fingerY: 590, seconds: 0.1) }
        XCTAssertEqual(list.contentOffset.y, list.contentSize.height + 80 - 600, "over the bottom bar it scrolls to the last song")
    }

    func testItLeavesTheListAloneWhileItScrollsOnItsOwn() {
        let list = UICollectionView(frame: CGRect(x: 0, y: 0, width: 300, height: 600), collectionViewLayout: UICollectionViewFlowLayout())
        list.contentSize = CGSize(width: 300, height: 9000)
        let scroller = DragEdgeScroller()
        list.contentOffset.y = 3000
        scroller.step(list, fingerY: 300, seconds: 0.1)
        list.contentOffset.y = 2900
        scroller.step(list, fingerY: -10, seconds: 0.1)
        XCTAssertEqual(list.contentOffset.y, 2900)
    }
}
