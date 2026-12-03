import XCTest
@testable import TropLogic

/// Which plays belong to a release: album id, single, credits, upload tags, album name, remix and other artist.
final class ReleaseMatchTests: XCTestCase {
    func testIncludes() {
        let single = ReleaseMatch(artist: "Mira Vale", title: "Night Drive (feat. Oto)", albumId: "MPREb_1")
        assert(single.includes(artists: "Someone", title: "Other", album: nil, albumId: "MPREb_1"))
        assert(single.includes(artists: "Mira Vale, Oto", title: "Night Drive", album: nil, albumId: nil))
        assert(single.includes(artists: "mira vale", title: "Night Drive [Official Video]", album: nil, albumId: nil))
        assert(single.includes(artists: "Mira Vale", title: "Opening", album: "Night Drive", albumId: "MPREb_2"))
        assert(!single.includes(artists: "Mira Vale", title: "Night Drive (Remix)", album: nil, albumId: nil))
        assert(!single.includes(artists: "Someone", title: "Night Drive", album: nil, albumId: nil))
        assert(!single.includes(artists: "", title: "", album: nil, albumId: nil))
        assert(!ReleaseMatch(artist: "", title: "Night Drive", albumId: "MPREb_1").includes(artists: "Mira Vale", title: "Night Drive", album: nil, albumId: nil))
        assert(!ReleaseMatch(artist: "Mira Vale", title: "???", albumId: "MPREb_1").includes(artists: "Mira Vale", title: "!!!", album: nil, albumId: nil))
    }
}
