import Photos
import UIKit

/// 뒤에서 살펴볼 때 쓰는 작은 사진 한 장. 부른 자리에서 기다렸다가 받는다.
enum Still {
    /// 아이폰이 만들어 둔 작은 사진부터 찾고, 없으면 기기에 있는 원본에서 만든다. `cloud`가 아니면 내려받지 않는다.
    static func image(of asset: PHAsset, side: CGFloat, fill: Bool = false, cloud: Bool = false) -> UIImage? {
        func ask(_ mode: PHImageRequestOptionsDeliveryMode) -> UIImage? {
            let options = PHImageRequestOptions()
            options.isSynchronous = true
            options.deliveryMode = mode
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = cloud
            var picture: UIImage?
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: fill ? .aspectFill : .aspectFit, options: options) { image, _ in
                picture = image
            }
            return picture
        }
        #if targetEnvironment(simulator)
        // 시뮬레이터는 작은 사진을 만들어 두지 않아 천 장을 읽는 데 몇 분이 걸린다. 손가락 동작만 볼 때는 건너뛴다.
        if !cloud, UserDefaults.standard.bool(forKey: "pretend") { return ask(.fastFormat) }
        #endif
        return cloud ? ask(.highQualityFormat) : ask(.fastFormat) ?? ask(.highQualityFormat)
    }
}

/// 빌드 서버에서 무엇이 오래 걸렸는지 보려고 적는다. 아이폰에서는 아무것도 하지 않는다.
enum Trace {
    #if targetEnvironment(simulator)
    private static let queue = DispatchQueue(label: "trace")
    private static let born: Date = {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&name, 4, &info, &size, nil, 0)
        let at = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(at.tv_sec) + Double(at.tv_usec) / 1e6)
    }()
    static func note(_ words: @autoclosure () -> String) {
        let now = Date(), line = String(format: "%.1f %d +%.2f %@\n", now.timeIntervalSince1970, getpid(), now.timeIntervalSince(born), words())
        queue.async {
            let file = URL.documentsDirectory.appending(path: "trace.txt")
            if let handle = try? FileHandle(forWritingTo: file) { _ = try? handle.seekToEnd(); try? handle.write(contentsOf: Data(line.utf8)); try? handle.close() }
            else { try? Data(line.utf8).write(to: file) }
        }
    }
    #else
    @inline(__always) static func note(_ words: @autoclosure () -> String) {}
    #endif
}
