import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
guard let artwork = NSImage(contentsOfFile: "assets/bloodyclipper.svg") else {
    fatalError("Missing BloodyClipper artwork")
}
for side in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let pixels = side * density
        let buffer = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: buffer)
        artwork.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = density == 2 ? "@2x" : ""
        let path = folder.appendingPathComponent("icon_\(side)x\(side)\(suffix).png")
        try buffer.representation(using: .png, properties: [:])!.write(to: path)
    }
}
