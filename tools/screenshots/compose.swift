// Compose one store screenshot: a caption over the raw capture, on the app's Night ground.
//
//   swift tools/screenshots/compose.swift <raw.png> <caption> <out.png> <width> <height> [--crop x,y,w,h]
//
// The caption may hold "\n". The capture is scaled to fit under it, with rounded corners and a
// hairline border, so the picture is the real screen and nothing is drawn over it.
import AppKit
import CoreGraphics

var a = CommandLine.arguments
// --crop: use only this rectangle of the capture (the iPhone Duo's outer screen keeps a strip
// down its right side for the status bar, which sheets show; it holds nothing of the app).
var cropRect: CGRect?
if let i = a.firstIndex(of: "--crop"), i + 1 < a.count {
    let n = a[i + 1].split(separator: ",").compactMap { Double($0) }
    cropRect = CGRect(x: n[0], y: n[1], width: n[2], height: n[3]); a.removeSubrange(i...(i + 1))
}
guard a.count == 6, let raw = NSImage(contentsOfFile: a[1]), let W = Double(a[4]), let H = Double(a[5]) else {
    FileHandle.standardError.write("usage: compose.swift raw.png caption out.png width height\n".data(using: .utf8)!)
    exit(2)
}
let caption = a[2].replacingOccurrences(of: "\\n", with: "\n")
guard let fullCG = raw.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let rawCG = cropRect.map({ fullCG.cropping(to: $0) }) ?? fullCG else { exit(3) }

let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { exit(4) }
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xff) / 255, CGFloat((hex >> 8) & 0xff) / 255,
                                            CGFloat(hex & 0xff) / 255, alpha])!
}
// Ground: Night, a little lighter toward the top so the caption sits on warm dark, not flat black.
let gradient = CGGradient(colorsSpace: space, colors: [color(0x1D1B18), color(0x101012)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: H * 0.45), options: [.drawsAfterEndLocation])

// Caption: New York (the app's reading face), warm off-white, centred.
let unit = min(W, H * 0.62)
let fontSize = unit * 0.074
let base = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
let font = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: fontSize) } ?? base
let para = NSMutableParagraphStyle()
para.alignment = .center
para.lineSpacing = fontSize * 0.12
let text = NSAttributedString(string: caption, attributes: [
    .font: font, .foregroundColor: NSColor(cgColor: color(0xE6E0D4))!, .paragraphStyle: para, .kern: -fontSize * 0.01,
])
let topMargin = H * 0.055
let textBox = text.boundingRect(with: CGSize(width: W * 0.88, height: H), options: [.usesLineFragmentOrigin])
let textHeight = ceil(textBox.height)
let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ns
text.draw(with: CGRect(x: W * 0.06, y: H - topMargin - textHeight, width: W * 0.88, height: textHeight),
          options: [.usesLineFragmentOrigin])
// A short gold rule under the caption: the app's one accent.
let ruleY = H - topMargin - textHeight - fontSize * 0.55
ctx.setFillColor(color(0xC9A45C))
ctx.fill(CGRect(x: W / 2 - unit * 0.045, y: ruleY, width: unit * 0.09, height: max(2, unit * 0.004)))
NSGraphicsContext.restoreGraphicsState()

// The capture: as large as fits below the rule, bottom edge running off the plate a little
// when the screen is taller than the room, so the type on it stays readable.
let areaTop = ruleY - fontSize * 0.75
let side = W * 0.075
let maxW = W - 2 * side
let rw = Double(rawCG.width), rh = Double(rawCG.height)
var w = maxW, h = maxW * rh / rw
let room = areaTop - H * 0.035
if h > room { h = room; w = h * rw / rh }
let rect = CGRect(x: (W - w) / 2, y: areaTop - h, width: w, height: h)
let radius = w * 0.045
let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -H * 0.006), blur: H * 0.02, color: color(0x000000, 0.55))
ctx.setFillColor(color(0x101012))
ctx.addPath(path); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(path); ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(rawCG, in: rect)
ctx.restoreGState()
ctx.addPath(path)
ctx.setStrokeColor(color(0xDAD5CA, 0.22)); ctx.setLineWidth(max(2, w * 0.0025)); ctx.strokePath()

guard let image = ctx.makeImage() else { exit(5) }
let rep = NSBitmapImageRep(cgImage: image)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(6) }
try! png.write(to: URL(fileURLWithPath: a[3]))
