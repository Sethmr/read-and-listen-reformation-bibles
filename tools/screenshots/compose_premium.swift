// Compose one store screenshot in one of three "premium" directions (1.1 restyle, for Seth to
// choose from). The raw capture is the content and is never drawn over except by an enlarged
// copy of a part of itself (the callout); grounds use only the real 1599 leaves in assets/.
//
//   compose_premium <style> <raw.png> <caption> <out.png> <width> <height>
//                   [--kicker TEXT] [--callout x,y,w,h] [--panel i --of n] [--assets DIR]
//
// style: binding (oxblood and gilt, like a tooled binding), paper (the 1599 rag paper with its
// red ruling, the screen in a phone), lamplight (ink-dark, lamplit, the screen at bleed size).
// --callout is a rectangle of the raw capture, in its pixels, shown enlarged over its own place.
// --panel/--of: this shot's place in a row, so frames, rules and paper run on from shot to shot.
import AppKit
import CoreGraphics

// MARK: arguments
var args = Array(CommandLine.arguments.dropFirst())
func flag(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...(i + 1)); return v
}
let kicker = flag("--kicker")
let calloutArg = flag("--callout")
let cropArg = flag("--crop")  // as compose.swift: only this rectangle of the capture
let panel = Int(flag("--panel") ?? "0") ?? 0
let panels = Int(flag("--of") ?? "1") ?? 1
let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let assets = flag("--assets") ?? here.appendingPathComponent("assets").path
guard args.count == 6, let W = Double(args[4]), let H = Double(args[5]),
      let full = NSImage(contentsOfFile: args[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let raw = cropArg.map({ s -> CGImage? in
          let n = s.split(separator: ",").compactMap { Double($0) }
          return full.cropping(to: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]))
      }) ?? full else {
    FileHandle.standardError.write("usage: compose_premium style raw.png caption out.png width height [--kicker K] [--callout x,y,w,h] [--panel i --of n]\n".data(using: .utf8)!)
    exit(2)
}
let style = args[0]
let caption = args[2].replacingOccurrences(of: "\\n", with: "\n")
let callout: CGRect? = calloutArg.map { s in
    let n = s.split(separator: ",").compactMap { Double($0) }
    return CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
}
let first = panel == 0, last = panel == panels - 1
// One unit: 1 on the 1320 x 2868 phone, scaled by area for other sizes.
let s = (W * H / (1320 * 2868)).squareRoot()

// MARK: drawing helpers (the context is flipped: y grows downward, like the captures)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
ctx.interpolationQuality = .high
let ns = NSGraphicsContext(cgContext: ctx, flipped: true)
NSGraphicsContext.current = ns

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xff) / 255, CGFloat((hex >> 8) & 0xff) / 255,
                                            CGFloat(hex & 0xff) / 255, alpha])!
}
func image(_ name: String) -> CGImage {
    NSImage(contentsOfFile: "\(assets)/\(name)")!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}
/// Draws an image upright into a rect given in the flipped (top-left) space.
func draw(_ img: CGImage, in r: CGRect) {
    ctx.saveGState()
    ctx.translateBy(x: r.minX, y: r.maxY); ctx.scaleBy(x: 1, y: -1)
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
    ctx.restoreGState()
}
func font(_ name: String, _ size: CGFloat) -> NSFont { NSFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: .bold) }

/// Sets text in a box from its top; returns the height used.
@discardableResult
func text(_ str: NSAttributedString, x: CGFloat, top: CGFloat, width: CGFloat) -> CGFloat {
    let box = str.boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
    str.draw(with: CGRect(x: x, y: top, width: width, height: ceil(box.height)), options: [.usesLineFragmentOrigin, .usesFontLeading])
    return ceil(box.height)
}
func para(_ align: NSTextAlignment, _ lineHeight: CGFloat) -> NSParagraphStyle {
    let p = NSMutableParagraphStyle(); p.alignment = align
    p.minimumLineHeight = lineHeight; p.maximumLineHeight = lineHeight
    return p
}
func attrs(_ f: NSFont, _ c: CGColor, kern: CGFloat = 0, _ p: NSParagraphStyle) -> [NSAttributedString.Key: Any] {
    [.font: f, .foregroundColor: NSColor(cgColor: c)!, .kern: kern, .paragraphStyle: p]
}
func roundRect(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }

