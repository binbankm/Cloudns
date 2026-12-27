//
//  Round2Tests.swift
//  CloudnsTests
//
//  Shared components and batch 2 pages (dashboard, zone detail, tools).
//

@testable import Cloudns
import Foundation
import Testing

// MARK: - Status ratings

@Suite("Status Rating Tests")
struct StatusRatingTests {
    @Test("Higher-is-better thresholds")
    func testHigherIsBetter() {
        #expect(StatusTone.rating(100, successAtLeast: 100, warningAtLeast: 50) == .success)
        #expect(StatusTone.rating(99, successAtLeast: 100, warningAtLeast: 50) == .warning)
        #expect(StatusTone.rating(50, successAtLeast: 100, warningAtLeast: 50) == .warning)
        #expect(StatusTone.rating(49.9, successAtLeast: 100, warningAtLeast: 50) == .error)
    }

    @Test("Lower-is-better thresholds")
    func testLowerIsBetter() {
        #expect(StatusTone.rating(10, successBelow: 50, warningBelow: 120) == .success)
        #expect(StatusTone.rating(50, successBelow: 50, warningBelow: 120) == .warning)
        #expect(StatusTone.rating(119.9, successBelow: 50, warningBelow: 120) == .warning)
        #expect(StatusTone.rating(120, successBelow: 50, warningBelow: 120) == .error)
    }

    @Test("Only status badges carry a glyph")
    func testBadgeGlyph() {
        #expect(BadgeTone.success.statusSymbol == StatusTone.success.symbol)
        #expect(BadgeTone.accent.statusSymbol == nil)
        #expect(BadgeTone.neutral.statusSymbol == nil)
    }
}
