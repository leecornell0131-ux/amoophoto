import Metal
import QuartzCore
import TidyKit
import UIKit

/// 사진 한 장이 별 하나. 수천 개라 화면 카드로 직접 그린다. 반짝임은 카드 안에서 계산해, 멈춰 있을 때는 자리를 다시 셈하지 않는다.
@MainActor
final class StarField {
    struct Spark {
        var at: SIMD2<Float>
        var size: Float
        /// 별마다 다른 반짝임.
        var phase: Float
        /// 빛깔과 진하기.
        var light: SIMD4<Float>
    }
    private struct Room { var size: SIMD2<Float>; var scale: Float; var time: Float; var twinkle: Float; var spare: Float = 0 }

    /// 한 묶음에서 별 하나의 자리. 카드 폭을 100으로 본다.
    struct Star { var id: PhotoID; var x, y, size: Double; var lag: Double; var phase: Float; var light: SIMD3<Float> }

    let layer = CAMetalLayer()
    private let queue: MTLCommandQueue
    private let pipe: MTLRenderPipelineState
    private var rooms: [MTLBuffer?] = [nil, nil, nil]
    private var turn = 0
    private var count = 0
    private let gate = DispatchSemaphore(value: 3)
    private var born = CACurrentMediaTime()

    private static let code = """
    #include <metal_stdlib>
    using namespace metal;
    struct Spark { float2 at; float size; float phase; float4 light; };
    struct Room { float2 size; float scale; float time; float twinkle; float spare; };
    struct Dot { float4 at [[position]]; float size [[point_size]]; float4 light; };
    vertex Dot starVertex(uint i [[vertex_id]], const device Spark *all [[buffer(0)]], constant Room &room [[buffer(1)]]) {
        Spark s = all[i];
        Dot out;
        out.at = float4(s.at.x / room.size.x * 2 - 1, 1 - s.at.y / room.size.y * 2, 0, 1);
        out.size = max(1.0, s.size * room.scale);
        float wave = sin(room.time * (0.4 + fract(s.phase * 7.31) * 1.3) + s.phase);
        out.light = float4(s.light.rgb, s.light.a * (1 - room.twinkle * (0.5 - 0.5 * wave)));
        return out;
    }
    fragment float4 starFragment(Dot in [[stage_in]], float2 p [[point_coord]]) {
        float d = length(p - 0.5) * 2;
        float core = 1 - smoothstep(0.08, 0.2, d);
        float glow = pow(saturate(1 - d), 2.6);
        float3 c = in.light.rgb * glow * 0.9 + mix(in.light.rgb, float3(1), 0.75) * core;
        return float4(c * in.light.a, 0);
    }
    """

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.code, options: nil) else { return nil }
        let plan = MTLRenderPipelineDescriptor()
        plan.vertexFunction = library.makeFunction(name: "starVertex")
        plan.fragmentFunction = library.makeFunction(name: "starFragment")
        // 빛은 겹칠수록 밝아진다.
        let paint = plan.colorAttachments[0]!
        paint.pixelFormat = .bgra8Unorm
        paint.isBlendingEnabled = true
        paint.sourceRGBBlendFactor = .one
        paint.destinationRGBBlendFactor = .one
        paint.sourceAlphaBlendFactor = .one
        paint.destinationAlphaBlendFactor = .one
        guard let pipe = try? device.makeRenderPipelineState(descriptor: plan) else { return nil }
        self.queue = queue
        self.pipe = pipe
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = false
        layer.framebufferOnly = true
        // 별이 카드보다 한 박자 늦게 움직이지 않도록 다른 그림과 같은 순간에 내보낸다.
        layer.presentsWithTransaction = true
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
    }

    func resize(_ frame: CGRect, scale: CGFloat) {
        layer.frame = frame
        layer.contentsScale = scale
        layer.drawableSize = CGSize(width: frame.width * scale, height: frame.height * scale)
    }

    /// `sparks`가 없으면 지난번 별을 그 자리에서 반짝이게만 한다.
    func draw(_ sparks: [Spark]?, twinkling: Bool) {
        let size = layer.bounds.size
        guard size.width > 0, let device = layer.device else { return }
        gate.wait()
        if let sparks {
            turn = (turn + 1) % rooms.count
            count = sparks.count
            let need = max(1, count) * MemoryLayout<Spark>.stride
            if (rooms[turn]?.length ?? 0) < need { rooms[turn] = device.makeBuffer(length: need * 3 / 2, options: .storageModeShared) }
            sparks.withUnsafeBytes { raw in if let from = raw.baseAddress, count > 0 { rooms[turn]?.contents().copyMemory(from: from, byteCount: count * MemoryLayout<Spark>.stride) } }
        }
        guard let drawable = layer.nextDrawable(), let work = queue.makeCommandBuffer() else { gate.signal(); return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let pen = work.makeRenderCommandEncoder(descriptor: pass) {
            if count > 0, let room = rooms[turn] {
                var info = Room(size: SIMD2(Float(size.width), Float(size.height)), scale: Float(layer.contentsScale),
                                time: Float((CACurrentMediaTime() - born).truncatingRemainder(dividingBy: 3_600)), twinkle: twinkling ? 0.5 : 0)
                pen.setRenderPipelineState(pipe)
                pen.setVertexBuffer(room, offset: 0, index: 0)
                pen.setVertexBytes(&info, length: MemoryLayout<Room>.stride, index: 1)
                pen.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
            }
            pen.endEncoding()
        }
        work.addCompletedHandler { [gate] _ in gate.signal() }
        work.commit()
        work.waitUntilScheduled()
        drawable.present()
    }

    // MARK: 별자리

    static let most = 260

    /// 사진의 색을 가장 밝게 끌어올린 별빛. 아직 모르면 푸른 흰빛이다.
    static func glow(_ color: UIColor?) -> SIMD3<Float> {
        guard let color else { return SIMD3(0.78, 0.85, 1) }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let top = max(red, green, blue, 0.01)
        return SIMD3(Float(red / top), Float(green / top), Float(blue / top))
    }

    /// 폴더 둘레에 사진을 별로 뿌린다. 해바라기 씨처럼 고르게 놓고 조금씩 흩는다. 정리 전은 둥근 틀 없이 흩어진 별구름이다.
    static func cloud(_ node: MapNode, orb: Double, light: (PhotoID) -> UIColor?, photo: (PhotoID) -> Photo?) -> [Star] {
        let n = min(most, node.photos.count), loose = node.kind == .loose
        guard n > 0 else { return [] }
        var seed = 77
        for byte in node.id.utf8 { seed = (seed * 31 + Int(byte)) % 2_147_483_646 + 1 }
        func random() -> Double { seed = seed * 16_807 % 2_147_483_647; return Double(seed) / 2_147_483_647 }
        func spread() -> Double { random() + random() + random() + random() - 2 }
        let near = orb / 2 + 3, far = near + 9 + 17 * min(1, (Double(node.photos.count) / 500).squareRoot())
        return node.photos.prefix(n).enumerated().map { i, id in
            let turn = Double(i) * 2.399963, k = (Double(i) + 0.5) / Double(n)
            var r = (near * near + k * (far * far - near * near)).squareRoot()
            let stray = random() < 0.09 ? 2.4 : 1
            if loose { r = 10 + 44 * random().squareRoot() }
            let info = photo(id), size = info?.isFavorite == true ? 1.75 : info?.kind.isVideo == true ? 1.35 : 1
            return Star(id: id, x: cos(turn) * r + spread() * 3 * stray, y: sin(turn) * r + spread() * 3 * stray,
                        size: size, lag: random(), phase: Float(random() * 6.28), light: glow(light(id)))
        }
    }
}
