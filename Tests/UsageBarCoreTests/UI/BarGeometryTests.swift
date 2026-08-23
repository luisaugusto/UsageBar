import CoreGraphics
import Testing
@testable import UsageBarCore

@Suite("Status bar geometry")
struct BarGeometryTests {
    @Test("Remaining fraction maps to track width")
    func mapsRemaining() {
        #expect(BarGeometry.fillWidth(trackWidth: 24, remaining: 1) == 24)
        #expect(BarGeometry.fillWidth(trackWidth: 24, remaining: 0.5) == 12)
        #expect(BarGeometry.fillWidth(trackWidth: 24, remaining: 0) == 0)
    }

    @Test("Unknown and out-of-range values are safe")
    func clampsValues() {
        #expect(BarGeometry.fillWidth(trackWidth: 24, remaining: nil) == 0)
        #expect(BarGeometry.fillWidth(trackWidth: 24, remaining: 2) == 24)
        #expect(BarGeometry.fillWidth(trackWidth: 24, remaining: -1) == 0)
    }
}
