import HarnessProtocol
import Testing

struct BoundedIntegerTests {
    @Test(arguments: [
        (0, 0), (2.9, 2), (-2.9, -2), (.nan, 0), (.infinity, Int(Int32.max)), (-.infinity, Int(Int32.min)), (1e300, Int(Int32.max)),
        (-1e300, Int(Int32.min)), (2_147_483_648, Int(Int32.max)), (-2_147_483_649, Int(Int32.min)), (2_147_483_647, Int(Int32.max)),
    ] as [(Double, Int)])
    func aNumberIsKeptWithin32Bits(number: Double, kept: Int) {
        #expect(Int(bounded: number) == kept)
        #expect(Int32(bounded: number) == Int32(kept))
        #expect(UInt32(bounded: number) == UInt32(max(kept, 0)))
    }
}
