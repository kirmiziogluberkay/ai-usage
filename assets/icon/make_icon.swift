import AppKit

let size = NSSize(width: 1024, height: 1024)
let img = NSImage(size: size)
img.lockFocus()

guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }

// Orange gradient background with rounded corners
let bg = NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 230, yRadius: 230)
NSGradient(colors: [
    NSColor(red: 0.85, green: 0.28, blue: 0.12, alpha: 1),
    NSColor(red: 0.98, green: 0.50, blue: 0.18, alpha: 1)
], atLocations: [0, 1], colorSpace: .sRGB)!
    .draw(in: bg, angle: -45)

// Track ring
let center = CGPoint(x: 512, y: 512)
let radius: CGFloat = 290
let lw: CGFloat = 72
ctx.setStrokeColor(NSColor(white: 1, alpha: 0.12).cgColor)
ctx.setLineWidth(lw)
ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
ctx.strokePath()

// Progress arc (~75%)
ctx.setStrokeColor(NSColor(red: 1, green: 1, blue: 1, alpha: 0.95).cgColor)
ctx.setLineWidth(lw)
ctx.setLineCap(.round)
ctx.addArc(center: center, radius: radius,
           startAngle: .pi / 2,
           endAngle: .pi / 2 - .pi * 2 * 0.75,
           clockwise: true)
ctx.strokePath()

// "C" letter in the center
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 300, weight: .bold),
    .foregroundColor: NSColor.white
]
let letter = "C" as NSString
let sz = letter.size(withAttributes: attrs)
letter.draw(at: CGPoint(x: 512 - sz.width / 2 + 10, y: 512 - sz.height / 2), withAttributes: attrs)

img.unlockFocus()

guard let cgImg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { exit(1) }
let rep = NSBitmapImageRep(cgImage: cgImg)
let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: "icon_1024.png"))
print("icon_1024.png created")
