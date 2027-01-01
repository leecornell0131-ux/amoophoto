// 연습용 사진 수천 장을 만든다. 견본을 자르고 색을 바꾸고, 찍은 날을 3년에 걸쳐 흩는다. 쓰는 법: many <견본 폴더> <만들 폴더> <장수>
import AppKit
import ImageIO
import UniformTypeIdentifiers

let from = URL(filePath: CommandLine.arguments[1]), to = URL(filePath: CommandLine.arguments[2]), count = Int(CommandLine.arguments[3])!
try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
let samples = try FileManager.default.contentsOfDirectory(at: from, includingPropertiesForKeys: nil).filter { $0.pathExtension == "jpg" }.sorted { $0.path < $1.path }
    .compactMap { CGImageSourceCreateWithURL($0 as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 640, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) } }
let days = DateFormatter()
days.dateFormat = "yyyy:MM:dd HH:mm:ss"
DispatchQueue.concurrentPerform(iterations: count) { i in
    autoreleasepool {
        let image = samples[i % samples.count], w = image.width, h = image.height
        let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let grow = 1 + CGFloat(i % 5) * 0.05
        g.translateBy(x: -CGFloat(w) * (grow - 1) / 2, y: -CGFloat(h) * (grow - 1) / 2)
        g.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w) * grow, height: CGFloat(h) * grow))
        g.setFillColor(NSColor(hue: CGFloat(i * 37 % 100) / 100, saturation: 0.9, brightness: 0.9, alpha: 0.12).cgColor)
        g.fill(CGRect(x: 0, y: 0, width: w * 2, height: h * 2))
        let when = days.string(from: Date(timeIntervalSinceNow: -Double(i) * 86_400 * 1_095 / Double(count) - 3_600))
        let out = CGImageDestinationCreateWithURL(to.appending(path: String(format: "m%05d.jpg", i)) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(out, g.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.7, kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: when]] as CFDictionary)
        CGImageDestinationFinalize(out)
    }
}
