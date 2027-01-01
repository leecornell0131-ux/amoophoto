import Metal
import MetalKit
import QuartzCore
import TidyKit
import UIKit

/// 우주와 지구를 그린다. 점마다 눈에서 시선을 쏘아 공을 맞히므로 아무리 가까이 가도 모서리가 보이지 않는다.
/// 해는 지구 뒤(일식)에 있다가 들어가는 동안 왼쪽 위로 떠오른다.
@MainActor
final class EarthGlobe {
    /// 화면 카드에 넘기는 값. 네 칸씩만 써서 양쪽의 자리가 어긋나지 않는다.
    private struct Frame {
        var east, north, up, sun: SIMD4<Float>
        /// 폭, 높이, 한 점의 픽셀 수, 눈에서 화면까지.
        var size: SIMD4<Float>
        /// 눈에서 땅까지, 화면에서 지구의 반지름, 펴진 정도, 고르게 밝은 정도.
        var place: SIMD4<Float>
        /// 펴진 지도의 가운데 x, y와 한 단위의 크기, 지구 반지름이 몇 점인지.
        var sheet: SIMD4<Float>
        /// 하늘, 지구, 구름, 빛무리의 진하기.
        var mood: SIMD4<Float>
        /// 구름이 흐른 만큼, 한국과 일본의 자세한 사진의 진하기.
        var more: SIMD4<Float>
    }
    private enum Picture: Int, CaseIterable { case world, night, clouds, asia, dust, tile }

    let layer = CAMetalLayer()
    private let queue: MTLCommandQueue
    /// 셰이더. 앱을 켤 때가 아니라 처음 들어갈 때 뒤에서 만든다.
    private var pipe: MTLRenderPipelineState?
    /// 셰이더를 만들지 못했다. 그러면 애플 지도만 쓴다.
    private(set) var broken = false
    private var pictures: [Picture: MTLTexture] = [:]
    private var blank: MTLTexture?
    private var loading = false
    private let gate = DispatchSemaphore(value: 3)
    private let born = CACurrentMediaTime()
    /// 그림을 다 읽었는지. 그 전에는 일식이 그대로 남아 있다.
    var ready: Bool { pipe != nil && Picture.allCases.allSatisfy { pictures[$0] != nil } }

