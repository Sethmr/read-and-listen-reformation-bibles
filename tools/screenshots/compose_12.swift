// Compose one 1.2 store screenshot in the "Rag paper" style Seth chose on 2026-12-09 (compose_12.swift
// is the 1.1 original, kept as it was): the real 1599 leaves washed back as the ground with their
// red ruling running from shot to shot (Geneva), or plain rag paper with the same ruling (the
// other editions, which are not the 1599 English page), a large ink caption with a red first
// letter, and the real capture in a frame of its own device.
// 1.2 adds: --ground leaves|paper, the devices android (a phone with no iPhone buttons) and tablet
// (an Android tablet, landscape), and every frame kept inside the shot's height.
//
//   compose_12 <raw.png> <caption> <out.png> <width> <height> [options]
//   compose_12 measure <width> <caption> [<caption> ...]   (prints the largest caption size at
//                                                          which every line of every caption fits)
// Options:
//   --device phone|pad|duo|mac|android|tablet   the frame (duo: no frame, its shape is not drawn)
//   --ground leaves|paper        the 1599 leaves (Geneva, the default) or plain rag paper
//   --kicker TEXT                the small red word above the caption
//   --caption-size PX            the caption's size in pixels (the set's measured size)
//   --crop x,y,w,h               use only this rectangle of the capture (the Duo outer strip)
//   --trim-at ROW                start the screen at this row instead (set per shot in shots.json)
//   --trim ZONE                  start the screen just above its first content below ZONE (raw
//                                pixels; the status bar sits above it), not at the empty top
//   --callout-lines COL,FIRST,N  enlarge text lines FIRST..FIRST+N-1 of the column COL (left or
//                                full); --callout-mark enlarges the verse holding the spoken word
//   --panel I --of N             the shot's place in its set, so the paper and the ruling run on
//
// The capture is never retouched. The callout is an enlarged copy of whole lines of the same
// capture, sized and placed so its edges fall between lines: no neighbouring line is half hidden.
import AppKit
import CoreGraphics

// MARK: fonts and measuring
func font(_ name: String, _ size: CGFloat) -> NSFont { NSFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: .bold) }
let captionFace = "BigCaslon-Medium"
func lineWidth(_ line: String, _ size: CGFloat) -> CGFloat {
    NSAttributedString(string: line, attributes: [.font: font(captionFace, size), .kern: -0.5]).size().width
}
/// The caption's lines at a size: the author's breaks are kept, and a line too wide for the
/// width is split again where its two halves come out most even.
func wrap(_ caption: String, _ size: CGFloat, _ width: CGFloat) -> [String] {
    caption.replacingOccurrences(of: "\\n", with: "\n").components(separatedBy: "\n").flatMap { line -> [String] in
        func split(_ words: [String]) -> [String] {
            let whole = words.joined(separator: " ")
            if lineWidth(whole, size) <= width || words.count < 2 { return [whole] }
            let cut = (1..<words.count).min { a, b in
                let wa = max(lineWidth(words[..<a].joined(separator: " "), size), lineWidth(words[a...].joined(separator: " "), size))
                let wb = max(lineWidth(words[..<b].joined(separator: " "), size), lineWidth(words[b...].joined(separator: " "), size))
                return wa < wb
            }!
            return split(Array(words[..<cut])) + split(Array(words[cut...]))
        }
        return split(line.split(separator: " ").map(String.init))
    }
}
// compose_12 lines <width> <size> <caption>...: the most lines any of these captions takes.
if CommandLine.arguments.count > 4, CommandLine.arguments[1] == "lines", let w = Double(CommandLine.arguments[2]), let sz = Double(CommandLine.arguments[3]) {
    print(CommandLine.arguments.dropFirst(4).map { wrap($0, sz, w * 0.90).count }.max() ?? 1); exit(0)
}

