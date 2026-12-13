// Builds the app icon for one Bible in the family: the word "Bible" in the app's language above an
// open book, the year of that Bible below it, and the word being read aloud marked in red.
// Everything is the same from app to app except the word and the year; each is one layer.
//
// It writes an Icon Composer document (layers as SVG outlines) and a flat 1024 px PNG, and, when
// asked, the Android adaptive icon and the 512 px Play icon.
//
// Run from the repo root. The English app, everything at once:
//   swift tools/make_app_icon.swift --word BIBLE --year 1599 --out docs/icon/family/en-1599 \
//       --icon Geneva/AppIcon.icon --artwork Geneva/Resources/NowPlayingArtwork.png \
//       --android android/app/src/main/res --play docs/store/play/graphics/icon-512.png
// Options:
//   --word BIBLE      the word, in capitals (default BIBLE)
//   --year 1599       the year (default 1599)
//   --out <dir>       where AppIcon.icon and flat-1024.png go (default docs/icon/family/<word>-<year>)
//   --icon <path>     also write the Icon Composer document here (the one the Xcode project uses)
//   --artwork <png>   also write the flat 1024 px PNG here: the picture the lock screen shows while
//                     listening. It has to be an ordinary image; UIKit cannot load an Icon Composer
//                     icon by name (UIImage(named: "AppIcon") raises an exception on iOS 26 and later).
//   --android <res>   also write the adaptive icon (background, foreground, monochrome) into this res folder
//   --play <png>      also write the 512 px Play icon here
//   --large-screens <xcassets>
//                     also write an asset catalog with the layered icons Apple TV and Apple Vision Pro
//                     take (Icon Composer documents do not build for them): the tvOS "App Icon & Top
//                     Shelf Image" brand assets (three parallax layers, and the Top Shelf images) and
//                     the visionOS "AppIcon" solid image stack (three layers)
//   --font <ttf>      typeface (default tools/fonts/EBGaramond-Bold.ttf, SIL Open Font License; see
//                     tools/fonts/OFL.txt). The letters are converted to outlines; no font is shipped.
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: Arguments

var options: [String: String] = [:]
do {
    var args = Array(CommandLine.arguments.dropFirst())
    while !args.isEmpty {
        let key = args.removeFirst()
        guard key.hasPrefix("--"), !args.isEmpty else { fatalError("Unexpected argument \(key)") }
        options[String(key.dropFirst(2))] = args.removeFirst()
    }
}
let word = options["word"] ?? "BIBLE"
let year = options["year"] ?? "1599"
let outDir = URL(fileURLWithPath: options["out"] ?? "docs/icon/family/\(word)-\(year)")
let fontURL = URL(fileURLWithPath: options["font"] ?? "tools/fonts/EBGaramond-Bold.ttf")

// MARK: Colours

let groundTop: UInt32 = 0x1D1B1C      // background gradient, top
let groundBottom: UInt32 = 0x0A0A0C   // background gradient, bottom
let gold: UInt32 = 0xC9A45C           // the app's accent
let goldLight: UInt32 = 0xD6B56F      // top of the pages where a flat render shades them
let goldDeep: UInt32 = 0xBE9950       // bottom of the pages there
let bronze: UInt32 = 0x8A6A33         // the block of the book behind the pages
let rubric: UInt32 = 0xB23226         // the red of a rubric, for the word being read