/// The capture in its place: clipped to rounded corners, with a shadow under it.
func screen(_ r: CGRect, radius: CGFloat, shadow: CGFloat, stroke: CGColor?) {
    let path = roundRect(r, radius)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: shadow * 0.35), blur: shadow, color: color(0x000000, 0.6))
    ctx.addPath(path); ctx.setFillColor(color(0x101012)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(path); ctx.clip(); draw(raw, in: r); ctx.restoreGState()
    if let stroke {
        ctx.addPath(path); ctx.setStrokeColor(stroke); ctx.setLineWidth(2 * s); ctx.strokePath()
    }
}
/// Where a rectangle of the raw capture lands once the capture is drawn into `r`.
func place(_ c: CGRect, on r: CGRect) -> CGRect {
    let k = r.width / Double(raw.width)
    return CGRect(x: r.minX + c.minX * k, y: r.minY + c.minY * k, width: c.width * k, height: c.height * k)
}
func crop(_ c: CGRect) -> CGImage { raw.cropping(to: c.integral)! }

/// A fine grain, the same in every shot (a fixed seed), so flat colour does not look printed.
func grain(alpha: CGFloat) {
    let n = 256
    var px = [UInt8](repeating: 0, count: n * n * 4)
    var seed: UInt64 = 0x1599
    for i in 0..<(n * n) {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        let v = UInt8(truncatingIfNeeded: seed >> 56)
        px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v; px[i * 4 + 3] = 255
    }
    let tile = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    ctx.saveGState(); ctx.setBlendMode(.overlay); ctx.setAlpha(alpha)
    var y = 0.0
    while y < H { var x = 0.0; while x < W { draw(tile, in: CGRect(x: x, y: y, width: 256 * s, height: 256 * s)); x += 256 * s }; y += 256 * s }
    ctx.restoreGState()
}
/// The four 1599 leaves side by side as one long sheet; this shot shows its own stretch of it.
func paperStrip(alpha: CGFloat = 1) {
    let pages = (1...4).map { image("page-\($0).jpg") }
    let ph = H * 1.02, top = -H * 0.01
    var x = -Double(panel) * W
    var i = 0
    ctx.saveGState(); ctx.setAlpha(alpha)
    while x < W {
        let p = pages[i % pages.count]; let pw = ph * Double(p.width) / Double(p.height)
        if x + pw > 0 { draw(p, in: CGRect(x: x, y: top, width: pw, height: ph)) }
        x += pw; i += 1
    }
    ctx.restoreGState()
}