    nonisolated static let code = """
    #include <metal_stdlib>
    using namespace metal;
    struct Frame { float4 east, north, up, sun, size, place, sheet, mood, more; };
    struct Quad { float4 at [[position]]; };
    constexpr sampler flow(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);
    constexpr sampler wide(filter::linear, mip_filter::linear, address::repeat);
    constexpr sampler tight(filter::linear, mip_filter::linear, address::clamp_to_edge);

    vertex Quad earthVertex(uint i [[vertex_id]]) {
        Quad out;
        out.at = float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, 0.0, 1.0);
        return out;
    }

    static float2 paper(float3 w) { return float2(atan2(w.y, w.x) / 6.2831853 + 0.5, 0.5 - asin(clamp(w.z, -1.0, 1.0)) / 3.14159265); }

    static float3 halo(float t) {
        // 일식 둘레의 빛. 앱의 가운데 그림과 같은 색이다.
        if (t < 0.0 || t > 1.0) { return float3(0.0); }
        float3 a = float3(1.0, 0.933, 0.839) * 0.62, b = float3(1.0, 0.863, 0.706) * 0.3, c = float3(0.745, 0.769, 0.882) * 0.1;
        if (t < 0.1) { return mix(a, b, t / 0.1); }
        if (t < 0.35) { return mix(b, c, (t - 0.1) / 0.25); }
        return mix(c, float3(0.0), (t - 0.35) / 0.65);
    }

    fragment float4 earthFragment(Quad in [[stage_in]], constant Frame &f [[buffer(0)]],
                                  texture2d<float> world [[texture(0)]], texture2d<float> night [[texture(1)]], texture2d<float> clouds [[texture(2)]],
                                  texture2d<float> asia [[texture(3)]], texture2d<float> dust [[texture(4)]], texture2d<float> tile [[texture(5)]]) {
        float2 p = in.at.xy / f.size.z, c = p - f.size.xy * 0.5;
        float eye = f.size.w, near = f.place.x, radius = f.place.y, flat_ = f.place.z, even = f.place.w, deep = 1.0 + near;

        // 하늘
        float4 out = float4(0.0);
        if (f.mood.x > 0.0) {
            float side = max(f.size.x, f.size.y) * 1.25;
            float3 sky = dust.sample(tight, c / side + 0.5).rgb;
            float4 far = tile.sample(wide, c / 460.0 + 0.5), close = tile.sample(wide, c.yx / 620.0 + 0.27);
            sky = sky * (1.0 - far.a) + far.rgb;
            sky = sky * (1.0 - close.a * 0.7) + close.rgb * 0.7;
            sky += halo((length(c) / radius - 0.94) / 1.46) * f.mood.w;
            out = float4(sky, 1.0) * f.mood.x;
        }

        // 지구
        float2 q = float2(c.x, -c.y) / eye;
        float bend = dot(q, q), l = sqrt(bend + 1.0);
        float3 d = float3(q, -1.0) / l;
        float reach = deep / l, miss = deep * sqrt(bend) / l;
        float k = reach * reach - near * (2.0 + near);
        float3 brow = float3(0.0, 0.0, deep) + d * reach;
        float rim = smoothstep(-0.35, 0.45, dot(brow / max(length(brow), 0.0001), f.sun.xyz));
        float4 earth = float4(0.0);
        float past = max(miss - 1.0, 0.0);
        float glow = exp(-past * (9.0 + 1.8 / max(near, 0.05))) * 0.62 + exp(-past * 60.0) * 0.5;
        earth.rgb = float3(0.28, 0.56, 1.0) * glow * rim * (1.0 - even * 0.4);
        earth.a = glow * rim * 0.35;
        if (flat_ >= 1.0) { earth = float4(0.0); }

        if (k > 0.0 || flat_ > 0.0) {
            float3 v = float3(0.0, 0.0, 1.0), w = f.up.xyz;
            if (flat_ < 1.0 && k > 0.0) {
                v = float3(0.0, 0.0, deep) + d * (reach - sqrt(k));
                w = v.x * f.east.xyz + v.y * f.north.xyz + v.z * f.up.xyz;
            }
            if (flat_ > 0.0) {
                float lon = f.sheet.x + c.x / f.sheet.z, lat = atan(sinh(f.sheet.y - c.y / f.sheet.z));
                float3 s = float3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat));
                w = normalize(mix(w, s, k > 0.0 ? flat_ : 1.0));
            }
            float facing = clamp(dot(v, -d), 0.0, 1.0);
            // 화면 한 점에 그림이 몇 점 들어가는지로 고를 크기를 정한다. 날짜 변경선에 금이 가지 않는다.
            float grain = f.sheet.w * f.size.z * sqrt(max(facing, 0.05));
            float2 u = paper(w);
            float3 g = world.sample(flow, u, level(max(0.0, log2(float(world.get_width()) / 6.2831853 / grain)))).rgb;
            float city = night.sample(flow, u, level(max(0.0, log2(float(night.get_width()) / 6.2831853 / grain)))).r;
            float sea = smoothstep(0.015, 0.075, g.b - g.r) * (1.0 - smoothstep(0.35, 0.6, g.g));
            // 깊은 바다의 검은 얼룩도 바다색으로 덮는다.
            sea = max(sea, 1.0 - smoothstep(0.05, 0.11, max(g.r, max(g.g, g.b))));
            g = mix(pow(g, float3(0.86)) * 1.12, float3(0.051, 0.145, 0.275), sea * mix(0.72, 1.0, even));
            if (f.more.y > 0.0) {
                float2 a = (float2(u.x * 360.0 - 180.0, 90.0 - u.y * 180.0) - float2(123.0, 31.0)) / float2(20.0, 10.0);
                float2 in_ = min(a, 1.0 - a) / float2(0.085, 0.17);
                float part = smoothstep(0.0, 1.0, min(in_.x, in_.y)) * f.more.y;
                if (part > 0.0) { g = mix(g, asia.sample(tight, float2(a.x, 1.0 - a.y), level(max(0.0, log2(8594.0 / grain)))).rgb, part); }
            }
            float sun = dot(v, f.sun.xyz), day = smoothstep(-0.14, 0.36, sun), fresnel = pow(1.0 - facing, 2.6), dusk = (sun - 0.02) / 0.07;
            float3 lit = g * (0.16 + 1.02 * smoothstep(-0.1, 0.8, sun)) + float3(1.0, 0.42, 0.16) * exp(-dusk * dusk) * 0.10;
            float3 dark = g * float3(0.018, 0.024, 0.05) + float3(1.0, 0.74, 0.42) * city * 1.25;
            float3 s = mix(dark, lit, day) + float3(0.26, 0.52, 1.0) * fresnel * (0.06 + 0.75 * day);
            s = mix(s, g, even);
            float px = 2.0 / eye * deep / f.size.z, edge = flat_ >= 1.0 ? 1.0 : 1.0 - smoothstep(1.0 - px, 1.0 + px, miss);
            earth = mix(earth, float4(s, 1.0), edge);
        }

        // 구름은 땅보다 조금 높은 공 위에 있다.
        if (f.mood.z > 0.0) {
            float R = 1.0 + min(0.012, near * 0.3), h = reach * reach - (deep * deep - R * R);
            if (h > 0.0) {
                float3 v = float3(0.0, 0.0, deep) + d * (reach - sqrt(h)), w = normalize(v.x * f.east.xyz + v.y * f.north.xyz + v.z * f.up.xyz);
                float2 u = paper(w) + float2(f.more.x, 0.0);
                float puff = smoothstep(0.04, 0.75, clouds.sample(flow, u, level(max(0.0, log2(float(clouds.get_width()) / 6.2831853 / (f.sheet.w * f.size.z))))).r);
                float light = mix(smoothstep(-0.1, 0.4, dot(v / R, f.sun.xyz)), 1.0, even);
                float a = puff * f.mood.z * (1.0 - smoothstep(R - 0.02, R, miss)) * (0.12 + 0.88 * light);
                earth = earth * (1.0 - a) + float4(float3(0.93, 0.96, 1.0) * (0.05 + 0.95 * light), 1.0) * a;
            }
        }
        earth *= f.mood.y;
        return out * (1.0 - earth.a) + earth;
    }
    """

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.queue = queue
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = false
        layer.framebufferOnly = true
        // 핀과 지구가 한 박자도 어긋나지 않게 같은 순간에 내보낸다.
        layer.presentsWithTransaction = true
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull(), "hidden": NSNull()]
    }

    nonisolated private static func build(_ device: MTLDevice) -> MTLRenderPipelineState? {
        guard let library = try? device.makeLibrary(source: code, options: nil) else { return nil }
        let plan = MTLRenderPipelineDescriptor()
        plan.vertexFunction = library.makeFunction(name: "earthVertex")
        plan.fragmentFunction = library.makeFunction(name: "earthFragment")
        plan.colorAttachments[0]?.pixelFormat = .bgra8Unorm
        return try? device.makeRenderPipelineState(descriptor: plan)
    }

    /// 셰이더와 그림을 뒤에서 준비한다. 여러 번 불러도 한 번만 읽는다.
    func load() {
        guard !ready, !broken, !loading, let device = layer.device else { return }
        loading = true
        let space = Skin.named("space"), dust = space.picture?.cgImage, tile = space.tile(UITraitCollection(displayScale: 3))?.cgImage
        let old = pipe
        Task {
            let shader = Task.detached(priority: .userInitiated) { () -> MTLRenderPipelineState? in old ?? Self.build(device) }
            let made = await Task.detached(priority: .userInitiated) { () -> [Picture: MTLTexture] in
                let loader = MTKTextureLoader(device: device)
                let options: [MTKTextureLoader.Option: Any] = [.generateMipmaps: true, .SRGB: false, .textureUsage: MTLTextureUsage.shaderRead.rawValue,
                                                               .textureStorageMode: MTLStorageMode.private.rawValue]
                var made: [Picture: MTLTexture] = [:]
                for (picture, name) in [(Picture.world, "world"), (.night, "night"), (.clouds, "clouds"), (.asia, "asia")] {
                    guard let url = Bundle.main.url(forResource: "earth-" + name, withExtension: "jpg") else { continue }
                    made[picture] = try? loader.newTexture(URL: url, options: options)
                }
                if let dust { made[.dust] = Self.plain(dust, device) }
                if let tile { made[.tile] = Self.plain(tile, device) }
                return made
            }.value
            pipe = await shader.value
            broken = pipe == nil
            pictures = made
            // 그림 하나를 못 읽어도 나머지로 그린다.
            for picture in Picture.allCases where pictures[picture] == nil { pictures[picture] = empty(device) }
            loading = false
        }
    }

    /// 앱이 그린 그림은 아이폰마다 색 형식이 달라서, 늘 같은 형식으로 옮겨 담는다.
    nonisolated private static func plain(_ image: CGImage, _ device: MTLDevice) -> MTLTexture? {
        let w = image.width, h = image.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        guard drawn, let made = device.makeTexture(descriptor: plan), let work = device.makeCommandQueue()?.makeCommandBuffer(), let pen = work.makeBlitCommandEncoder() else { return nil }
        made.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 4)
        pen.generateMipmaps(for: made)
        pen.endEncoding()
        work.commit()
        return made
    }

    /// 쓰지 않는 동안 자리를 비운다.
    func unload() { pictures = [:] }

    private func empty(_ device: MTLDevice) -> MTLTexture? {
        if let blank { return blank }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        blank = device.makeTexture(descriptor: plan)
        blank?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 4), bytesPerRow: 4)
        return blank
    }

    func resize(_ frame: CGRect, scale: CGFloat) {
        layer.frame = frame
        layer.contentsScale = scale
        layer.drawableSize = CGSize(width: frame.width * scale, height: frame.height * scale)
    }

    /// 들어가는 동안의 해. 뒤에서 떠올라 왼쪽 위에 자리 잡는다.
    nonisolated static func sun(_ dive: Double) -> SIMD3<Double> {
        let a = MapLayout.mix(178, 34, MapLayout.smooth(dive, 0.02, 0.9)) * .pi / 180
        return SIMD3(-sin(a) * 0.86, sin(a) * 0.5, cos(a))
    }

    func draw(_ look: GlobeLook, k: Double, dive: Double) {
        guard ready, let pipe, layer.bounds.width > 0 else { return }
        gate.wait()
        guard let drawable = layer.nextDrawable(), let work = queue.makeCommandBuffer() else { gate.signal(); return }
        func four(_ v: SIMD3<Double>) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), 0) }
        let time = CACurrentMediaTime() - born, even = MapLayout.smooth(log(k), 1, 2.6), cloud = (1 - MapLayout.smooth(log(k), 1.35, 2.9)) * 0.8
        var info = Frame(east: four(look.east), north: four(look.north), up: four(look.up), sun: four(Self.sun(dive)),
                         size: SIMD4(Float(look.width), Float(look.height), Float(layer.contentsScale), Float(look.eye)),
                         place: SIMD4(Float(look.near), Float(look.radius), Float(look.flat), Float(even)),
                         sheet: SIMD4(Float(look.sheet.x), Float(look.sheet.y), Float(look.sheet.unit), Float(look.scale)),
                         mood: SIMD4(Float(MapLayout.smooth(dive, 0.05, 0.4)), Float(MapLayout.smooth(dive, 0, 0.1)), Float(cloud), Float(1 - MapLayout.smooth(dive, 0.25, 0.95))),
                         more: SIMD4(Float((time * -0.00035).truncatingRemainder(dividingBy: 1)), Float(MapLayout.smooth(k, 3, 6.5)), 0, 0))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let pen = work.makeRenderCommandEncoder(descriptor: pass) {
            if dive > 0 {
                pen.setRenderPipelineState(pipe)
                pen.setFragmentBytes(&info, length: MemoryLayout<Frame>.stride, index: 0)
                for picture in Picture.allCases { pen.setFragmentTexture(pictures[picture], index: picture.rawValue) }
                pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            pen.endEncoding()
        }
        work.addCompletedHandler { [gate] _ in gate.signal() }
        work.commit()
        work.waitUntilScheduled()
        drawable.present()
    }
}
