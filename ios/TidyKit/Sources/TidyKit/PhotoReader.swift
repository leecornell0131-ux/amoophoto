#if canImport(CoreML)
import CoreGraphics
import CoreML
import CoreVideo
import Foundation

/// 사진 한 장을 특징값으로 바꾼다. 앱에 넣은 SigLIP 2가 이 기기 안에서 읽는다.
public final class PhotoReader: @unchecked Sendable {
    /// 읽는 방식이 달라지면 바꾼다. 그러면 전에 읽어 둔 값을 버리고 새로 읽는다.
    public static let model = "siglip2-b16-224-8bit-2"
    static let side = 224
    /// 처음 몇 장은 뉴럴 엔진과 CPU로 두 번 읽어 견준다. 하나라도 이보다 다르면 뉴럴 엔진을 믿지 않는다.
    private static let checks = 3
    private static let same: Float = 0.97

    private let url: URL
    private let lock = NSLock()
    // 아래 값은 lock을 잡고 쓴다.
    private var quick: MLModel?
    private var careful: MLModel?
    private var checked = 0

    /// `url`은 Xcode가 만든 SigLIP2.mlmodelc.
    public init(model url: URL) throws {
        self.url = url
        #if targetEnvironment(simulator)
        careful = try Self.load(url, .cpuOnly)
        #else
        // 화면을 그리는 GPU는 쓰지 않는다. 학습하는 동안에도 앱이 부드러워야 한다.
        quick = try? Self.load(url, .cpuAndNeuralEngine)
        if quick == nil { careful = try Self.load(url, .cpuOnly) }
        #endif
    }

    static func load(_ url: URL, _ units: MLComputeUnits) throws -> MLModel {
        let setup = MLModelConfiguration()
        setup.computeUnits = units
        return try MLModel(contentsOf: url, configuration: setup)
    }

    /// 사진은 미리 바로 세워서 준다. AI가 배운 방식대로 비율을 무시하고 정사각형에 맞춘다.
    /// 뉴럴 엔진이 못 읽거나 이상한 값을 주면 느려도 CPU로 읽는다.
    public func read(_ picture: CGImage) throws -> [Float]? {
        guard let square = Self.square(picture) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let quick {
            let value = try? Self.ask(quick, square)
            if let value, checked >= Self.checks { return value }
            let truth = try Self.ask(slow(), square)
            guard let truth else { return value }
            if let value, Lesson.dot(Lesson.unit(value), Lesson.unit(truth)) >= Self.same { checked += 1 } else { self.quick = nil }
            return truth
        }
        return try Self.ask(slow(), square)
    }

    private func slow() throws -> MLModel {
        if let careful { return careful }
        let made = try Self.load(url, .cpuOnly)
        careful = made
        return made
    }

    static func ask(_ model: MLModel, _ square: CVPixelBuffer) throws -> [Float]? {
        let input = try MLDictionaryFeatureProvider(dictionary: ["photo": MLFeatureValue(pixelBuffer: square)])
        guard let print = try model.prediction(from: input).featureValue(for: "print")?.multiArrayValue else { return nil }
        let values = (0..<print.count).map { print[$0].floatValue }
        return values.allSatisfy(\.isFinite) && values.contains { $0 != 0 } ? values : nil
    }

    static func square(_ picture: CGImage) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &made)
        guard let buffer = made, CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: side, height: side)
        // 투명한 곳은 흰색으로 본다.
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(all)
        context.interpolationQuality = .high
        context.draw(picture, in: all)
        return buffer
    }
}
#endif