func cg(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
func hexString(_ hex: UInt32) -> String { String(format: "#%06X", hex) }
func srgbString(_ hex: UInt32) -> String {
    String(format: "srgb:%.5f,%.5f,%.5f,1.00000", Double((hex >> 16) & 0xFF) / 255,
           Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
}

// MARK: Geometry helpers. All coordinates are in a 1024 square with y pointing down, as in SVG.

let canvas: CGFloat = 1024
let cx: CGFloat = 512

struct Cubic {
    var p0, p1, p2, p3: CGPoint
    func split(_ t: CGFloat) -> (Cubic, Cubic) {
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        let a = mix(p0, p1), b = mix(p1, p2), c = mix(p2, p3)
        let d = mix(a, b), e = mix(b, c), f = mix(d, e)
        return (Cubic(p0: p0, p1: a, p2: d, p3: f), Cubic(p0: f, p1: e, p2: c, p3: p3))
    }
    /// The part of the curve between two parameters.
    func sub(_ t0: CGFloat, _ t1: CGFloat) -> Cubic {
        let tail = split(t0).1
        return tail.split((t1 - t0) / (1 - t0)).0
    }
    func moved(dx: CGFloat = 0, dy: CGFloat = 0) -> Cubic {
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + dx, y: p.y + dy) }
        return Cubic(p0: m(p0), p1: m(p1), p2: m(p2), p3: m(p3))
    }
    var path: CGPath {
        let p = CGMutablePath()
        p.move(to: p0)
        p.addCurve(to: p3, control1: p1, control2: p2)
        return p
    }
}

/// The outline of a stroke with round ends.
func stroke(_ path: CGPath, width: CGFloat) -> CGPath {
    path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4).normalized(using: .winding)
}
/// Grows a shape by `r` on every side, which also rounds its corners.
func grow(_ path: CGPath, by r: CGFloat) -> CGPath {
    path.union(stroke(path, width: 2 * r), using: .winding)
}
func mirrored(_ path: CGPath) -> CGPath {
    var t = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * cx, ty: 0)
    return path.copy(using: &t)!
}
func moved(_ path: CGPath, dx: CGFloat = 0, dy: CGFloat = 0) -> CGPath {
    var t = CGAffineTransform(translationX: dx, y: dy)
    return path.copy(using: &t)!
}

/// SVG path data, which is also what an Android vector drawable takes.
func pathData(_ path: CGPath) -> String {
    func n(_ v: CGFloat) -> String {
        var s = String(format: "%.2f", Double(v))
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }
    func p(_ pt: CGPoint) -> String { "\(n(pt.x)),\(n(pt.y))" }
    var out: [String] = []
    path.applyWithBlock { e in
        let pts = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint: out.append("M\(p(pts[0]))")
        case .addLineToPoint: out.append("L\(p(pts[0]))")
        case .addQuadCurveToPoint: out.append("Q\(p(pts[0])) \(p(pts[1]))")
        case .addCurveToPoint: out.append("C\(p(pts[0])) \(p(pts[1])) \(p(pts[2]))")
        case .closeSubpath: out.append("Z")
        @unknown default: break
        }
    }
    return out.joined(separator: " ")
}

// MARK: Type, as outlines

/// One line of type as outlines, its left edge at x = 0 and its baseline at y = 0. `weight` thickens
/// it a touch so the thin strokes survive small sizes.
func outline(_ text: String, size: CGFloat, tracking: CGFloat, weight: CGFloat) -> CGPath {
    guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor],
          let descriptor = descriptors.first else { fatalError("Could not read the font at \(fontURL.path)") }
    let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTKernAttributeName as String): tracking,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    let shapes = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        // If the typeface lacks a letter, the system quietly borrows another face. Refuse that.
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
        guard CTFontCopyPostScriptName(runFont) == CTFontCopyPostScriptName(font) else {
            fatalError("The typeface has no glyph for part of \(text)")
        }
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
        for (glyph, position) in zip(glyphs, positions) {
            // Glyph outlines have y up; flip them onto the baseline.
            let t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: -position.y)
            if let shape = CTFontCreatePathForGlyph(font, glyph, nil) { shapes.addPath(shape, transform: t) }
        }
    }
    var solid = shapes.normalized(using: .winding)
    if weight > 0 { solid = grow(solid, by: weight) }
    return moved(solid, dx: -solid.boundingBoxOfPath.minX)
}
/// Type centred on `centre`, sitting on `baseline`.
func set(_ type: CGPath, centre: CGFloat, baseline: CGFloat) -> CGPath {
    moved(type, dx: centre - type.boundingBoxOfPath.midX, dy: baseline)
}

// MARK: Layers

