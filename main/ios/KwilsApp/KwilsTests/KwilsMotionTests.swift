import Foundation
import SwiftUI
import XCTest
@testable import Kwils

final class KwilsMotionTests: XCTestCase {
    // MARK: - 1. Unified Easing & Spring Tokens Parity with Web lib/motion.ts

    func testBezierEasingTokensMatchAppleCurvesAndRemainMonotonic() {
        XCTAssertEqual(KwilsMotion.appleEaseSpec.c0x, 0.32, accuracy: 0.0001)
        XCTAssertEqual(KwilsMotion.appleEaseSpec.c0y, 0.72, accuracy: 0.0001)
        XCTAssertEqual(KwilsMotion.appleEaseSpec.c1x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(KwilsMotion.appleEaseSpec.c1y, 1.0, accuracy: 0.0001)

        XCTAssertEqual(KwilsMotion.appleEaseSoftSpec.c0x, 0.22, accuracy: 0.0001)
        XCTAssertEqual(KwilsMotion.appleEaseSoftSpec.c0y, 1.0, accuracy: 0.0001)
        XCTAssertEqual(KwilsMotion.appleEaseSoftSpec.c1x, 0.36, accuracy: 0.0001)
        XCTAssertEqual(KwilsMotion.appleEaseSoftSpec.c1y, 1.0, accuracy: 0.0001)

        for spec in [KwilsMotion.appleEaseSpec, KwilsMotion.appleEaseSoftSpec] {
            XCTAssertEqual(spec.evaluateY(atProgress: 0), 0, accuracy: 0.0001)
            XCTAssertEqual(spec.evaluateY(atProgress: 1), 1, accuracy: 0.0001)

            // Apple curves start decisively: already > 50% displacement by u = 0.35
            XCTAssertGreaterThan(spec.evaluateY(atProgress: 0.35), 0.55)

            var previous = 0.0
            for step in 1...20 {
                let progress = Double(step) / 20.0
                let current = spec.evaluateY(atProgress: progress)
                XCTAssertGreaterThanOrEqual(current + 0.00001, previous)
                previous = current
            }
        }
    }

    func testSpringTokensMatchDesignSystemPhysicsAndDampingProfiles() {
        XCTAssertEqual(KwilsMotion.springLayoutSpec, KwilsSpringSpec(mass: 0.9, stiffness: 260, damping: 30))
        XCTAssertEqual(KwilsMotion.springPressSpec, KwilsSpringSpec(mass: 0.8, stiffness: 420, damping: 32))
        XCTAssertEqual(KwilsMotion.springPillSpec, KwilsSpringSpec(mass: 0.9, stiffness: 380, damping: 34))
        XCTAssertEqual(KwilsMotion.springToggleBounceSpec, KwilsSpringSpec(mass: 0.75, stiffness: 460, damping: 24))
        XCTAssertEqual(KwilsMotion.springDragSpec, KwilsSpringSpec(mass: 0.85, stiffness: 340, damping: 28))

        // Toggle bounce is intentionally crisp & underdamped for tactile rebound without excessive oscillation
        XCTAssertTrue(KwilsMotion.springToggleBounceSpec.isUnderdamped)
        XCTAssertGreaterThan(KwilsMotion.springToggleBounceSpec.dampingRatio, 0.55)
        XCTAssertLessThan(KwilsMotion.springToggleBounceSpec.dampingRatio, 0.75)

        // Layout, press, pill, and drag springs remain controlled (0.75 <= zeta <= 1.05)
        for spec in [
            KwilsMotion.springLayoutSpec,
            KwilsMotion.springPressSpec,
            KwilsMotion.springPillSpec,
            KwilsMotion.springDragSpec
        ] {
            XCTAssertGreaterThan(spec.dampingRatio, 0.75)
            XCTAssertLessThan(spec.dampingRatio, 1.05)
        }
    }

    // MARK: - 2. Accessibility Reduce Motion Resolution

    func testReduceMotionDisablesAnimationsWhilePreservingStateMutations() {
        XCTAssertNotNil(KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: false))
        XCTAssertNil(KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: true))
        XCTAssertNil(KwilsMotion.resolve(KwilsMotion.appleEase, reduceMotion: true))

        var expanded = false
        KwilsMotion.perform(KwilsMotion.springLayout, reduceMotion: true) {
            expanded = true
        }
        XCTAssertTrue(expanded)