// MARK: arguments
var args = Array(CommandLine.arguments.dropFirst())
func flag(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...(i + 1)); return v
}
func has(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i); return true
}
let device = flag("--device") ?? "phone"
let kicker = flag("--kicker")
let captionSizeArg = flag("--caption-size").flatMap(Double.init)
let captionLines = Int(flag("--caption-lines") ?? "0") ?? 0  // room kept for the set's longest caption
let cropArg = flag("--crop")
let trimZone = flag("--trim").flatMap(Int.init)
let trimAt = flag("--trim-at").flatMap(Int.init)  // start the screen at this raw row (a shot whose point is low on a tall screen)
let calloutLines = flag("--callout-lines")
let calloutMark = has("--callout-mark")
let panel = Int(flag("--panel") ?? "0") ?? 0
let ground = flag("--ground") ?? "leaves"
let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let assets = flag("--assets") ?? here.appendingPathComponent("assets").path
_ = flag("--of")
guard args.count == 5, let W = Double(args[3]), let H = Double(args[4]),
      var full = NSImage(contentsOfFile: args[0])?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write("usage: compose_12 raw.png caption out.png width height [options]\n".data(using: .utf8)!)
    exit(2)
}
let caption = args[1].replacingOccurrences(of: "\\n", with: "\n")
if let c = cropArg {
    let n = c.split(separator: ",").compactMap { Double($0) }
    full = full.cropping(to: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]))!
}
let s = (W * H / (1320 * 2868)).squareRoot()
let portrait = H > W
let space = CGColorSpace(name: CGColorSpace.sRGB)!

// MARK: reading the capture's pixels
struct Pixels {
    let w: Int, h: Int, rgba: [UInt8]
    init(_ img: CGImage) {
        w = img.width; h = img.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let c = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        rgba = buf  // row 0 is the top of the image
    }
    func rgb(_ x: Int, _ y: Int) -> (Int, Int, Int) { let i = (y * w + x) * 4; return (Int(rgba[i]), Int(rgba[i + 1]), Int(rgba[i + 2])) }
    func lum(_ x: Int, _ y: Int) -> Int { let (r, g, b) = rgb(x, y); return (r * 3 + g * 6 + b) / 10 }
    /// Median brightness of a row between x0 and x1.
    func median(_ y: Int, _ x0: Int, _ x1: Int) -> Int {
        var hist = [Int](repeating: 0, count: 256)
        for x in x0..<x1 { hist[lum(x, y)] += 1 }
        var n = 0; let half = (x1 - x0) / 2
        for v in 0..<256 { n += hist[v]; if n > half { return v } }
        return 0
    }
    /// How many pixels of a row stand out from its own ground: the marks of type.
    func ink(_ y: Int, _ x0: Int, _ x1: Int) -> Int {
        let m = median(y, x0, x1); var n = 0
        for x in x0..<x1 where abs(lum(x, y) - m) > 60 { n += 1 }
        return n
    }
    /// The lines of type between x0 and x1, as row ranges from the top.
    func lines(_ x0: Int, _ x1: Int, from y0: Int = 0) -> [(Int, Int)] {
        var runs: [(Int, Int)] = []; var y = y0
        while y < h {
            if ink(y, x0, x1) > 2 {
                let a = y; while y < h, ink(y, x0, x1) > 2 { y += 1 }
                if let lastRun = runs.last, a - lastRun.1 < max(6, h / 400) { runs[runs.count - 1].1 = y } else { runs.append((a, y)) }
            }
            y += 1
        }
        return runs.filter { $0.1 - $0.0 >= max(6, h / 400) }
    }
    /// The left and right ends of the type in rows y0..<y1 between x0 and x1.
    func extent(_ y0: Int, _ y1: Int, _ x0: Int, _ x1: Int) -> (Int, Int) {
        var lo = x1, hi = x0
        for y in y0..<y1 {
            let m = median(y, x0, x1)
            for x in x0..<x1 where abs(lum(x, y) - m) > 60 { lo = min(lo, x); hi = max(hi, x) }
        }
        return (lo, hi)
    }
}
let px = Pixels(full)

// Trim: the reader leaves an empty band above the text; start a little above the first content
// below the status bar's zone.
var trimTop = 0
if let zone = trimZone {
    let ref = px.median(zone, 0, px.w)
    var y = zone
    while y < px.h - 1, abs(px.median(y, 0, px.w) - ref) <= 12, px.ink(y, 0, px.w) <= 3 { y += 1 }
    trimTop = max(0, y - Int(Double(px.h) * 0.03))
}
if let trimAt { trimTop = trimAt }
let raw = full.cropping(to: CGRect(x: 0, y: trimTop, width: px.w, height: px.h - trimTop))!