struct Layer {
    var name: String
    var path: CGPath
    var color: UInt32
    var glass = true             // Liquid Glass highlights and shadow; off for small shapes, which it blurs
    var sheen = false            // shade the colour from light to deep, top to bottom
    var mono: Double             // grey level in the clear and tinted appearances and on Android's themed icon
}

/// The open book: two pages with lines of text cut through them, the block of the book behind, and
/// the word being read aloud. `top` is where the page meets the spine. Front first.
func openBook(top: CGFloat) -> [Layer] {
    let inner: CGFloat = 13, outer: CGFloat = 318     // half-widths from the spine, before rounding
    let height: CGFloat = 352, lift: CGFloat = 36     // page height; how far the outer corner sits above the spine
    let r: CGFloat = 9                                // corner rounding
    // Top edge of the right page: climbs out of the gutter, crests, and settles toward the fore-edge.
    let edge = Cubic(p0: CGPoint(x: cx + inner, y: top), p1: CGPoint(x: cx + inner + 58, y: top - 46),
                     p2: CGPoint(x: cx + inner + 190, y: top - lift - 30), p3: CGPoint(x: cx + outer, y: top - lift))
    func leaf(_ e: Cubic, height: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let b = e.moved(dy: height)
        p.move(to: e.p0)
        p.addCurve(to: e.p3, control1: e.p1, control2: e.p2)
        p.addLine(to: b.p3)
        p.addCurve(to: b.p0, control1: b.p2, control2: b.p1)
        p.closeSubpath()
        return p
    }
    let right = grow(leaf(edge, height: height), by: r)
    var pages = right.union(mirrored(right), using: .winding)

    // Lines of text follow the page. Three to a page, thick enough to hold at small sizes.
    let lineWidth: CGFloat = 23
    let t0: CGFloat = 0.21, t1: CGFloat = 0.85
    var lines = CGMutablePath() as CGPath
    var spoken = CGMutablePath() as CGPath
    for i in 0..<3 {
        let row = edge.moved(dy: 92 + CGFloat(i) * 86)
        let left = mirrored(stroke(row.sub(t0, t1).path, width: lineWidth))
        let right: CGPath
        if i == 1 {
            // The word being read aloud ends the middle line on the right page.
            let start: CGFloat = 0.56, gap: CGFloat = 0.10
            right = stroke(row.sub(t0, start - gap).path, width: lineWidth)
            spoken = stroke(row.sub(start, t1).path, width: 36)
        } else {
            // The last line stops short, as a paragraph does.
            right = stroke(row.sub(t0, i == 2 ? 0.56 : t1).path, width: lineWidth)
        }
        lines = lines.union(left, using: .winding).union(right, using: .winding)
    }
    pages = pages.subtracting(lines, using: .winding)

    // The block behind: a little wider, set lower, and joined across the spine.
    let blockEdge = Cubic(p0: CGPoint(x: cx, y: top + 6), p1: edge.p1, p2: edge.p2, p3: CGPoint(x: cx + outer + 16, y: top - lift + 8))
    let blockRight = grow(leaf(blockEdge, height: height + 22), by: r)
    let block = blockRight.union(mirrored(blockRight), using: .winding).subtracting(lines, using: .winding)

    return [Layer(name: "spoken", path: spoken, color: rubric, glass: false, mono: 0.55),
            Layer(name: "pages", path: pages, color: gold, sheen: true, mono: 1),
            Layer(name: "block", path: block, color: bronze, mono: 0.6)]
}

// The word above the book and the year below it, both in the bold at one size. The year sits on the
// same baseline whatever its digits, so every app in the family lines up.
let typeSize: CGFloat = 124, above: CGFloat = 36, below: CGFloat = 26
func bold(_ text: String, tracking: CGFloat) -> CGPath { outline(text, size: typeSize, tracking: tracking, weight: 0.8) }
let capHeight = bold("B", tracking: 0).boundingBoxOfPath.height
let figureHeight = bold("8", tracking: 0).boundingBoxOfPath.height      // the tallest old-style figures
let figureDepth = bold("9", tracking: 0).boundingBoxOfPath.maxY          // how far 3, 4, 5, 7 and 9 hang

