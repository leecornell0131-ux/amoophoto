#if canImport(CoreML)
import CoreML
import ImageIO
import XCTest
@testable import TidyKit

/// 맥에서만 돈다. 앱에 넣는 사진 AI를 그대로 읽어, 줄이기 전 원래 AI와 같은 값이 나오는지 본다.
final class PhotoReaderTests: XCTestCase {
    func testSameValueAsOriginalModel() throws {
        let package = URL(filePath: #filePath).appending(path: "../../../../App/Models/SigLIP2.mlpackage").standardizedFileURL
        let reader = try PhotoReader(model: MLModel.compileModel(at: package))
        let fixtures = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(fixtures.appending(path: "photo.png") as CFURL, nil))
        let picture = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let mine = try XCTUnwrap(reader.read(picture))
        let original = try JSONDecoder().decode([Float].self, from: Data(contentsOf: fixtures.appending(path: "photo.json")))
        let likeness = Lesson.dot(Lesson.unit(mine), Lesson.unit(original))
        print("원래 AI와 닮은 정도", likeness)
        XCTAssertGreaterThan(likeness, 0.98)
        // 칩마다 계산 방식이 달라도 같은 값이어야 한다. 빌드 서버의 맥에는 뉴럴 엔진이 없을 수 있다.
        let compiled = try MLModel.compileModel(at: package), square = try XCTUnwrap(PhotoReader.square(picture))
        for units in [MLComputeUnits.cpuOnly, .cpuAndNeuralEngine] {
            let value = try XCTUnwrap(PhotoReader.ask(PhotoReader.load(compiled, units), square), "\(units.rawValue)")
            XCTAssertGreaterThan(Lesson.dot(Lesson.unit(value), Lesson.unit(original)), 0.98, "\(units.rawValue)")
        }
        let start = Date()
        for _ in 0..<20 { _ = try reader.read(picture) }
        print("한 장 읽는 시간(맥)", Date().timeIntervalSince(start) / 20 * 1_000, "ms")
    }
}
#endif