// The callout's lines, in the full capture's rows.
var calloutRect: CGRect?
let spreadLike = Double(px.w) / Double(px.h) > 0.6
func column(_ name: String, around x: Int? = nil) -> (Int, Int) {
    if name == "full" || !spreadLike { return (0, px.w) }
    if let x, x > px.w / 2 { return (px.w / 2, px.w) }
    return (0, px.w / 2)
}
func rectFor(lines picked: [(Int, Int)], all: [(Int, Int)], col: (Int, Int)) -> CGRect {
    let (lo, hi) = px.extent(picked.first!.0, picked.last!.1, col.0, col.1)
    let gaps = zip(all, all.dropFirst()).map { $1.0 - $0.1 }.sorted()
    let g = gaps.isEmpty ? 20 : gaps[gaps.count / 2]
    // a little room either side, but never past the column (a spread's gutter stays out)
    let pad = Double(px.w) * 0.015
    let x0 = max(Double(col.0), Double(lo) - pad), x1 = min(Double(col.1) - Double(px.w) * 0.01, Double(hi) + pad)
    return CGRect(x: x0, y: Double(picked.first!.0 - g / 2), width: x1 - x0,
                  height: Double(picked.last!.1 - picked.first!.0 + g))
}
if let spec = calloutLines {
    let p = spec.split(separator: ",").map(String.init)
    let col = column(p[0]); let firstLine = Int(p[1])!, n = Int(p[2])!
    let all = px.lines(col.0, col.1, from: trimTop)
    if all.count >= firstLine + n { calloutRect = rectFor(lines: Array(all[firstLine..<(firstLine + n)]), all: all, col: col) }
}
if calloutMark {
    // The spoken word's mark: a warm fill, stronger than the verse's highlight.
    var xs: [Int] = [], ys: [Int] = []
    for y in stride(from: trimTop, to: px.h, by: 2) { for x in stride(from: 0, to: px.w, by: 2) {
        let (r, _, b) = px.rgb(x, y)
        if r - b > 22, r > 55, r < 150 { xs.append(x); ys.append(y) }
    } }
    if !ys.isEmpty {
        let my = ys.sorted()[ys.count / 2], mx = xs.sorted()[xs.count / 2]
        let col = column("left", around: mx)
        let all = px.lines(col.0, col.1, from: trimTop)
        if let i = all.firstIndex(where: { $0.0 - 4 <= my && my <= $0.1 + 4 }) {
            // the verse: the lines next to the mark that carry the verse highlight's warm ground
            // measured across the line's own type, so a short last line of the verse counts
            func warm(_ l: (Int, Int)) -> Bool {
                var n = 0, total = 0
                let (lo, hi) = px.extent(l.0, l.1, col.0, col.1)
                guard hi > lo else { return false }
                for y in stride(from: l.0, to: l.1, by: 2) { for x in stride(from: lo, to: hi, by: 3) {
                    total += 1
                    let (r, _, b) = px.rgb(x, y); if r - b > 6, px.lum(x, y) < 90 { n += 1 }
                } }
                return n * 100 > total * 15
            }
            var a = i, z = i
            while a > 0, warm(all[a - 1]) { a -= 1 }
            while z < all.count - 1, warm(all[z + 1]) { z += 1 }
            calloutRect = rectFor(lines: Array(all[a...z]), all: all, col: col)
        }
    }
}
if (calloutLines != nil || calloutMark) && calloutRect == nil {
    FileHandle.standardError.write("compose_12: no callout lines found in \(args[0])\n".data(using: .utf8)!)
}

// MARK: drawing
let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
ctx.interpolationQuality = .high
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xff) / 255, CGFloat((hex >> 8) & 0xff) / 255,
                                            CGFloat(hex & 0xff) / 255, alpha])!
}
func image(_ name: String) -> CGImage { NSImage(contentsOfFile: "\(assets)/\(name)")!.cgImage(forProposedRect: nil, context: nil, hints: nil)! }
func draw(_ img: CGImage, in r: CGRect) {
    ctx.saveGState(); ctx.translateBy(x: r.minX, y: r.maxY); ctx.scaleBy(x: 1, y: -1)
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height)); ctx.restoreGState()
}
func roundRect(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }
@discardableResult
func text(_ str: NSAttributedString, x: CGFloat, top: CGFloat, width: CGFloat) -> CGFloat {
    let box = str.boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
    str.draw(with: CGRect(x: x, y: top, width: width, height: ceil(box.height)), options: [.usesLineFragmentOrigin, .usesFontLeading])
    return ceil(box.height)
}
func para(_ lineHeight: CGFloat) -> NSParagraphStyle {
    let p = NSMutableParagraphStyle(); p.alignment = .center
    p.minimumLineHeight = lineHeight; p.maximumLineHeight = lineHeight; return p
}

