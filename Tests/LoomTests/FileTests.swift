import Foundation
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
    /// 48 by 32 pixels, blue at the left and red at the right.
    static let heic = """
        AAAAJGZ0eXBoZWljAAAAAG1pZjFNaVBybWlhZk1pSEJoZWljAAABhm1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAHBpY3QAAAAAAAAAAAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAA
        AAAAAAABAAAADHVybCAAAAABAAAADnBpdG0AAAAAAAEAAAAjaWluZgAAAAAAAQAAABVpbmZlAgAAAAABAABodmMxAAAAAOZpcHJwAAAAxWlwY28AAAATY29scm5jbHgAAgAC
        AAaAAAAADGNsbGkAywBAAAAAFGlzcGUAAAAAAAAAMAAAACAAAAAJaXJvdAAAAAAQcGl4aQAAAAADCAgIAAAAcWh2Y0MBA3AAAACwAAAAAAAe8AD8/fj4AAALA6AAAQAXQAEM
        Af//A3AAAAMAsAAAAwAAAwAecCShAAEAI0IBAQNwAAADALAAAAMAAAMAHqAUIEHBzCOIe5FlU3AgIGAIogABAAlEAcBhcshEU2QAAAAZaXBtYQAAAAAAAAABAAEGgQIDBYaE
        AAAAHmlsb2MAAAAARAAAAQABAAAAAQAAAboAAABJAAAAAW1kYXQAAAAAAAAAWQAAAEUoAa+jWSq0//3rf6Dp07/t0F+be+G0R/9ztV4w2P/lOrzEfioO3/zoeQ84r7/l5MY/
        qjo55q//idP//Jw13lE9okb5Rcw=
        """
    @Test func `a photo from a phone, on one core and on several`() async throws {
        let data = [UInt8](try #require(Data(base64Encoded: Self.heic, options: .ignoreUnknownCharacters)))
        let p = try #require(Photo(data: data)), q = try #require(await Photo.decoded(data))
        #expect(p.width == 48 && p.height == 32 && p.bitmap == q.bitmap)
        let left = Array(p.bitmap.pixels[0..<4]), right = Array(p.bitmap.pixels[47 * 4..<48 * 4])
        #expect(left[2] > 200 && left[0] < 60 && right[0] > 200 && right[2] < 60 && right[3] == 255)
    }
}