var book = openBook(top: 290)
let bookBox = book.map { $0.path.boundingBoxOfPath }.reduce(CGRect.null) { $0.union($1) }
// Stack word, book and year, then centre the stack on the canvas (a touch high, where it looks centred).
let stack = capHeight + above + bookBox.height + below + figureHeight + figureDepth
let stackTop = (canvas - stack) / 2 - 4
let bookTop = stackTop + capHeight + above
book = book.map { var l = $0; l.path = moved(l.path, dy: bookTop - bookBox.minY); return l }
let title = Layer(name: "title", path: set(bold(word, tracking: 20), centre: cx, baseline: stackTop + capHeight),
                  color: gold, glass: false, mono: 1)
let digits = Layer(name: "year", path: set(bold(year, tracking: 12), centre: cx, baseline: bookTop + bookBox.height + below + figureHeight),
                   color: gold, glass: false, mono: 1)

struct Group {
    var name: String
    var layers: [Layer]          // front first
    var shadow: Double
    var specular: Bool
}
let groups = [Group(name: "Type", layers: [title, digits], shadow: 0, specular: false),
              Group(name: "Book", layers: book, shadow: 0.5, specular: true)]     // front first
let backToFront = Array(groups.reversed().flatMap { $0.layers.reversed() })

let fm = FileManager.default
func write(_ text: String, to url: URL) {
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! text.write(to: url, atomically: true, encoding: .utf8)
}

// MARK: The Icon Composer document

func writeIconDocument(to iconDir: URL) {
    let assetsDir = iconDir.appendingPathComponent("Assets")
    try? fm.removeItem(at: iconDir)
    try! fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
    // Number the files back to front, as Apple's guide asks, so they sort in drawing order.
    var number = backToFront.count
    var groupJSON: [[String: Any]] = []
    for group in groups {
        var layerJSON: [[String: Any]] = []
        for layer in group.layers {
            let file = "\(number)-\(layer.name).svg"
            number -= 1
            write("""
                <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
                  <path fill="\(hexString(layer.color))" fill-rule="evenodd" d="\(pathData(layer.path))"/>
                </svg>

                """, to: assetsDir.appendingPathComponent(file))
            var entry: [String: Any] = ["image-name": file, "name": layer.name]
            if !layer.glass { entry["glass"] = false }
            // Fill: the SVG's own colour unless stated. "tinted" covers the clear and tinted appearances.
            var fills: [[String: Any]] = []
            if layer.sheen { fills.append(["value": ["automatic-gradient": srgbString(layer.color)]]) }
            fills.append(["appearance": "tinted",
                          "value": ["solid": String(format: "srgb:%.5f,%.5f,%.5f,1.00000", layer.mono, layer.mono, layer.mono)]])
            entry["fill-specializations"] = fills
            layerJSON.append(entry)
        }
        groupJSON.append([
            "name": group.name,
            "layers": layerJSON,
            "lighting": "individual",
            "shadow": ["kind": group.shadow > 0 ? "neutral" : "none", "opacity": group.shadow],
            "specular": group.specular,
            "translucency": ["enabled": false, "value": 0.5],
        ])
    }
    let document: [String: Any] = [
        "fill": ["linear-gradient": [srgbString(groundTop), srgbString(groundBottom)]],
        "groups": groupJSON,
        "supported-platforms": ["squares": "shared"],
    ]
    let json = try! JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
    try! json.write(to: iconDir.appendingPathComponent("icon.json"))
    print("Wrote \(iconDir.path) (\(word) \(year))")
}

// MARK: Flat renders (no glass, no mask): what stores take

