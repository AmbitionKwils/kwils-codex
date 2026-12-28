import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

private struct IconAsset {
    let filename: String
    let pixels: Int
}

private let assets = [
    IconAsset(filename: "AppIcon-20.png", pixels: 20),
    IconAsset(filename: "AppIcon-20@2x.png", pixels: 40),
    IconAsset(filename: "AppIcon-20@3x.png", pixels: 60),
    IconAsset(filename: "AppIcon-29.png", pixels: 29),
    IconAsset(filename: "AppIcon-29@2x.png", pixels: 58),
    IconAsset(filename: "AppIcon-29@3x.png", pixels: 87),
    IconAsset(filename: "AppIcon-40.png", pixels: 40),
    IconAsset(filename: "AppIcon-40@2x.png", pixels: 80),
    IconAsset(filename: "AppIcon-40@3x.png", pixels: 120),
    IconAsset(filename: "AppIcon-60@2x.png", pixels: 120),
    IconAsset(filename: "AppIcon-60@3x.png", pixels: 180),
    IconAsset(filename: "AppIcon-76.png", pixels: 76),
    IconAsset(filename: "AppIcon-76@2x.png", pixels: 152),
    IconAsset(filename: "AppIcon-83.5@2x.png", pixels: 167),
    IconAsset(filename: "AppIcon-1024.png", pixels: 1024)
]

private let outputDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("Kwils/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

private let sourceImageURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("BrandAssets/kwils-app-icon-source.jpeg")

guard let sourceImage = NSImage(contentsOf: sourceImageURL) else {
    fatalError("Unable to load \(sourceImageURL.path)")
}

private let sourceEdge = min(sourceImage.size.width, sourceImage.size.height)
private let sourceCropRect = NSRect(
    x: (sourceImage.size.width - sourceEdge) / 2,
    y: (sourceImage.size.height - sourceEdge) / 2,
    width: sourceEdge,
    height: sourceEdge
)

for asset in assets {
    let size = CGFloat(asset.pixels)
    guard let cgContext = CGContext(
        data: nil,
        width: asset.pixels,
        height: asset.pixels,
        bitsPerComponent: 8,
        bytesPerRow: asset.pixels * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else {
        fatalError("Unable to create Core Graphics context for \(asset.filename)")
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cgContext, flipped: false)
    cgContext.setShouldAntialias(true)
    NSGraphicsContext.current?.imageInterpolation = .high

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    sourceImage.draw(
        in: rect,
        from: sourceCropRect,
        operation: .copy,
        fraction: 1
    )

    NSGraphicsContext.restoreGraphicsState()

    let outputURL = outputDirectory.appendingPathComponent(asset.filename)
    guard
        let image = cgContext.makeImage(),
        let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        )
    else {
        fatalError("Unable to encode \(asset.filename)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Unable to write \(asset.filename)")
    }
}
