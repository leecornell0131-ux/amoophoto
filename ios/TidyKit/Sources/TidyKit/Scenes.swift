import Foundation

/// 영상에서 볼 장면을 고르고, 장면마다 본 것을 모아 영상이 무엇인지 정한다.
public enum Scenes {
    /// 앞뒤 끝은 흔들리거나 까만 때가 많아 비켜 간다.
    public static func seconds(of duration: TimeInterval) -> [TimeInterval] {
        guard duration > 0 else { return [0] }
        let count = duration < 2 ? 1 : duration < 8 ? 3 : 5
        return (0..<count).map { duration * (Double($0) + 0.5) / Double(count) }
    }

    /// `kinds`는 장면마다 본 종류, 모르면 음수. 스쳐 지나간 것으로 정하지 않게, 장면이 셋 넘으면 두 장면은 같아야 한다.
    public static func kind(_ kinds: [Int]) -> Int {
        let count = Dictionary(grouping: kinds.filter { $0 >= 0 }) { $0 }.mapValues(\.count)
        guard let top = count.values.max(), top >= (kinds.count > 3 ? 2 : 1) else { return -1 }
        let best = count.filter { $0.value == top }
        // 비기면 무엇이라고 말할 수 없다.
        return best.count == 1 ? best.first!.key : -1
    }
}