// MARK: the three directions
switch style {

case "binding":
    // Oxblood leather, lit from above; a double gilt fillet runs round the set like a tooled
    // binding: its top and bottom carry on from shot to shot, its sides close the row's two ends.
    let g = CGGradient(colorsSpace: space, colors: [color(0x6E2027), color(0x3D0F14), color(0x1A0608)] as CFArray, locations: [0, 0.5, 1])!
    ctx.drawRadialGradient(g, startCenter: CGPoint(x: W / 2, y: H * 0.12), startRadius: 0,
                           endCenter: CGPoint(x: W / 2, y: H * 0.12), endRadius: H * 0.95, options: [.drawsAfterEndLocation])
    grain(alpha: 0.07)
    let gilt = color(0xD4B06A)
    func fillet(_ inset: CGFloat, _ width: CGFloat) {
        ctx.setStrokeColor(gilt); ctx.setLineWidth(width)
        let x0 = first ? inset : 0, x1 = last ? W - inset : W
        ctx.move(to: CGPoint(x: x0, y: inset)); ctx.addLine(to: CGPoint(x: x1, y: inset))
        ctx.move(to: CGPoint(x: x0, y: H - inset)); ctx.addLine(to: CGPoint(x: x1, y: H - inset))
        if first { ctx.move(to: CGPoint(x: inset, y: inset)); ctx.addLine(to: CGPoint(x: inset, y: H - inset)) }
        if last { ctx.move(to: CGPoint(x: W - inset, y: inset)); ctx.addLine(to: CGPoint(x: W - inset, y: H - inset)) }
        ctx.strokePath()
    }
    fillet(38 * s, 4 * s); fillet(54 * s, 1.5 * s)

    var y = 150 * s
    if let kicker {
        y += text(NSAttributedString(string: kicker.uppercased(), attributes: attrs(font("BigCaslon-Medium", 40 * s), gilt, kern: 11 * s, para(.center, 48 * s))),
                  x: 0, top: y, width: W)
        // a gilt lozenge between the kicker and the caption
        let c = CGPoint(x: W / 2, y: y + 30 * s), d = 9 * s
        ctx.setFillColor(gilt)
        ctx.move(to: CGPoint(x: c.x, y: c.y - d)); ctx.addLine(to: CGPoint(x: c.x + d, y: c.y))
        ctx.addLine(to: CGPoint(x: c.x, y: c.y + d)); ctx.addLine(to: CGPoint(x: c.x - d, y: c.y)); ctx.fillPath()
        ctx.setStrokeColor(gilt); ctx.setLineWidth(1.5 * s)
        ctx.move(to: CGPoint(x: c.x - 120 * s, y: c.y)); ctx.addLine(to: CGPoint(x: c.x - 22 * s, y: c.y))
        ctx.move(to: CGPoint(x: c.x + 22 * s, y: c.y)); ctx.addLine(to: CGPoint(x: c.x + 120 * s, y: c.y)); ctx.strokePath()
        y += 70 * s
    }
    let size = 112 * s
    y += text(NSAttributedString(string: caption, attributes: attrs(font("BigCaslon-Medium", size), color(0xF0D9A2), kern: -0.5 * s, para(.center, size * 1.08))),
              x: W * 0.06, top: y, width: W * 0.88)
    let sw = W * 0.84
    let r = CGRect(x: (W - sw) / 2, y: y + 80 * s, width: sw, height: sw * Double(raw.height) / Double(raw.width))
    screen(r, radius: sw * 0.075, shadow: 80 * s, stroke: color(0xD4B06A, 0.45))
    if let c = callout {
        let at = place(c, on: r)
        let z = min(1.8, W * 0.92 / at.width)
        let cw = at.width * z, ch = at.height * z, pad = 22 * s
        let card = CGRect(x: (W - cw) / 2 - pad, y: at.midY - ch / 2 - pad, width: cw + 2 * pad, height: ch + 2 * pad)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 30 * s), blur: 70 * s, color: color(0x000000, 0.75))
        ctx.addPath(roundRect(card, 28 * s)); ctx.setFillColor(color(0x121113)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState(); ctx.addPath(roundRect(card, 28 * s)); ctx.clip()
        draw(crop(c), in: CGRect(x: card.minX + pad, y: card.minY + pad, width: cw, height: ch)); ctx.restoreGState()
        ctx.addPath(roundRect(card, 28 * s)); ctx.setStrokeColor(gilt); ctx.setLineWidth(4 * s); ctx.strokePath()
        ctx.addPath(roundRect(card.insetBy(dx: 9 * s, dy: 9 * s), 21 * s)); ctx.setStrokeColor(color(0xD4B06A, 0.5)); ctx.setLineWidth(1.2 * s); ctx.strokePath()
    }

