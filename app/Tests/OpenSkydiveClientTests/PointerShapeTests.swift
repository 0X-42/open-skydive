import SwiftUI
import Testing
@testable import OpenSkydiveClient

@Suite struct PointerShapeTests {
    @Test func tipMatchesTheActionPoint() {
        let bounds = CGRect(x: 0, y: 0, width: 28, height: 28)
        let pointer = PointerShape().path(in: bounds)
        #expect(pointer.boundingRect.origin == Theme.Buddy.tip)
        #expect(pointer.contains(CGPoint(x: 6, y: 6)))
        #expect(!pointer.contains(CGPoint(x: 1, y: 1)))
    }

    @Test func diagonalHandleKeepsBothNotchesClear() {
        let bounds = CGRect(origin: .zero, size: CGSize(width: Theme.Buddy.size, height: Theme.Buddy.size))
        let pointer = PointerShape().path(in: bounds)
        #expect(pointer.contains(CGPoint(x: 22, y: 22)))
        #expect(!pointer.contains(CGPoint(x: 20, y: 15)))
        #expect(!pointer.contains(CGPoint(x: 15, y: 20)))
    }

    @Test func pointerStaysInsideANonSquarePreview() {
        let bounds = CGRect(x: 10, y: 20, width: 84, height: 56)
        let pointer = PointerShape().path(in: bounds)
        #expect(bounds.contains(pointer.boundingRect))
        #expect(pointer.boundingRect.origin == CGPoint(x: 30, y: 26))
    }
}