func flat(size: Int, to url: URL) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError("No drawing context") }
    let s = CGFloat(size) / canvas
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: s, y: -s)
    let sky = CGGradient(colorsSpace: space, colors: [cg(groundTop), cg(groundBottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: canvas), options: [])
    for layer in backToFront {
        ctx.addPath(layer.path)
        if layer.sheen {
            let box = layer.path.boundingBoxOfPath
            let shade = CGGradient(colorsSpace: space, colors: [cg(goldLight), cg(goldDeep)] as CFArray, locations: [0, 1])!
            ctx.saveGState()
            ctx.clip(using: .evenOdd)
            ctx.drawLinearGradient(shade, start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: [])
            ctx.restoreGState()
        } else {
            ctx.setFillColor(cg(layer.color))
            ctx.fillPath(using: .evenOdd)
        }
    }
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Could not create \(url.path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("Could not write \(url.path)") }
    print("Wrote \(url.path)")
}

// MARK: Apple TV and Apple Vision Pro: layered icons

/// The parts of the icon as separate layers, as tvOS and visionOS stack them: the ground at the
/// back, the open book in the middle, the word and the year in front.
enum Depth: String, CaseIterable { case front = "Front", middle = "Middle", back = "Back" }

func layers(_ depth: Depth) -> [Layer] {
    switch depth {
    case .front: [digits, title]
    case .middle: Array(book.reversed())
    case .back: []
    }
}

/// Draws one depth of the icon into a `width` × `height` pixel image: the 1024 design scaled to
/// `fill` of the height and centred. The back is the ground gradient, edge to edge and opaque.
func layered(_ depth: Depth, width: Int, height: Int, fill: CGFloat, to url: URL) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let alpha = depth == .back ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: alpha.rawValue) else { fatalError("No drawing context") }
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    if depth == .back {
        let sky = CGGradient(colorsSpace: space, colors: [cg(groundTop), cg(groundBottom)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: CGFloat(height)), options: [])
    }
    let s = CGFloat(height) * fill / canvas
    ctx.translateBy(x: (CGFloat(width) - canvas * s) / 2, y: (CGFloat(height) - canvas * s) / 2)
    ctx.scaleBy(x: s, y: s)
    let space2 = space
    for layer in layers(depth) {
        ctx.addPath(layer.path)
        if layer.sheen {
            let box = layer.path.boundingBoxOfPath
            let shade = CGGradient(colorsSpace: space2, colors: [cg(goldLight), cg(goldDeep)] as CFArray, locations: [0, 1])!
            ctx.saveGState()
            ctx.clip(using: .evenOdd)
            ctx.drawLinearGradient(shade, start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: [])
            ctx.restoreGState()
        } else {
            ctx.setFillColor(cg(layer.color))
            ctx.fillPath(using: .evenOdd)
        }
    }
    savePNG(ctx, to: url)
}

/// The whole icon flattened into a wide picture (the Top Shelf).
func shelf(width: Int, height: Int, to url: URL) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError("No drawing context") }
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    let sky = CGGradient(colorsSpace: space, colors: [cg(groundTop), cg(groundBottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: CGFloat(height)), options: [])
    let s = CGFloat(height) * 0.86 / canvas
    ctx.translateBy(x: (CGFloat(width) - canvas * s) / 2, y: (CGFloat(height) - canvas * s) / 2)
    ctx.scaleBy(x: s, y: s)
    for layer in backToFront {
        ctx.addPath(layer.path)
        ctx.setFillColor(cg(layer.sheen ? goldLight : layer.color))
        ctx.fillPath(using: .evenOdd)
    }
    savePNG(ctx, to: url)
}

func savePNG(_ ctx: CGContext, to url: URL) {
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Could not create \(url.path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("Could not write \(url.path)") }
}

func json(_ object: Any, to url: URL) {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    try! fm.createDirectory(at: url, withIntermediateDirectories: true)
    try! data.write(to: url.appendingPathComponent("Contents.json"))
}

let xcode: [String: Any] = ["author": "xcode", "version": 1]