case "paper":
    // The 1599 leaves themselves, washed back so their type is texture, with the printing's red
    // ruling run straight across the row; the app in a phone, dark on light.
    paperStrip()
    ctx.setFillColor(color(0xF2E7CF, 0.66)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    // heavier behind the caption, where the leaves' own titles would fight it
    let wash = CGGradient(colorsSpace: space, colors: [color(0xF2E7CF, 0.85), color(0xF2E7CF, 0.85), color(0xF2E7CF, 0)] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(wash, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: H * 0.36), options: [])
    let v = CGGradient(colorsSpace: space, colors: [color(0x7A5428, 0), color(0x5C3E1E, 0.30)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(v, startCenter: CGPoint(x: W / 2, y: H * 0.4), startRadius: W * 0.4,
                           endCenter: CGPoint(x: W / 2, y: H * 0.4), endRadius: H * 0.8, options: [.drawsAfterEndLocation])
    let red = color(0xA3342A), ink = color(0x1E1610)
    func ruling(_ y: CGFloat) {
        ctx.setStrokeColor(color(0xA3342A, 0.8)); ctx.setLineWidth(2.5 * s)
        ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: W, y: y))
        ctx.move(to: CGPoint(x: 0, y: y + 12 * s)); ctx.addLine(to: CGPoint(x: W, y: y + 12 * s)); ctx.strokePath()
    }
    ruling(96 * s)
    var y = 170 * s
    if let kicker {
        y += text(NSAttributedString(string: kicker, attributes: attrs(font("HoeflerText-Italic", 52 * s), red, kern: 1 * s, para(.center, 60 * s))),
                  x: 0, top: y, width: W)
        y += 22 * s
    }
    let size = 110 * s
    let cap = NSMutableAttributedString(string: caption, attributes: attrs(font("BigCaslon-Medium", size), ink, kern: -0.5 * s, para(.center, size * 1.08)))
    cap.addAttribute(.foregroundColor, value: NSColor(cgColor: red)!, range: NSRange(location: 0, length: 1))
    y += text(cap, x: W * 0.05, top: y, width: W * 0.90)
    ruling(y + 34 * s)
    // the phone: a dark body round the real screen
    let sw = W * 0.78, bez = sw * 0.035
    let r = CGRect(x: (W - sw) / 2, y: y + 130 * s, width: sw, height: sw * Double(raw.height) / Double(raw.width))
    let body = r.insetBy(dx: -bez, dy: -bez)
    let rad = sw * 0.125
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 40 * s), blur: 90 * s, color: color(0x2A1A0A, 0.55))
    ctx.addPath(roundRect(body, rad + bez)); ctx.setFillColor(color(0x1A1A1C)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(roundRect(body.insetBy(dx: 1.5 * s, dy: 1.5 * s), rad + bez)); ctx.setStrokeColor(color(0x6A6A70)); ctx.setLineWidth(3 * s); ctx.strokePath()
    ctx.setFillColor(color(0x2A2A2E))
    ctx.fill(CGRect(x: body.maxX, y: body.minY + sw * 0.42, width: 5 * s, height: sw * 0.22))
    ctx.fill(CGRect(x: body.minX - 5 * s, y: body.minY + sw * 0.30, width: 5 * s, height: sw * 0.12))
    ctx.fill(CGRect(x: body.minX - 5 * s, y: body.minY + sw * 0.46, width: 5 * s, height: sw * 0.12))
    ctx.saveGState(); ctx.addPath(roundRect(r, rad)); ctx.clip(); draw(raw, in: r); ctx.restoreGState()
    // the camera island the screen goes round on a real phone (only a phone-shaped capture)
    if Double(raw.height) / Double(raw.width) > 1.8 {
        let iw = sw * 0.286, ih = sw * 0.084
        ctx.addPath(roundRect(CGRect(x: r.midX - iw / 2, y: r.minY + sw * 0.025, width: iw, height: ih), ih / 2))
        ctx.setFillColor(color(0x000000)); ctx.fillPath()
    }
    if let c = callout {
        let at = place(c, on: r)
        let z = min(1.9, W * 0.90 / at.width)
        let cw = at.width * z, ch = at.height * z, mat = 26 * s
        let card = CGRect(x: (W - cw) / 2 - mat, y: at.midY - ch / 2 - mat, width: cw + 2 * mat, height: ch + 2 * mat)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 26 * s), blur: 60 * s, color: color(0x2A1A0A, 0.6))
        ctx.addPath(roundRect(card, 18 * s)); ctx.setFillColor(color(0xF4EBD6)); ctx.fillPath()
        ctx.restoreGState()
        let inner = CGRect(x: card.minX + mat, y: card.minY + mat, width: cw, height: ch)
        ctx.saveGState(); ctx.addPath(roundRect(inner, 10 * s)); ctx.clip(); draw(crop(c), in: inner); ctx.restoreGState()
        ctx.addPath(roundRect(card.insetBy(dx: 9 * s, dy: 9 * s), 12 * s)); ctx.setStrokeColor(color(0xA3342A, 0.8)); ctx.setLineWidth(2 * s); ctx.strokePath()
    }