// Ground: the four leaves side by side as one long sheet, this shot showing its own stretch.
if ground == "paper" {
    // Plain rag paper: a warm sheet with a faint grain and a few long fibres, from a fixed seed
    // so a set's shots match. No printed page: the other editions are not the 1599 English text.
    ctx.setFillColor(color(0xEFE3C8)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    var seed: UInt64 = 0x9E3779B97F4A7C15 &+ UInt64(panel) &* 0x2545F4914F6CDD1D
    func rnd() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 1_000_000) / 1_000_000 }
    for _ in 0..<Int(W * H / 900) {
        let x = rnd() * W, y = rnd() * H, r = (0.6 + rnd() * 1.6) * s
        ctx.setFillColor(color(rnd() < 0.5 ? 0x8A6A3A : 0xFFF8E6, 0.05 + rnd() * 0.07))
        ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
    }
    ctx.setLineWidth(1.2 * s)
    for _ in 0..<Int(W * H / 60_000) {
        let x = rnd() * W, y = rnd() * H, a = rnd() * .pi, l = (20 + rnd() * 60) * s
        ctx.setStrokeColor(color(0x7A5A30, 0.06 + rnd() * 0.06))
        ctx.move(to: CGPoint(x: x, y: y)); ctx.addQuadCurve(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l),
                                                            control: CGPoint(x: x + cos(a + 0.4) * l / 2, y: y + sin(a + 0.4) * l / 2))
        ctx.strokePath()
    }
} else {
let pages = (1...4).map { image("page-\($0).jpg") }
do {
    let ph = H * 1.02
    var x = -Double(panel) * W, i = 0
    while x < W {
        let p = pages[i % pages.count]; let pw = ph * Double(p.width) / Double(p.height)
        if x + pw > 0 { draw(p, in: CGRect(x: x, y: -H * 0.01, width: pw, height: ph)) }
        x += pw; i += 1
    }
}
ctx.setFillColor(color(0xF2E7CF, 0.66)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
}
let wash = CGGradient(colorsSpace: space, colors: [color(0xF2E7CF, 0.85), color(0xF2E7CF, 0.85), color(0xF2E7CF, 0)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(wash, start: .zero, end: CGPoint(x: 0, y: H * (portrait ? 0.36 : 0.45)), options: [])
let vignette = CGGradient(colorsSpace: space, colors: [color(0x7A5428, 0), color(0x5C3E1E, 0.30)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(vignette, startCenter: CGPoint(x: W / 2, y: H * 0.4), startRadius: min(W, H) * 0.4,
                       endCenter: CGPoint(x: W / 2, y: H * 0.4), endRadius: max(W, H) * 0.8, options: [.drawsAfterEndLocation])
let red = color(0xA3342A), ink = color(0x1E1610)
// A wide shot (a landscape tablet) sets the caption in a column on the left and the device on
// the right, so neither is small; every other shot keeps 1.1's caption above the device.
let side = !portrait && W / H > 1.5 && device != "mac"
let capX: CGFloat = side ? W * 0.03 : 0, capW: CGFloat = side ? W * 0.40 : W
func ruling(_ y: CGFloat) {
    ctx.setStrokeColor(color(0xA3342A, 0.8)); ctx.setLineWidth(2.5 * s)
    let x0: CGFloat = side ? 0 : 0, x1: CGFloat = side ? capX + capW : W
    ctx.move(to: CGPoint(x: x0, y: y)); ctx.addLine(to: CGPoint(x: x1, y: y))
    ctx.move(to: CGPoint(x: x0, y: y + 12 * s)); ctx.addLine(to: CGPoint(x: x1, y: y + 12 * s)); ctx.strokePath()
}
let size = captionSizeArg ?? 132 * s
let wrapped = wrap(caption, size, capW * 0.90)
let lineHeight = size * 1.06
let room = CGFloat(max(captionLines, wrapped.count)) * lineHeight
// in a side column the caption block is centred on the shot's height
let blockTop: CGFloat = side ? (H - (room + (kicker == nil ? 0 : 84 * s) + 64 * s)) / 2 : 96 * s
ruling(blockTop)

// Caption
var y = blockTop + 64 * s
if let kicker {
    y += text(NSAttributedString(string: kicker, attributes: [.font: font("HoeflerText-Italic", 58 * s), .foregroundColor: NSColor(cgColor: red)!,
                                                              .kern: 1 * s, .paragraphStyle: para(66 * s)]), x: capX, top: y, width: capW)
    y += 18 * s
}
y += (room - CGFloat(wrapped.count) * lineHeight) / 2  // centred in the room the set keeps
let cap = NSMutableAttributedString(string: wrapped.joined(separator: "\n"), attributes: [.font: font(captionFace, size), .foregroundColor: NSColor(cgColor: ink)!,
                                                                  .kern: -0.5 * size / 112, .paragraphStyle: para(lineHeight)])
cap.addAttribute(.foregroundColor, value: NSColor(cgColor: red)!, range: NSRange(location: 0, length: 1))
text(cap, x: capX + capW * 0.02, top: y, width: capW * 0.96)
y += room - (room - CGFloat(wrapped.count) * lineHeight) / 2
ruling(y + 30 * s)

// The device and the screen in it
let rw = Double(raw.width), rh = Double(raw.height)
let top = y + (portrait ? 120 : 100) * s
var screenRect: CGRect
var screenRadius: CGFloat
switch device {
case "pad", "phone", "duo", "android", "tablet":
    let frac: Double = device == "pad" ? 0.84 : device == "tablet" ? 0.80 : device == "duo" ? (portrait ? 0.80 : 0.82) : 0.80
    let isPhone = device == "phone" || device == "android"
    let isPad = device == "pad" || device == "tablet"
    // as wide as the share of the width allows, but never past the foot of the shot: a landscape
    // tablet runs off the bottom long before it fills its width (the phone sets run off on purpose,
    // as 1.1 does: its foot is cut by the shot's edge)
    let fitW = side ? H * 0.84 * rw / rh / (1 + 2 * 0.03 * rh / rw)
        : !portrait ? (H - top - 70 * s) * rw / rh / (1 + 2 * 0.03) : W * frac
    let sw = min(side ? W * 0.52 : W * frac, fitW)
    let bez = isPhone ? sw * 0.035 : isPad ? sw * 0.028 : 0
    screenRect = side ? CGRect(x: capX + capW + (W - capX - capW - sw) / 2, y: (H - sw * rh / rw) / 2, width: sw, height: sw * rh / rw)
        : CGRect(x: (W - sw) / 2, y: top + bez, width: sw, height: sw * rh / rw)
    screenRadius = device == "phone" ? sw * 0.125 : device == "android" ? sw * 0.09 : isPad ? min(sw, sw * rh / rw) * 0.03 : sw * (portrait ? 0.06 : 0.035)
    if bez > 0 {
        let body = screenRect.insetBy(dx: -bez, dy: -bez)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 40 * s), blur: 90 * s, color: color(0x2A1A0A, 0.55))
        ctx.addPath(roundRect(body, screenRadius + bez)); ctx.setFillColor(color(0x1A1A1C)); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(roundRect(body.insetBy(dx: 1.5 * s, dy: 1.5 * s), screenRadius + bez)); ctx.setStrokeColor(color(0x6A6A70)); ctx.setLineWidth(3 * s); ctx.strokePath()
        ctx.setFillColor(color(0x2A2A2E))
        if device == "phone" {
            ctx.fill(CGRect(x: body.maxX, y: body.minY + sw * 0.42, width: 5 * s, height: sw * 0.22))
            ctx.fill(CGRect(x: body.minX - 5 * s, y: body.minY + sw * 0.30, width: 5 * s, height: sw * 0.12))
            ctx.fill(CGRect(x: body.minX - 5 * s, y: body.minY + sw * 0.46, width: 5 * s, height: sw * 0.12))
        } else if device == "android" {
            // power and volume, both on the right
            ctx.fill(CGRect(x: body.maxX, y: body.minY + sw * 0.34, width: 5 * s, height: sw * 0.12))
            ctx.fill(CGRect(x: body.maxX, y: body.minY + sw * 0.52, width: 5 * s, height: sw * 0.24))
        } else if device == "tablet" {
            ctx.fill(CGRect(x: body.minX + sw * 0.12, y: body.minY - 5 * s, width: sw * 0.06, height: 5 * s))
            ctx.fill(CGRect(x: body.minX + sw * 0.20, y: body.minY - 5 * s, width: sw * 0.09, height: 5 * s))
        } else {
            ctx.fill(CGRect(x: body.maxX - sw * 0.16, y: body.minY - 5 * s, width: sw * 0.07, height: 5 * s))
        }
    } else {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 36 * s), blur: 80 * s, color: color(0x2A1A0A, 0.55))
        ctx.addPath(roundRect(screenRect, screenRadius)); ctx.setFillColor(color(0x121214)); ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState(); ctx.addPath(roundRect(screenRect, screenRadius)); ctx.clip(); draw(raw, in: screenRect); ctx.restoreGState()
case "mac":
    // A laptop: the display (16:10) with the app's own window on a plain dark desktop, its
    // hinge and base below. The window is the capture as it is, title bar and all.
    // as wide as the room under the caption lets the whole laptop, base and all, stand in the shot
    let dw = min(W * 0.64, (H - top - 40 * s) / (1 / 1.6 + 0.044 + 0.012 + 0.03)), bez = dw * 0.022
    let display = CGRect(x: (W - dw) / 2, y: top, width: dw, height: dw / 1.6 + bez * 2)
    let glass = display.insetBy(dx: bez, dy: bez)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 40 * s), blur: 90 * s, color: color(0x2A1A0A, 0.5))
    ctx.addPath(roundRect(display, dw * 0.028)); ctx.setFillColor(color(0x161618)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(roundRect(display.insetBy(dx: 1.5 * s, dy: 1.5 * s), dw * 0.028)); ctx.setStrokeColor(color(0x6A6A70)); ctx.setLineWidth(3 * s); ctx.strokePath()
    ctx.setFillColor(color(0x1E1E21)); ctx.fill(glass)
    let wh = glass.height * 0.90, ww = wh * rw / rh
    screenRect = CGRect(x: glass.midX - ww / 2, y: glass.midY - wh / 2, width: ww, height: wh)
    screenRadius = ww * 0.012
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14 * s), blur: 40 * s, color: color(0x000000, 0.7))
    ctx.addPath(roundRect(screenRect, screenRadius)); ctx.setFillColor(color(0x121214)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(roundRect(screenRect, screenRadius)); ctx.clip(); draw(raw, in: screenRect); ctx.restoreGState()
    // hinge and base
    let hinge = CGRect(x: display.minX + dw * 0.02, y: display.maxY, width: dw * 0.96, height: dw * 0.012)
    ctx.setFillColor(color(0x2C2C30)); ctx.fill(hinge)
    let base = CGRect(x: W / 2 - dw * 0.56, y: hinge.maxY, width: dw * 1.12, height: dw * 0.03)
    let metal = CGGradient(colorsSpace: space, colors: [color(0xD6D7DA), color(0xA9AAAE)] as CFArray, locations: [0, 1])!
    ctx.saveGState(); ctx.addPath(roundRect(base, base.height * 0.45)); ctx.clip()
    ctx.drawLinearGradient(metal, start: CGPoint(x: 0, y: base.minY), end: CGPoint(x: 0, y: base.maxY), options: [])
    ctx.setFillColor(color(0x8E8F93)); ctx.fill(CGRect(x: W / 2 - dw * 0.08, y: base.minY, width: dw * 0.16, height: base.height * 0.35))
    ctx.restoreGState()
default:
    FileHandle.standardError.write("device is phone, pad, duo, mac, android or tablet\n".data(using: .utf8)!); exit(2)
}

