import HarnessProtocol
import Testing

struct DecimalTextTests {
    @Test func matchesPrintfsFixedPoint() {
        #expect(0.0.fixed(1) == "0.0")
        #expect(1.25.fixed(1) == "1.2")
        #expect(1.35.fixed(1) == "1.4")
        #expect(0.04.fixed(1) == "0.0")
        #expect(12.5.fixed(2) == "12.50")
        #expect(3.007.fixed(2) == "3.01")
        #expect((-2.25).fixed(1) == "-2.2")
        #expect((-0.01).fixed(1) == "0.0")
        #expect(7.6.fixed(0) == "8")
    }

    @Test func whatBinaryArithmeticLeavesOverDoesNotShow() {
        #expect(0.7999999999999999.plain == "0.8")
        #expect((0.1 + 0.2).plain == "0.3")
        #expect(Double(Float(0.3)).plain == "0.3" && Double(Float(0.7)).plain == "0.7" && 0.5.plain == "0.5")
        #expect(2.9999999999999996.plain == "3")
        #expect(50.0.plain == "50" && (-0.0).plain == "0")
        #expect(0.123456.plain == "0.123456" && (-12.5).plain == "-12.5")
        #expect(787654321.5.plain == "787654321.5")
        #expect(Double.infinity.plain == "inf")
    }
}
