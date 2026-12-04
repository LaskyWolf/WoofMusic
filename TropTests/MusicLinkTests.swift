import XCTest
@testable import TropLogic

/// Which shared links open in the app, and which may be sent to Odesli.
final class MusicLinkTests: XCTestCase {
    private let video = "dQw4w9WgXcQ"

    func testLinksParseByShape() {
        let cases: [(String, MusicLink?)] = [
            ("https://music.youtube.com/watch?v=dQw4w9WgXcQ", .song(videoId: "dQw4w9WgXcQ")),
            ("https://music.youtube.com/watch?v=dQw4w9WgXcQ&si=abc&list=RDAMVMdQw4w9WgXcQ", .song(videoId: "dQw4w9WgXcQ")),
            ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", .song(videoId: "dQw4w9WgXcQ")),
            ("https://m.youtube.com/watch?v=dQw4w9WgXcQ", .song(videoId: "dQw4w9WgXcQ")),
            ("http://youtube.com/watch?v=dQw4w9WgXcQ", .song(videoId: "dQw4w9WgXcQ")),
            ("HTTPS://MUSIC.YouTube.com/watch?v=dQw4w9WgXcQ", .song(videoId: "dQw4w9WgXcQ")),
            ("https://youtu.be/dQw4w9WgXcQ?si=abc", .song(videoId: "dQw4w9WgXcQ")),
            ("https://music.youtube.com/watch?list=PLabc-_1", .playlist(id: "PLabc-_1")),
            ("https://music.youtube.com/playlist?list=OLAK5uy_abc", .playlist(id: "OLAK5uy_abc")),
            ("https://youtube.com/playlist?list=PLabc&si=x", .playlist(id: "PLabc")),
            ("https://music.youtube.com/browse/VLPLabc", .playlist(id: "VLPLabc")),
            ("https://music.youtube.com/browse/MPREb_abc", .album(browseId: "MPREb_abc")),
            ("https://music.youtube.com/browse/UCabc", .artist(browseId: "UCabc")),
            ("https://music.youtube.com/browse/MPCHabc", .artist(browseId: "MPCHabc")),
            ("https://music.youtube.com/channel/UCabc", .artist(browseId: "UCabc")),
            ("https://music.youtube.com/browse/MPSPPLabc", .podcast(browseId: "MPSPPLabc")),
            ("https://youtube.com/shorts/dQw4w9WgXcQ", .song(videoId: "dQw4w9WgXcQ")),
            ("https://www.youtube.com/embed/dQw4w9WgXcQ?autoplay=1", .song(videoId: "dQw4w9WgXcQ")),
            ("https://www.youtube.com/live/dQw4w9WgXcQ", .song(videoId: "dQw4w9WgXcQ")),
            ("https://music.youtube.com/podcast/MPSPPLabc", .podcast(browseId: "MPSPPLabc")),
            ("https://music.youtube.com/", nil),
            ("https://music.youtube.com/watch", nil),
            ("https://music.youtube.com/watch?v=short", nil),
            ("https://music.youtube.com/watch?v=dQw4w9WgXc%0A", nil),
            ("https://music.youtube.com/playlist", nil),
            ("https://music.youtube.com/playlist?list=a/b", nil),
            ("https://music.youtube.com/browse/FEmusic_home", nil),
            ("https://music.youtube.com/browse/UCabc/extra", nil),
            ("https://youtube.com/shorts/dQw4w9WgXcQ/extra", nil),
            ("https://youtu.be/dQw4w9WgXcQ/extra", nil),
            ("https://youtu.be/", nil),
            ("https://evil.example/watch?v=dQw4w9WgXcQ", nil),
            ("https://music.youtube.com.evil.example/watch?v=dQw4w9WgXcQ", nil),
            ("ftp://youtube.com/watch?v=dQw4w9WgXcQ", nil),
            ("https://open.spotify.com/track/abc", nil),
            ("https://music.apple.com/album/abc", nil)
        ]
        for (link, want) in cases {
            XCTAssertEqual(MusicLink(link: URL(string: link)!), want, link)
        }
    }

    func testOpenURLWrapsALink() {
        let open = URL(string: "woofmusic://open?url=https%3A%2F%2Fmusic.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ%26list%3DPLabc")!
        XCTAssertEqual(MusicLink(openURL: open), .song(videoId: video))
        XCTAssertEqual(MusicLink.wrappedLink(in: open)?.absoluteString, "https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=PLabc")
        for empty in ["woofmusic://open", "woofmusic://open?url="] {
            XCTAssertNil(MusicLink(openURL: URL(string: empty)!))
            XCTAssertNil(MusicLink.wrappedLink(in: URL(string: empty)!))
        }
    }

    /// Only Spotify and Apple Music links may leave the iPhone for Odesli.
    func testOnlyStreamingLinksAreConvertible() {
        let cases: [(String, Bool)] = [
            ("https://open.spotify.com/track/abc?si=x", true),
            ("HTTPS://OPEN.SPOTIFY.COM/album/abc", true),
            ("https://music.apple.com/us/album/x/1?i=2", true),
            ("https://geo.music.apple.com/us/album/x/1", true),
            ("https://example.com/secret", false),
            ("https://open.spotify.com.evil.example/track/abc", false),
            ("https://apple.com/music", false),
            ("ftp://open.spotify.com/track/abc", false)
        ]
        for (link, want) in cases {
            XCTAssertEqual(MusicLink.isConvertible(URL(string: link)!), want, link)
        }
    }

    func testOdesliReplies() {
        let cases: [(String, MusicLink?)] = [
            (#"{"linksByPlatform":{"youtubeMusic":{"url":"https://music.youtube.com/watch?v=dQw4w9WgXcQ"},"youtube":{"url":"https://www.youtube.com/watch?v=aaaaaaaaaaa"}}}"#, .song(videoId: "dQw4w9WgXcQ")),
            (#"{"linksByPlatform":{"youtube":{"url":"https://www.youtube.com/watch?v=dQw4w9WgXcQ"}}}"#, .song(videoId: "dQw4w9WgXcQ")),
            (#"{"linksByPlatform":{"youtubeMusic":{"url":"https://music.youtube.com/playlist?list=OLAK5uy_abc"}}}"#, .playlist(id: "OLAK5uy_abc")),
            (#"{"linksByPlatform":{"youtubeMusic":{"url":"https://example.com/"},"youtube":{"url":"https://youtu.be/dQw4w9WgXcQ"}}}"#, .song(videoId: "dQw4w9WgXcQ")),
            (#"{"linksByPlatform":{"spotify":{"url":"https://open.spotify.com/track/abc"}}}"#, nil),
            (#"{"statusCode":404}"#, nil),
            (#"not json"#, nil)
        ]
        for (reply, want) in cases {
            XCTAssertEqual(MusicLink(odesliResponse: Data(reply.utf8)), want, reply)
        }
    }
}