func writeLargeScreenIcons(catalog: URL) {
    try? fm.removeItem(at: catalog)
    json(["info": xcode], to: catalog)

    // tvOS: the brand assets collection, named as Xcode names it.
    let brand = catalog.appendingPathComponent("App Icon & Top Shelf Image.brandassets")
    json(["info": xcode, "assets": [
        ["filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"],
        ["filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"],
        ["filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"],
        ["filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"],
    ]], to: brand)
    for (stack, sizes) in [("App Icon.imagestack", [(400, 240, "1x"), (800, 480, "2x")]),
                           ("App Icon - App Store.imagestack", [(1280, 768, "1x")])] {
        let dir = brand.appendingPathComponent(stack)
        json(["info": xcode, "layers": Depth.allCases.map { ["filename": "\($0.rawValue).imagestacklayer"] }], to: dir)
        for depth in Depth.allCases {
            let layerDir = dir.appendingPathComponent("\(depth.rawValue).imagestacklayer")
            json(["info": xcode], to: layerDir)
            let set = layerDir.appendingPathComponent("Content.imageset")
            var images: [[String: Any]] = []
            for (w, h, scale) in sizes {
                let file = "\(depth.rawValue.lowercased())-\(w)x\(h).png"
                // Parallax crops the edges as the icon tilts: the design keeps inside 80% of the height.
                layered(depth, width: w, height: h, fill: 0.8, to: set.appendingPathComponent(file))
                images.append(["filename": file, "idiom": "tv", "scale": scale])
            }
            json(["info": xcode, "images": images], to: set)
        }
    }
    for (set, w) in [("Top Shelf Image.imageset", 1920), ("Top Shelf Image Wide.imageset", 2320)] {
        let dir = brand.appendingPathComponent(set)
        var images: [[String: Any]] = []
        for scale in [1, 2] {
            let file = "shelf-\(w * scale)x\(720 * scale).png"
            shelf(width: w * scale, height: 720 * scale, to: dir.appendingPathComponent(file))
            images.append(["filename": file, "idiom": "tv", "scale": "\(scale)x"])
        }
        json(["info": xcode, "images": images], to: dir)
    }

    // visionOS: a solid image stack, three layers of 1024 px; the system makes it round.
    let vision = catalog.appendingPathComponent("AppIcon.solidimagestack")
    json(["info": xcode, "layers": Depth.allCases.map { ["filename": "\($0.rawValue).solidimagestacklayer"] }], to: vision)
    for depth in Depth.allCases {
        let layerDir = vision.appendingPathComponent("\(depth.rawValue).solidimagestacklayer")
        json(["info": xcode], to: layerDir)
        let set = layerDir.appendingPathComponent("Content.imageset")
        let file = "\(depth.rawValue.lowercased())-1024.png"
        // The round mask cuts the corners of the square: the design keeps inside 78%.
        layered(depth, width: 1024, height: 1024, fill: 0.78, to: set.appendingPathComponent(file))
        json(["info": xcode, "images": [["filename": file, "idiom": "vision", "scale": "2x"]]], to: set)
    }
    print("Wrote \(catalog.path) (\(word) \(year))")
}

// MARK: Android adaptive icon

