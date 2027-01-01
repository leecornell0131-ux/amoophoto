import AVFoundation
import Photos
import PhotosUI
import TidyKit
import UIKit

/// 넘겨 보는 사진 한 장. 두 번 누르면 화면에 꽉 차게, 두 손가락으로는 마음대로 커진다.
@MainActor
final class PhotoPage: UIViewController, UIScrollViewDelegate {
    let id: PhotoID
    var tapped: () -> Void = {}
    private let asset: PHAsset, thumbs: Thumbs, state: ViewerState
    private let scroll = UIScrollView(), picture = UIImageView()
    private var request: PHImageRequestID?, liveRequest: PHImageRequestID?
    private var live: PHLivePhotoView?
    private var film: AVPlayerLayer?
    private var clock: Any?, ending: NSObjectProtocol?
    private var showing = false

    init(id: PhotoID, asset: PHAsset, thumbs: Thumbs, state: ViewerState) {
        self.id = id
        self.asset = asset
        self.thumbs = thumbs
        self.state = state
        super.init(nibName: nil, bundle: nil)
        picture.image = thumbs.image(id, .card)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var isVideo: Bool { asset.mediaType == .video }

    /// 화면에 알맞게 들어간 크기.
    static func fit(_ asset: PHAsset, in size: CGSize) -> CGSize {
        let w = CGFloat(max(1, asset.pixelWidth)), h = CGFloat(max(1, asset.pixelHeight)), k = min(size.width / w, size.height / h)
        return CGSize(width: w * k, height: h * k)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        scroll.delegate = self
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.decelerationRate = .fast
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.isUserInteractionEnabled = true
        picture.isAccessibilityElement = true
        picture.accessibilityLabel = isVideo ? "영상" : "사진"
        scroll.addSubview(picture)
        view.addSubview(scroll)
        let twice = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tap))
        once.require(toFail: twice)
        scroll.addGestureRecognizer(twice)
        scroll.addGestureRecognizer(once)
        let screen = view.bounds.size, side = max(screen.width, screen.height) * 3
        request = thumbs.full(asset, side: side) { [weak self] in self?.picture.image = $0 }
        if asset.mediaSubtypes.contains(.photoLive) { loadLive(side) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard scroll.frame != view.bounds, view.bounds.width > 0 else { return }
        scroll.zoomScale = 1
        scroll.frame = view.bounds
        let fit = Self.fit(asset, in: view.bounds.size)
        picture.frame = CGRect(origin: .zero, size: fit)
        scroll.contentSize = fit
        scroll.maximumZoomScale = isVideo ? 1 : max(5, fill * 1.5)
        live?.frame = picture.bounds
        film?.frame = picture.bounds
        center()
    }

    private var fill: CGFloat {
        let fit = Self.fit(asset, in: view.bounds.size)
        return max(view.bounds.width / fit.width, view.bounds.height / fit.height)
    }

    /// 화면보다 작은 쪽은 가운데에 둔다.
    private func center() {
        let size = scroll.bounds.size, own = picture.frame.size
        let x = max(0, (size.width - own.width) / 2), y = max(0, (size.height - own.height) / 2)
        scroll.contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        showing = true
        state.zoomed = false
        if isVideo { startVideo() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        showing = false
        scroll.zoomScale = 1
        stopVideo()
    }

    deinit {
        if let request { PHImageManager.default().cancelImageRequest(request) }
        if let liveRequest { PHImageManager.default().cancelImageRequest(liveRequest) }
    }

    // MARK: 확대

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { isVideo ? nil : picture }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        center()
        if showing { state.zoomed = scroll.zoomScale > 1.01 }
    }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { if !state.bare { tapped() } }

    @objc private func tap() { tapped() }

    @objc private func doubleTap(_ gesture: UITapGestureRecognizer) {
        guard !isVideo else { return }
        if scroll.zoomScale > 1.01 { return scroll.setZoomScale(1, animated: true) }
        let k = fill > 1.25 ? fill : 2.5, p = gesture.location(in: picture), w = scroll.bounds.width / k, h = scroll.bounds.height / k
        scroll.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
    }

    // MARK: 라이브 포토

    /// 길게 누르면 움직인다.
    private func loadLive(_ side: CGFloat) {
        let options = PHLivePhotoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        liveRequest = PHImageManager.default().requestLivePhoto(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options) { [weak self] photo, _ in
            guard let self, let photo else { return }
            let live = self.live ?? {
                let view = PHLivePhotoView(frame: self.picture.bounds)
                view.contentMode = .scaleAspectFill
                self.picture.addSubview(view)
                self.live = view
                return view
            }()
            live.livePhoto = photo
        }
    }

    // MARK: 영상

    private func startVideo() {
        guard film == nil else { return }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self, let item, self.showing, self.film == nil else { return }
                self.play(item)
            }
        }
    }

    private func play(_ item: AVPlayerItem) {
        let player = AVPlayer(playerItem: item), film = AVPlayerLayer(player: player)
        film.frame = picture.bounds
        film.videoGravity = .resizeAspect
        picture.layer.addSublayer(film)
        self.film = film
        state.length = asset.duration
        state.time = 0
        state.player = player
        state.isPlaying = true
        clock = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak state] time in
            MainActor.assumeIsolated {
                guard let state, state.player === player, !state.scrubbing else { return }
                state.time = time.seconds
            }
        }
        ending = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak state] _ in
            MainActor.assumeIsolated {
                state?.isPlaying = false
                state?.time = 0
                player.seek(to: .zero)
            }
        }
        state.applyMute()
        player.play()
    }

    private func stopVideo() {
        guard let film else { return }
        film.player?.pause()
        if let clock { film.player?.removeTimeObserver(clock) }
        if let ending { NotificationCenter.default.removeObserver(ending) }
        if state.player === film.player { state.player = nil }
        film.removeFromSuperlayer()
        self.film = nil
        clock = nil
        ending = nil
    }
}