        KwilsMotion.perform(KwilsMotion.springToggleBounce, reduceMotion: false) {
            expanded = false
        }
        XCTAssertFalse(expanded)
    }

    // MARK: - 3. Score Numeric Rolling Direction (Point Scored vs Undo)

    func testScoreRollStateTracksCountUpOnPointAndCountDownOnUndo() {
        let start = KwilsScoreRollState(initialValue: 19)
        XCTAssertEqual(start.delta, 0)
        XCTAssertEqual(start.direction, .unchanged)
        XCTAssertFalse(start.countsDown)

        // Game point 19 -> 20 rolls upward
        let gamePoint = start.advancing(to: 20)
        XCTAssertEqual(gamePoint.previousValue, 19)
        XCTAssertEqual(gamePoint.currentValue, 20)
        XCTAssertEqual(gamePoint.delta, 1)
        XCTAssertEqual(gamePoint.direction, .up)
        XCTAssertFalse(gamePoint.countsDown)

        // Undo 20 -> 19 rolls downward
        let undone = gamePoint.advancing(to: 19)
        XCTAssertEqual(undone.delta, -1)
        XCTAssertEqual(undone.direction, .down)
        XCTAssertTrue(undone.countsDown)

        // New game reset 21 -> 0 rolls downward cleanly
        let nextGameReset = KwilsScoreRollState(previousValue: 21, currentValue: 0)
        XCTAssertEqual(nextGameReset.direction, .down)
        XCTAssertTrue(nextGameReset.countsDown)
    }

    // MARK: - 4. Drag-to-Reorder & Accessible Step Reorder Engine

    private struct ClipStub: Identifiable, Equatable {
        let id: String
        let title: String
    }

    func testReorderEngineMovesDraggedClipAcrossNeighborsAndPreservesIdentity() {
        let clips = [
            ClipStub(id: "c1", title: "网前扑球"),
            ClipStub(id: "c2", title: "26拍多拍相持"),
            ClipStub(id: "c3", title: "跳杀斜线"),
            ClipStub(id: "c4", title: "赛点救球")
        ]

        // Drag c1 forward to c3's slot
        let draggedForward = KwilsReorderEngine.moveItem(in: clips, draggedID: "c1", targetID: "c3")
        XCTAssertEqual(draggedForward.map(\.id), ["c2", "c3", "c1", "c4"])

        // Drag c4 backward to first slot (c2)
        let draggedBackward = KwilsReorderEngine.moveItem(in: draggedForward, draggedID: "c4", targetID: "c2")
        XCTAssertEqual(draggedBackward.map(\.id), ["c4", "c2", "c3", "c1"])

        // Dragging onto self or unknown ID is a safe no-op
        XCTAssertEqual(KwilsReorderEngine.moveItem(in: clips, draggedID: "c2", targetID: "c2"), clips)
        XCTAssertEqual(KwilsReorderEngine.moveItem(in: clips, draggedID: "missing", targetID: "c2"), clips)
        XCTAssertEqual(KwilsReorderEngine.moveItem(in: clips, draggedID: "c2", targetID: "missing"), clips)
    }

    func testReorderEngineStepOffsetSupportsVoiceOverButtonsAndClampsBounds() {
        let clips = [
            ClipStub(id: "c1", title: "第一球"),
            ClipStub(id: "c2", title: "第二球"),
            ClipStub(id: "c3", title: "第三球")
        ]

        XCTAssertFalse(KwilsReorderEngine.canMove(in: clips, id: "c1", delta: -1))
        XCTAssertTrue(KwilsReorderEngine.canMove(in: clips, id: "c1", delta: 1))
        XCTAssertTrue(KwilsReorderEngine.canMove(in: clips, id: "c3", delta: -1))
        XCTAssertFalse(KwilsReorderEngine.canMove(in: clips, id: "c3", delta: 1))

        // Out-of-bounds move at head/tail stays unchanged
        XCTAssertEqual(KwilsReorderEngine.moveByOffset(in: clips, id: "c1", delta: -1), clips)
        XCTAssertEqual(KwilsReorderEngine.moveByOffset(in: clips, id: "c3", delta: 1), clips)

        // Valid accessible move +1 and -1 round-trips
        let movedDown = KwilsReorderEngine.moveByOffset(in: clips, id: "c1", delta: 1)
        XCTAssertEqual(movedDown.map(\.id), ["c2", "c1", "c3"])

        let movedBackUp = KwilsReorderEngine.moveByOffset(in: movedDown, id: "c1", delta: -1)
        XCTAssertEqual(movedBackUp, clips)
    }
}
