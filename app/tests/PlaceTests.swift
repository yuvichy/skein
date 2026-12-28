import AppKit

private let outside = ScreenFacts(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), visible: CGRect(x: 0, y: 60, width: 2560, height: 1355), top: 0, left: nil, right: nil, scale: 1)

@MainActor let placeTests: [Test] = [
    ("the MacBook's own screen", {
        let p = Place(Render.macBook), o = p.origin
        same(p.band, 33)
        // In points of the screen
        same([p.camera.lowerBound + o, p.camera.upperBound + o], [663, 848])
        same([p.black.lowerBound + o, p.black.upperBound + o], [505, 1006])
        same([p.sheet.lowerBound + o, p.sheet.upperBound + o], [235.5, 1275.5])
        same([p.left.x + o, p.left.width, p.right.x + o, p.right.width], [267.5, 544, 859.5, 384])
        same(p.lowest, 958)
    }),
    ("a window is placed from the top of its screen", {
        let p = Place(Render.macBook)
        same(p.onScreen(CGRect(x: 0, y: 0, width: 10, height: 33)), CGRect(x: p.origin, y: 949, width: 10, height: 33))
        same(p.inWindow(CGPoint(x: p.origin + 5, y: 980)), CGPoint(x: 5, y: 2))
        // A second screen above and left of the first one.
        var far = Render.macBook
        (far.frame, far.visible) = (CGRect(x: -1512, y: 300, width: 1512, height: 982), CGRect(x: -1512, y: 300, width: 1512, height: 949))
        (far.left, far.right) = (CGRect(x: -1512, y: 1250, width: 663, height: 32), CGRect(x: -664, y: 1250, width: 664, height: 32))
        let q = Place(far)
        same(q.camera, p.camera)
        same(q.onScreen(CGRect(x: 0, y: 0, width: 10, height: 33)), CGRect(x: -1512 + p.origin, y: 1249, width: 10, height: 33))
    }),
    ("the notch wins over an outside screen, also when that is the main one", {
        same(Place.choose([outside, Render.macBook]), Render.macBook)
        same(Place.choose([outside]), outside)       // the lid is closed
        same(Place.choose([]), nil)
    }),
    ("a screen without a notch has the strip in its middle", {
        let p = Place(outside)
        check(!p.hasNotch)
        same(p.band, 25)
        same(p.camera.lowerBound + p.origin, 1280)
        same([p.black.lowerBound + p.origin, p.black.upperBound + p.origin], [1030, 1530])
        same((p.sheet.lowerBound + p.sheet.upperBound) / 2 + p.origin, 1280)
    }),
    ("another resolution of the same screen", {
        // "Larger text": 1147 x 745
        let s = Render.macBook(1147, 745)
        let p = Place(s)
        same(p.sheet.upperBound - p.sheet.lowerBound, 1040)
        check(p.sheet.lowerBound + p.origin >= 16 && p.sheet.upperBound + p.origin <= 1147 - 16)
        // The smallest one: the columns give way, the gutter and the margins stay.
        let tiny = Render.macBook(1024, 665)
        let t = Place(tiny)
        same(t.sheet.upperBound - t.sheet.lowerBound, 992)
        same(t.right.x - t.left.x - t.left.width, 48)
        same(t.sheet.upperBound - t.right.x - t.right.width, 32)
        for s in Scenes.all where !s.isClosed {
            let m = Render.model(s.name, material: .blend, screen: tiny)!
            guard let sheet = m.scene!.sheet, let f = m.stage.sheetFrame else { check(["ask-answered", "own-allowed"].contains(s.name), "\(s.name) is closed"); continue }
            check(sheet.height + t.band <= 665 - 24 && f.maxY <= 665 - 24 + 0.5, "\(s.name) reaches \(f.maxY)")
        }
    }),
    ("a hidden menu bar and full screen", {
        var s = Render.macBook
        s.visible = s.frame
        same(Place(s).band, 33)
        check(Place.shows(s, isFullScreen: true))          // beside a notch the band is black and free
        check(!Place.shows(outside, isFullScreen: true))   // elsewhere it is part of the picture
        check(Place.shows(outside, isFullScreen: false))
        var hidden = outside
        hidden.visible = hidden.frame
        check(!Place.shows(hidden, isFullScreen: false))
    }),
]