case "lamplight":
    // Ink dark with lamplight from the upper left; the Genesis woodcut initial, gilt and faint,
    // stands across the row; captions set left and large; the screen runs off the edge,
    // alternately right and left, so neighbouring shots lean into one another.
    ctx.setFillColor(color(0x0D0C0B)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    let glow = CGGradient(colorsSpace: space, colors: [color(0x5A3D1C, 0.95), color(0x2A1C0E, 0.5), color(0x0D0C0B, 0)] as CFArray, locations: [0, 0.45, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: W * 0.12, y: H * 0.06), startRadius: 0,
                           endCenter: CGPoint(x: W * 0.12, y: H * 0.06), endRadius: W * 1.25, options: [])
    grain(alpha: 0.06)
    let ini = image("initial-I-genesis-ink.png")
    let ih = H * 0.27, iw = ih * Double(ini.width) / Double(ini.height)
    // one initial for every two shots, standing on the seam between them
    let seam = panel % 2 == 0 ? W : 0.0
    ctx.saveGState()
    ctx.setAlpha(0.16)
    let ir = CGRect(x: seam - iw / 2, y: H * 0.035, width: iw, height: ih)
    ctx.translateBy(x: ir.minX, y: ir.maxY); ctx.scaleBy(x: 1, y: -1)  // upright, like draw(_:in:)
    let local = CGRect(x: 0, y: 0, width: iw, height: ih)
    ctx.clip(to: local, mask: ini)
    ctx.setFillColor(color(0xD9B46A)); ctx.fill(local)
    ctx.restoreGState()
    let gold = color(0xD4B06A)
    let left = 96 * s
    var y = 190 * s
    if let kicker {
        ctx.setFillColor(gold); ctx.fill(CGRect(x: left, y: y + 21 * s, width: 64 * s, height: 3 * s))
        y += text(NSAttributedString(string: kicker.uppercased(), attributes: attrs(font("Baskerville-SemiBold", 38 * s), gold, kern: 9 * s, para(.left, 46 * s))),
                  x: left + 88 * s, top: y, width: W - left * 2)
        y += 34 * s
    }
    let size = 104 * s
    let lines = caption.components(separatedBy: "\n")
    let cap = NSMutableAttributedString(string: lines[0], attributes: attrs(font("HoeflerText-Black", size), color(0xF3EADA), kern: -1 * s, para(.left, size * 1.04)))
    if lines.count > 1 {
        cap.append(NSAttributedString(string: "\n" + lines.dropFirst().joined(separator: " "),
                                      attributes: attrs(font("HoeflerText-BlackItalic", size), color(0xE2BE74), kern: -1 * s, para(.left, size * 1.04))))
    }
    y += text(cap, x: left, top: y, width: W - left * 1.4)
    // Off the edge by 4% of the screen only: inside the capture's own side margin, so no line
    // of text is cut; right on even shots, left on odd, so a pair leans together.
    // A spread has almost no side margin: it stays whole and centred.
    let spread = Double(raw.width) / Double(raw.height) > 0.6
    let sw = spread ? W * 0.90 : W * 0.93
    let x = spread ? (W - sw) / 2 : panel % 2 == 0 ? W - sw * 0.96 : -sw * 0.04
    let r = CGRect(x: x, y: y + 90 * s, width: sw, height: sw * Double(raw.height) / Double(raw.width))
    screen(r, radius: sw * 0.07, shadow: 90 * s, stroke: color(0xD4B06A, 0.35))
    if let c = callout {
        // the enlarged line as a band right across the shot, between gilt rules
        let at = place(c, on: r)
        let z = min(2.2, W * 0.90 / at.width)
        let cw = at.width * z, ch = at.height * z
        let band = CGRect(x: 0, y: at.midY - ch / 2 - 34 * s, width: W, height: ch + 68 * s)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 20 * s), blur: 60 * s, color: color(0x000000, 0.8))
        ctx.setFillColor(color(0x121113)); ctx.fill(band)
        ctx.restoreGState()
        draw(crop(c), in: CGRect(x: (W - cw) / 2, y: band.minY + 34 * s, width: cw, height: ch))
        ctx.setFillColor(gold)
        ctx.fill(CGRect(x: 0, y: band.minY, width: W, height: 3 * s))
        ctx.fill(CGRect(x: 0, y: band.maxY - 3 * s, width: W, height: 3 * s))
    }

default:
    FileHandle.standardError.write("style is binding, paper or lamplight\n".data(using: .utf8)!)
    exit(2)
}

NSGraphicsContext.current = nil
let out = ctx.makeImage()!
// Store screenshots take no alpha: flatten onto black.
let flat = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
flat.draw(out, in: CGRect(x: 0, y: 0, width: W, height: H))
let png = NSBitmapImageRep(cgImage: flat.makeImage()!).representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: args[3]))
