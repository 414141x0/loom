import ImageCodecs
@testable import Loom
import LoomFoundation
import LoomSystem
import Raster
import Testing

struct FileTests {
    @Test func `files are written and read`() {
        let path = Files.temporaryFolder + "loom-test-\(Process.id)", all = (0..<100_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }
        #expect(Files.write(all, to: path) && Files.read(path) == all)
        #expect(Files.write([1, 2], to: path) && Files.read(path) == [1, 2])
        Files.remove(path)
        #expect(Files.read(path) == nil && !Files.write([1], to: "/nowhere/at all") && Files.resource("nothing.png") == nil)
    }
    @Test func `search doesn't care for capitals`() {
        #expect("Feathered Friends".matches(search: "FRI") && "Straße Ägypten".matches(search: "äg") && "a".matches(search: "") && !"Calm Palms".matches(search: "chirp"))
    }
    /// The corner that was at the top left is where the camera's position puts it.
    @Test(arguments: [(1, 0, 0), (2, 2, 0), (3, 2, 1), (4, 0, 1), (5, 0, 0), (6, 1, 0), (7, 1, 2), (8, 0, 2)]) func `photos stand upright`(_ o: Int, _ x: Int, _ y: Int) throws {
        var info = ImageInfo()
        info.orientation = o
        var pixels = [UInt8](repeating: 255, count: 24)
        pixels.replaceSubrange(0..<3, with: [0, 0, 0])
        let p = try #require(Photo(data: PNG.encode(Bitmap(width: 3, height: 2, pixels: pixels), info)))
        #expect(p.width == (o > 4 ? 2 : 3) && p.height == (o > 4 ? 3 : 2))
        #expect(p.bitmap.pixels.indices.filter { p.bitmap.pixels[$0] == 0 }.first == (y * p.width + x) * 4)
        #expect(Photo(data: [1, 2, 3]) == nil)
    }
}