func writeAndroid(res: URL) {
    // A launcher shows the middle 72 dp of the 108 dp drawing and may mask it down to a circle
    // 66 dp across. Draw a little larger than on iOS (0.70 against 72 / 108 = 0.67 for the same
    // proportions), and make sure the farthest point of the drawing still falls inside that circle.
    var reach: CGFloat = 0
    for layer in backToFront {
        layer.path.applyWithBlock { e in
            let count: Int
            switch e.pointee.type {
            case .moveToPoint, .addLineToPoint: count = 1
            case .addQuadCurveToPoint: count = 2
            case .addCurveToPoint: count = 3
            default: count = 0
            }
            for i in 0..<count { reach = max(reach, hypot(e.pointee.points[i].x - cx, e.pointee.points[i].y - cx)) }
        }
    }
    let safe = canvas * 66 / 108 / 2
    let scale = String(format: "%.3f", Double(min(0.70, safe * 0.97 / reach)))
    func vector(_ body: String, scaled: Bool) -> String {
        let open = scaled ? "    <group android:pivotX=\"512\" android:pivotY=\"512\" android:scaleX=\"\(scale)\" android:scaleY=\"\(scale)\">\n" : ""
        let close = scaled ? "    </group>\n" : ""
        return """
            <?xml version="1.0" encoding="utf-8"?>
            <!-- Written by tools/make_app_icon.swift (\(word) \(year)). Change the script, not this file. -->
            <vector xmlns:android="http://schemas.android.com/apk/res/android"
                xmlns:aapt="http://schemas.android.com/aapt"
                android:width="108dp"
                android:height="108dp"
                android:viewportWidth="1024"
                android:viewportHeight="1024">
            \(open)\(body)\(close)</vector>

            """
    }
    func gradient(_ from: UInt32, _ to: UInt32, _ y0: CGFloat, _ y1: CGFloat) -> String {
        "            <aapt:attr name=\"android:fillColor\">\n"
            + "                <gradient android:type=\"linear\" android:startX=\"0\" android:startY=\"\(Int(y0))\" android:endX=\"0\" android:endY=\"\(Int(y1))\"\n"
            + "                    android:startColor=\"#FF\(hexString(from).dropFirst())\" android:endColor=\"#FF\(hexString(to).dropFirst())\" />\n"
            + "            </aapt:attr>\n"
    }
    var foreground = "", monochrome = ""
    for layer in backToFront {
        let data = pathData(layer.path)
        if layer.sheen {
            let box = layer.path.boundingBoxOfPath
            foreground += "        <path android:fillType=\"evenOdd\" android:pathData=\"\(data)\">\n\(gradient(goldLight, goldDeep, box.minY, box.maxY))        </path>\n"
        } else {
            foreground += "        <path android:fillColor=\"\(hexString(layer.color))\" android:fillType=\"evenOdd\" android:pathData=\"\(data)\" />\n"
        }
        // The themed icon is one colour; the system reads only how opaque each part is.
        let alpha = layer.mono < 1 ? String(format: " android:fillAlpha=\"%.2f\"", layer.mono) : ""
        monochrome += "        <path android:fillColor=\"#FFFFFF\"\(alpha) android:fillType=\"evenOdd\" android:pathData=\"\(data)\" />\n"
    }
    let background = "    <path android:pathData=\"M0,0 L1024,0 L1024,1024 L0,1024 Z\">\n\(gradient(groundTop, groundBottom, 0, canvas))    </path>\n"
    let drawable = res.appendingPathComponent("drawable")
    write(vector(background, scaled: false), to: drawable.appendingPathComponent("ic_launcher_background.xml"))
    write(vector(foreground, scaled: true), to: drawable.appendingPathComponent("ic_launcher_foreground.xml"))
    write(vector(monochrome, scaled: true), to: drawable.appendingPathComponent("ic_launcher_monochrome.xml"))
    write("""
        <?xml version="1.0" encoding="utf-8"?>
        <adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
            <background android:drawable="@drawable/ic_launcher_background" />
            <foreground android:drawable="@drawable/ic_launcher_foreground" />
            <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
        </adaptive-icon>

        """, to: res.appendingPathComponent("mipmap-anydpi-v26/ic_launcher.xml"))
    print("Wrote the adaptive icon into \(res.path) (drawing scaled to \(scale))")
}

// MARK: Run

writeIconDocument(to: outDir.appendingPathComponent("AppIcon.icon"))
flat(size: 1024, to: outDir.appendingPathComponent("flat-1024.png"))
if let icon = options["icon"] { writeIconDocument(to: URL(fileURLWithPath: icon)) }
if let artwork = options["artwork"] { flat(size: 1024, to: URL(fileURLWithPath: artwork)) }
if let res = options["android"] { writeAndroid(res: URL(fileURLWithPath: res)) }
if let play = options["play"] { flat(size: 512, to: URL(fileURLWithPath: play)) }
if let catalog = options["large-screens"] { writeLargeScreenIcons(catalog: URL(fileURLWithPath: catalog)) }
