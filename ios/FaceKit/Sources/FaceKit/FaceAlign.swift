import Foundation

public struct FacePoint: Equatable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// 두 눈, 코끝, 입꼬리. 왼쪽과 오른쪽은 사진을 보는 사람 기준이고, y는 아래로 갈수록 커진다.
public struct FiveMarks: Equatable, Sendable {
    public var leftEye, rightEye, nose, leftMouth, rightMouth: FacePoint
    public init(leftEye: FacePoint, rightEye: FacePoint, nose: FacePoint, leftMouth: FacePoint, rightMouth: FacePoint) {
        self.leftEye = leftEye; self.rightEye = rightEye; self.nose = nose
        self.leftMouth = leftMouth; self.rightMouth = rightMouth
    }
    var all: [FacePoint] { [leftEye, rightEye, nose, leftMouth, rightMouth] }
}

/// 기울어진 얼굴을 바로 세우고 크기를 맞추는 변환. x' = a·x − b·y + tx, y' = b·x + a·y + ty.
public struct FaceAlign: Equatable, Sendable {
    public var a, b, tx, ty: Double

    /// 얼굴 AI가 배울 때 쓴 얼굴 칸의 크기와 자리.
    public static let side = 112
    static let target = FiveMarks(leftEye: FacePoint(38.2946, 51.6963), rightEye: FacePoint(73.5318, 51.5014), nose: FacePoint(56.0252, 71.7366),
                                  leftMouth: FacePoint(41.5493, 92.3655), rightMouth: FacePoint(70.7299, 92.2041))

    /// 다섯 점이 정해진 자리에 가장 가깝게 오도록 돌리고 키우고 옮긴다. 점이 모두 겹치면 nil.
    public init?(_ marks: FiveMarks) {
        let from = marks.all, to = Self.target.all, n = Double(from.count)
        let fx = from.reduce(0) { $0 + $1.x } / n, fy = from.reduce(0) { $0 + $1.y } / n
        let gx = to.reduce(0) { $0 + $1.x } / n, gy = to.reduce(0) { $0 + $1.y } / n
        var spread = 0.0, along = 0.0, across = 0.0
        for (p, q) in zip(from, to) {
            let px = p.x - fx, py = p.y - fy, qx = q.x - gx, qy = q.y - gy
            spread += px * px + py * py
            along += px * qx + py * qy
            across += px * qy - py * qx
        }
        guard spread > 1e-9 else { return nil }
        a = along / spread
        b = across / spread
        tx = gx - a * fx + b * fy
        ty = gy - b * fx - a * fy
    }

    public func apply(_ p: FacePoint) -> FacePoint { FacePoint(a * p.x - b * p.y + tx, b * p.x + a * p.y + ty) }

    /// 얼굴을 몇 배로 키웠는지. 1보다 많이 크면 원래 얼굴이 작아서 흐리다.
    public var scale: Double { (a * a + b * b).squareRoot() }
}
