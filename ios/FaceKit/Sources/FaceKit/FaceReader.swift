#if canImport(CoreML) && canImport(Vision)
import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import Vision

/// 사진에서 얼굴을 찾아 값으로 바꾼다. 얼굴 찾기는 애플 Vision, 사람 구분은 앱에 넣은 AuraFace가 한다.
/// 모두 이 기기 안에서 돌아가고, 사진과 얼굴 값은 밖으로 나가지 않는다.
public final class FaceReader: @unchecked Sendable {
    // MLModel.prediction은 여러 곳에서 동시에 불러도 된다. 나머지 값은 바뀌지 않는다.
    private let model: MLModel

    /// `url`은 Xcode가 만든 AuraFace.mlmodelc.
    public init(model url: URL) throws {
        let setup = MLModelConfiguration()
        #if targetEnvironment(simulator)
        setup.computeUnits = .cpuOnly
        #else
        setup.computeUnits = .all
        #endif
        model = try MLModel(contentsOf: url, configuration: setup)
    }

    #if targetEnvironment(simulator)
    /// Vision이 무엇을 찾았는지 글로 적는다. 화면을 찍을 때 확인하는 데만 쓴다.
    public static func explain(_ picture: CGImage) -> String {
        let boxes = VNDetectFaceRectanglesRequest(), marks = VNDetectFaceLandmarksRequest()
        do { try VNImageRequestHandler(cgImage: picture).perform([boxes, marks]) } catch { return "error \(error)" }
        let width = Double(picture.width), height = Double(picture.height)
        return "boxes \(boxes.results?.count ?? -1) " + (marks.results ?? []).map { face in
            let align = Self.marks(face, width: width, height: height).flatMap { FaceAlign($0) }
            return "conf \(face.confidence) marks \(face.landmarks != nil) yaw \(face.yaw?.doubleValue ?? 9) scale \(align?.scale ?? -1)"
        }.joined(separator: "; ")
    }
    #endif

    /// 사진은 미리 바로 세워서 준다.
    public func read(_ picture: CGImage) throws -> [FoundFace] {
        let request = VNDetectFaceLandmarksRequest()
        #if targetEnvironment(simulator)
        // 시뮬레이터에는 뉴럴 엔진이 없어 CPU로만 돌아간다.
        for (stage, devices) in try request.supportedComputeStageDevices {
            if let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) { request.setComputeDevice(cpu, for: stage) }
        }
        #endif
        try VNImageRequestHandler(cgImage: picture).perform([request])
        let width = Double(picture.width), height = Double(picture.height)
        return try (request.results ?? []).compactMap { face -> FoundFace? in
            guard face.confidence >= 0.5, let marks = Self.marks(face, width: width, height: height), let align = FaceAlign(marks),
                  let crop = Self.crop(picture, align) else { return nil }
            guard let print = try print(of: crop) else { return nil }
            let box = face.boundingBox
            let turned = abs(face.yaw?.doubleValue ?? 0) > 0.8
            return FoundFace(box: FaceBox(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height),
                             clear: align.scale <= Self.mostEnlarged && !turned, print: print)
        }
    }

    /// 바로 세운 112×112 얼굴 하나를 값으로 바꾼다.
    func print(of crop: CVPixelBuffer) throws -> FacePrint? {
        let input = try MLDictionaryFeatureProvider(dictionary: ["face": MLFeatureValue(pixelBuffer: crop)])
        return try model.prediction(from: input).featureValue(for: "print")?.multiArrayValue.flatMap { FacePrint($0.floats) }
    }

    /// 원래 얼굴이 이보다 작으면(112칸으로 2배 넘게 키우면) 흐려서 믿기 어렵다.
    static let mostEnlarged = 2.0

    static func marks(_ face: VNFaceObservation, width: Double, height: Double) -> FiveMarks? {
        #if targetEnvironment(simulator)
        // 시뮬레이터의 Vision은 눈코입 자리를 엉뚱하게 준다(애플 포럼 690605). 화면을 볼 수 있게 얼굴 상자로 어림한다.
        let box = face.boundingBox, turn = face.roll?.doubleValue ?? 0
        func spot(_ x: Double, _ y: Double) -> FacePoint {
            let dx = (x - 0.5) * box.width * width, dy = (y - 0.5) * box.height * height
            return FacePoint(box.midX * width + dx * cos(turn) + dy * sin(turn), (1 - box.midY) * height - dx * sin(turn) + dy * cos(turn))
        }
        return FiveMarks(leftEye: spot(0.3, 0.32), rightEye: spot(0.7, 0.32), nose: spot(0.5, 0.55), leftMouth: spot(0.34, 0.76), rightMouth: spot(0.66, 0.76))
        #else
        guard let all = face.landmarks else { return nil }
        func points(_ region: VNFaceLandmarkRegion2D?) -> [FacePoint] {
            (region?.pointsInImage(imageSize: CGSize(width: width, height: height)) ?? []).map { FacePoint($0.x, height - $0.y) }
        }
        func middle(_ points: [FacePoint]) -> FacePoint? {
            guard !points.isEmpty else { return nil }
            let n = Double(points.count)
            return FacePoint(points.reduce(0) { $0 + $1.x } / n, points.reduce(0) { $0 + $1.y } / n)
        }
        guard var left = middle(points(all.leftEye)), var right = middle(points(all.rightEye)) else { return nil }
        let lips = points(all.outerLips), crest = points(all.noseCrest)
        guard lips.count >= 2, !crest.isEmpty else { return nil }
        // 얼굴이 기울어도 되도록, 두 눈을 잇는 방향으로 입꼬리를 찾는다.
        let roll = face.roll?.doubleValue ?? 0
        if abs(roll) < .pi / 2, left.x > right.x { swap(&left, &right) }
        let dx = right.x - left.x, dy = right.y - left.y
        func along(_ p: FacePoint) -> Double { p.x * dx + p.y * dy }
        func down(_ p: FacePoint) -> Double { p.y * dx - p.x * dy }
        return FiveMarks(leftEye: left, rightEye: right, nose: crest.max { down($0) < down($1) }!,
                         leftMouth: lips.min { along($0) < along($1) }!, rightMouth: lips.max { along($0) < along($1) }!)
        #endif
    }

    static func crop(_ picture: CGImage, _ align: FaceAlign) -> CVPixelBuffer? {
        let side = FaceAlign.side
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &made)
        guard let buffer = made, CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        // CGContext는 왼쪽 아래가 원점이라 뒤집은 뒤 맞춘다. 사진을 그릴 때 다시 한 번 뒤집어 바로 세운다.
        context.translateBy(x: 0, y: Double(side))
        context.scaleBy(x: 1, y: -1)
        context.concatenate(CGAffineTransform(a: align.a, b: align.b, c: -align.b, d: align.a, tx: align.tx, ty: align.ty))
        context.translateBy(x: 0, y: Double(picture.height))
        context.scaleBy(x: 1, y: -1)
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        return buffer
    }
}

private extension MLMultiArray {
    var floats: [Float] { (0..<count).map { self[$0].floatValue } }
}
#endif