// The callout: an enlarged copy of whole lines, its top and bottom edges between lines.
// A callout that cannot be enlarged at least 1.25 times inside the shot (a narrow screen whose
// lines already run its full width, as on the Duo's outer screen) adds nothing: it is left out.
if let c = calloutRect, (W * 0.92 - 52 * s) / (c.width * screenRect.width / rw) < 1.25 {
    FileHandle.standardError.write("compose_12: callout left out of \(args[0]): its lines are too wide to enlarge here\n".data(using: .utf8)!)
    calloutRect = nil
}
if let c = calloutRect {
    let k = screenRect.width / rw
    let src = CGRect(x: screenRect.minX + c.minX * k, y: screenRect.minY + (c.minY - Double(trimTop)) * k, width: c.width * k, height: c.height * k)
    // every line of the whole screen, for where the edges may fall
    let gapsScreen: [(CGFloat, CGFloat)] = {
        let all = px.lines(0, px.w, from: trimTop)
        return zip(all, all.dropFirst()).map { (a, b) in
            (screenRect.minY + Double(a.1 - trimTop) * k, screenRect.minY + Double(b.0 - trimTop) * k)
        }
    }()
    func inGap(_ yy: CGFloat) -> Bool {
        gapsScreen.contains { g in let clear = (g.1 - g.0) * 0.2; return yy > g.0 + clear && yy < g.1 - clear }
        || yy < screenRect.minY || yy > screenRect.maxY
    }
    // Enlargement, shift and the mat above and below are chosen together so the card's top and
    // bottom edges both fall in the space between two lines.
    let mat: CGFloat = 26 * s
    // Aim for enlarged lines about 4% of the shot's height (1.85 times on the phone; more where
    // the screen sits small in its frame, as the Mac's window does), at most 3 times.
    let mids = gapsScreen.map { ($0.0 + $0.1) / 2 }
    let pitches = zip(mids, mids.dropFirst()).map { $1 - $0 }.sorted()
    let pitch = pitches.isEmpty ? src.height : pitches[pitches.count / 2]
    let zTarget = min(3.0, max(1.85, 0.042 * H / pitch))
    let maxZ = min(3.0, (W * 0.92 - 2 * mat) / src.width)
    var best: (z: CGFloat, shift: CGFloat, matV: CGFloat, score: CGFloat)?
    var z: CGFloat = 1.15
    while z <= maxZ {
        var matV = 10 * s
        while matV <= 48 * s {
            let total = src.height * z + 2 * matV
            var shift: CGFloat = -src.height
            while shift <= src.height {
                let mid = src.midY + shift
                if inGap(mid - total / 2), inGap(mid + total / 2) {
                    let score = abs(z - zTarget) * 4 + abs(shift) / src.height + abs(matV - mat) / mat
                    if best == nil || score < best!.score { best = (z, shift, matV, score) }
                }
                shift += 2
            }
            matV += 2 * s
        }
        z += 0.01
    }
    if best == nil { FileHandle.standardError.write("compose_12: no clean place for the callout in \(args[0]); placed over its lines\n".data(using: .utf8)!) }
    let zz = best?.z ?? min(zTarget, maxZ), shift = best?.shift ?? 0, matV: CGFloat = best?.matV ?? mat
    if ProcessInfo.processInfo.environment["C11_DEBUG"] != nil {
        print("src", src, "z", zz, "shift", shift, "matV", matV, "trim", trimTop, "k", k)
        print("gaps", gapsScreen.map { (Int($0.0), Int($0.1)) })
    }
    let cw = src.width * zz, ch = src.height * zz
    let cardW = max(cw + 2 * mat, screenRect.width + 2 * 44 * s)
    let card = CGRect(x: screenRect.midX - cardW / 2, y: src.midY + shift - ch / 2 - matV, width: cardW, height: ch + 2 * matV)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 26 * s), blur: 60 * s, color: color(0x2A1A0A, 0.6))
    ctx.addPath(roundRect(card, 18 * s)); ctx.setFillColor(color(0xF4EBD6)); ctx.fillPath()
    ctx.restoreGState()
    // the strip's own ground runs the card's width, so it reads as one piece of the page
    let inner = card.insetBy(dx: mat, dy: matV)
    ctx.saveGState(); ctx.addPath(roundRect(inner, 10 * s)); ctx.clip()
    let (gr, gg, gb) = px.rgb(Int(c.minX) + 2, Int(c.minY) + 2)
    ctx.setFillColor(CGColor(colorSpace: space, components: [CGFloat(gr) / 255, CGFloat(gg) / 255, CGFloat(gb) / 255, 1])!); ctx.fill(inner)
    draw(full.cropping(to: c.integral)!, in: CGRect(x: inner.midX - cw / 2, y: inner.minY, width: cw, height: ch))
    ctx.restoreGState()
    ctx.addPath(roundRect(card.insetBy(dx: 9 * s, dy: 9 * s), 12 * s)); ctx.setStrokeColor(color(0xA3342A, 0.8)); ctx.setLineWidth(2 * s); ctx.strokePath()
}

NSGraphicsContext.current = nil
let flat = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
flat.draw(ctx.makeImage()!, in: CGRect(x: 0, y: 0, width: W, height: H))
// .jpg (what the 1.1 sets use: the paper ground makes a PNG three times the size) or .png
let rep = NSBitmapImageRep(cgImage: flat.makeImage()!)
let data = args[2].hasSuffix(".jpg") ? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])! : rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: args[2]))
