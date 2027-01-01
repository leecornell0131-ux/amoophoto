#if canImport(CoreML) && canImport(Vision)
import CoreGraphics
import CoreML
import CoreVideo
import ImageIO
import XCTest
@testable import FaceKit

/// 맥에서만 돈다. 앱에 넣는 얼굴 AI를 그대로 읽어, 원래 AI와 같은 값이 나오는지 본다.
final class FaceReaderTests: XCTestCase {
    private static let reader: Result<FaceReader, Error> = Result {
        let package = URL(filePath: #filePath).appending(path: "../../../../App/Models/AuraFace.mlpackage").standardizedFileURL
        return try FaceReader(model: MLModel.compileModel(at: package))
    }

    private func picture(_ name: String) throws -> CGImage {
        let url = Bundle.module.bundleURL.appending(path: "Fixtures/\(name)")
        let inside = Bundle.module.url(forResource: "Fixtures", withExtension: nil)?.appending(path: name) ?? url
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(inside as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func numbers<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appending(path: name)
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private func turned(_ picture: CGImage, by angle: Double) throws -> CGImage {
        let w = picture.width, h = picture.height
        let context = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.translateBy(x: Double(w) / 2, y: Double(h) / 2)
        context.rotate(by: angle)
        context.draw(picture, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        return try XCTUnwrap(context.makeImage())
    }

    /// 색 순서, 위아래, 줄인 AI가 모두 맞아야 통과한다.
    func testSameValueAsOriginalModel() throws {
        let still = try XCTUnwrap(FaceAlign(FaceAlign.target))
        let crop = try XCTUnwrap(FaceReader.crop(picture("crop.png"), still))
        let mine = try XCTUnwrap(Self.reader.get().print(of: crop))
        let original = try XCTUnwrap(FacePrint(numbers([Float].self, "crop.json")))
        print("원래 AI와 닮은 정도", mine.likeness(original))
        XCTAssertGreaterThan(mine.likeness(original), 0.99)
    }

    func testFindsAndAlignsFace() throws {
        let photo = try picture("astronaut.jpg")
        let found = try Self.reader.get().read(photo)
        XCTAssertEqual(found.count, 1)
        let face = try XCTUnwrap(found.first)
        XCTAssertTrue(face.clear)
        // Vision이 찾은 눈코입으로 세워도 원래 방식과 거의 같은 값이 나와야 한다.
        let original = try XCTUnwrap(FacePrint(numbers([Float].self, "crop.json")))
        print("Vision으로 세웠을 때", face.print.likeness(original))
        XCTAssertGreaterThan(face.print.likeness(original), 0.8)
        let eye = try numbers([[Double]].self, "marks.json")[0]
        XCTAssertTrue(face.box.x * 512 < eye[0] && eye[0] < (face.box.x + face.box.width) * 512)
        XCTAssertTrue(face.box.y * 512 < eye[1] && eye[1] < (face.box.y + face.box.height) * 512, "위아래가 뒤집히지 않았다")

        for angle in [-0.5, 0.35] {
            let tilted = try XCTUnwrap(Self.reader.get().read(turned(photo, by: angle)).first)
            print("기울기", angle, tilted.print.likeness(face.print))
            XCTAssertGreaterThan(tilted.print.likeness(face.print), 0.75)
        }
    }

    func testSpeed() throws {
        let photo = try picture("astronaut.jpg"), reader = try Self.reader.get()
        _ = try reader.read(photo)
        let start = Date()
        for _ in 0..<10 { _ = try reader.read(photo) }
        print("사진 한 장에 걸린 시간(초)", Date().timeIntervalSince(start) / 10)
    }
}
#endif
