import BackgroundTasks
import CoreML
import Photos
import SwiftUI
import Vision

/// 충전 중이고 아이폰을 쓰지 않을 때, 앱을 켜 두지 않아도 남은 사진을 이어서 살펴본다.
/// 언제 깨워 줄지는 iOS가 정한다. 사용자가 아이폰을 집어 들면 바로 멈추고, 본 데까지 적어 둔다.
@MainActor
enum Night {
    nonisolated static let id = "com.leecornell.amoophoto.look"
    /// 지금 iOS가 깨워 준 시간인지. 이때는 앱이 뒤에 있어도, 저전력 모드여도 일한다.
    nonisolated(unsafe) private(set) static var on = false
    private static var task: BGTask?
    private static var watch: Task<Void, Never>?
    /// 일마다 이번에 본 장수.
    private static var tally: [String: Int] = [:]

    /// 앱이 다 켜지기 전에 불러야 한다.
    nonisolated static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            MainActor.assumeIsolated { begin(task) }
        }
        #if targetEnvironment(simulator)
        // 화면 없이 먼저 깨어났을 때처럼, 첫 화면보다 앞서 앱을 만든다.
        if UserDefaults.standard.bool(forKey: "nightCold") { DispatchQueue.main.async { MainActor.assumeIsolated { Trace.note("night cold"); _ = AppModel.shared } } }
        #endif
    }

    /// 아이폰 설정에서 "백그라운드 앱 새로 고침"을 꺼 두면 깨워 주지 않는다.
    static var possible: Bool { UIApplication.shared.backgroundRefreshStatus == .available }

    /// 다음에 깨워 달라고 부탁한다. 같은 부탁은 새것으로 바뀐다.
    static func plan(after wait: TimeInterval = 0) {
        let request = BGProcessingTaskRequest(identifier: id)
        // 충전 중에만. 이 조건이 있어야 iOS가 계산을 많이 한다고 앱을 끄지 않는다.
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = false
        if wait > 0 { request.earliestBeginDate = Date(timeIntervalSinceNow: wait) }
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 앱이 뒤로 갈 때. 본 데까지 적고 이어서 할 시간을 부탁한다.
    static func rest(_ app: AppModel) {
        guard !on, app.library.allowed else { return }
        plan()
        #if targetEnvironment(simulator)
        // 시뮬레이터는 깨워 주지 않는다. 뒤로 간 직후의 30초를 대신 쓴다.
        if UserDefaults.standard.bool(forKey: "night") {
            var ticket = UIBackgroundTaskIdentifier.invalid
            ticket = UIApplication.shared.beginBackgroundTask { stop() }
            watch = Task { await shift(app); UIApplication.shared.endBackgroundTask(ticket) }
            return
        }
        #endif
        if app.busy { Task { await app.keep() } }
    }

    private static func begin(_ next: BGTask) {
        // 도중에 앱이 꺼져도 다음이 있게 먼저 부탁해 둔다.
        plan(after: 3_600)
        // 허락을 묻는 창은 여기서 띄울 수 없고, 켠 뒤 한 번도 잠금을 풀지 않은 아이폰에서는 기록을 읽을 수 없다.
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard !on, access == .authorized || access == .limited, Store.readable("folders"), UIApplication.shared.applicationState != .active else { return next.setTaskCompleted(success: true) }
        task = next
        next.expirationHandler = { DispatchQueue.main.async { MainActor.assumeIsolated { stop() } } }
        watch = Task { await shift(AppModel.shared) }
    }

    /// 남은 일이 없거나 멈추라고 할 때까지.
    private static func shift(_ app: AppModel) async {
        on = true
        tally = [:]
        Trace.note("night on")
        await app.resume()
        while on, app.busy, !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
        // 멈추라고 했으면 `stop`이 마무리한다.
        if on { await finish(app, done: true) }
    }

    static func stop() {
        guard on else { return }
        on = false
        bank()
        watch?.cancel()
        Task { await finish(AppModel.shared, done: false) }
    }

    private static func finish(_ app: AppModel, done: Bool) async {
        on = false
        bank()
        let own = task
        task = nil
        await app.keep()
        Trace.note("night off, looked \(UserDefaults.standard.integer(forKey: "nightLooked")), done \(done)")
        // 다 봤으면 반나절 뒤에 새 사진만 보러 온다.
        plan(after: done ? 43_200 : 0)
        own?.setTaskCompleted(success: done)
    }

    /// 본 장수를 적는다. 앱을 여는 순간에 멈추면 바로 알려야 하므로 기다리지 않고 적는다.
    private static func bank() {
        let looked = tally.values.max() ?? 0
        tally = [:]
        if looked > 0 { UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "nightLooked") + looked, forKey: "nightLooked") }
    }

    static func count(_ job: String, _ photos: Int) { if on { tally[job, default: 0] += photos } }

    /// 사용자가 앱을 열었을 때. 그동안 한 일을 한 번만 알린다.
    static func morning(_ app: AppModel) {
        if on { stop() }
        app.learner.resume(in: app.library)
        let looked = UserDefaults.standard.integer(forKey: "nightLooked")
        guard looked > 0, app.library.loaded else { return }
        UserDefaults.standard.removeObject(forKey: "nightLooked")
        #if targetEnvironment(simulator)
        let least = 1
        #else
        let least = 50
        #endif
        // 날마다 찍은 몇 장까지 알리지는 않는다.
        if looked >= least, !app.asking { app.toast = .init(words: "충전하는 동안 사진 \(Say.count(looked))장을 살펴봤어요", old: nil) }
    }
}

extension AppModel {
    /// 아직 뒤에서 할 일이 남았는지.
    var busy: Bool { tints.working || sorter.busy || learner.running || twins.busy || whereabouts.busy || !library.measured }

    /// 멈췄던 일을 다시 한다. 앱이 화면 없이 깨어났으면 처음부터 연다.
    func resume() async {
        guard library.loaded else { return await start() }
        await library.reload()
        study()
        learner.resume(in: library)
        whereabouts.look(at: library)
    }

    /// 지금까지 본 것을 적어 둔다.
    func keep() async {
        tints.keep()
        sorter.keep()
        await twins.keep()
        await learner.keep()
    }
}

extension VNRequest {
    /// 앱이 뒤에 있으면 iOS가 GPU를 쓰지 못하게 한다. 뉴럴 엔진이나 CPU로 돌린다.
    func avoidGPU() {
        guard let stages = try? supportedComputeStageDevices else { return }
        for (stage, devices) in stages {
            let pick = devices.first { if case .neuralEngine = $0 { true } else { false } } ?? devices.first { if case .cpu = $0 { true } else { false } }
            if let pick { setComputeDevice(pick, for: stage) }
        }
    }
}
