import AVKit
import Flutter
import UIKit

final class PiliVideoSurface: UIView {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
  var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .black
    isUserInteractionEnabled = false
    displayLayer.videoGravity = .resizeAspect
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Owns AVKit's video source, never a second player or a second Now Playing writer.
final class PiliPictureInPicture: NSObject,
  AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
  let surface = PiliVideoSurface(frame: .zero)
  var event: ((String, [String: Any]) -> Void)?
  var action: ((String, [String: Any], @escaping () -> Void) -> Void)?
  private var controller: AVPictureInPictureController?
  private var possibleObservation: NSKeyValueObservation?
  private var timebase: CMTimebase?
  private var playing = false
  private var live = false
  private var duration = 0.0
  private var disposed = false
  private var starting = false
  private var restoring = false
  private var lastPosition = 0.0
  private var lastUpdate = CACurrentMediaTime()
  private var speed = 1.0
  private var backgroundPause: DispatchWorkItem?
  private var continueInBackground = false
  private var automatic = false
  private var eligible = false
  private var lastPublishedState = ""
  private var frameCount = 0

  override init() {
    super.init()
    CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault,
      sourceClock: CMClockGetHostTimeClock(), timebaseOut: &timebase)
    surface.displayLayer.controlTimebase = timebase
    if AVPictureInPictureController.isPictureInPictureSupported() {
      let source = AVPictureInPictureController.ContentSource(
        sampleBufferDisplayLayer: surface.displayLayer, playbackDelegate: self)
      controller = AVPictureInPictureController(contentSource: source)
      controller?.delegate = self
      possibleObservation = controller?.observe(\.isPictureInPicturePossible, options: [.new]) {
        [weak self] _, _ in
        DispatchQueue.main.async { self?.publishState() }
      }
    }
    NotificationCenter.default.addObserver(self, selector: #selector(didEnterBackground),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(willEnterForeground),
      name: UIApplication.willEnterForegroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(didEnterBackground),
      name: UIScene.didEnterBackgroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(willEnterForeground),
      name: UIScene.willEnterForegroundNotification, object: nil)
  }

  func configure(_ values: [String: Any]) {
    guard !disposed else { return }
    let position = max(0, (values["position"] as? Double) ?? lastPosition)
    let nextSpeed = (values["speed"] as? Double) ?? speed
    let nextPlaying = (values["playing"] as? Bool) ?? playing
    let now = CACurrentMediaTime()
    let expected = lastPosition + (playing ? (now - lastUpdate) * speed : 0)
    if abs(position - expected) > 1.0 { surface.displayLayer.flush() }
    lastPosition = position
    lastUpdate = now
    speed = nextSpeed
    playing = nextPlaying
    duration = (values["duration"] as? Double) ?? duration
    live = (values["live"] as? Bool) ?? live
    automatic = (values["automatic"] as? Bool) ?? automatic
    eligible = (values["eligible"] as? Bool) ?? eligible
    continueInBackground = (values["continueInBackground"] as? Bool) ?? continueInBackground
    if let timebase {
      CMTimebaseSetTime(timebase, time: CMTime(seconds: position, preferredTimescale: 600))
      CMTimebaseSetRate(timebase, rate: playing ? speed : 0)
    }
    controller?.canStartPictureInPictureAutomaticallyFromInline = automatic && eligible && playing
    controller?.requiresLinearPlayback = live
    controller?.invalidatePlaybackState()
  }

  func enqueue(_ pixelBuffer: CVPixelBuffer, position: Double) {
    guard !disposed else { return }
    let layer = surface.displayLayer
    if layer.status == .failed {
      reportError(layer.error?.localizedDescription ?? "sample-buffer display failed")
      layer.flush()
    }
    guard layer.isReadyForMoreMediaData else { return }
    var description: CMVideoFormatDescription?
    guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
      imageBuffer: pixelBuffer, formatDescriptionOut: &description) == noErr,
      let description else { return }
    var timing = CMSampleTimingInfo(duration: .invalid,
      presentationTimeStamp: CMTime(seconds: max(0, position), preferredTimescale: 600),
      decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
      imageBuffer: pixelBuffer, formatDescription: description, sampleTiming: &timing,
      sampleBufferOut: &sample) == noErr, let sample else { return }
    // mpv already synchronizes delivery to its audio clock, including pause/rate.
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
      let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(dictionary,
        Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
        Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    layer.enqueue(sample)
    frameCount += 1
    if frameCount == 1 || (controller?.isPictureInPictureActive == true && frameCount % 300 == 0) {
      NSLog("PiliPiP: delivered frame %d at %.3f (active=%@)", frameCount, position,
        controller?.isPictureInPictureActive == true ? "true" : "false")
    }
  }

  func start() -> Bool {
    guard !disposed, eligible, let controller, controller.isPictureInPicturePossible else { return false }
    if controller.isPictureInPictureActive || starting { return true }
    starting = true
    restoring = false
    publishState()
    controller.startPictureInPicture()
    return true
  }

  func reset() {
    surface.displayLayer.flushAndRemoveImage()
    lastPosition = 0
    frameCount = 0
    if let timebase { CMTimebaseSetTime(timebase, time: .zero) }
  }

  func reportError(_ message: String) {
    NSLog("PiliPiP: %@", message)
    event?("error", ["message": message])
  }

  private func publishState() {
    let state = "active=\(controller?.isPictureInPictureActive ?? false) starting=\(starting) possible=\(controller?.isPictureInPicturePossible ?? false)"
    if state != lastPublishedState {
      NSLog("PiliPiP: %@", state)
      lastPublishedState = state
    }
    event?("state", ["active": controller?.isPictureInPictureActive ?? false,
      "starting": starting, "possible": controller?.isPictureInPicturePossible ?? false])
  }

  @objc private func didEnterBackground() {
    backgroundPause?.cancel()
    // Give the native automatic transition its callback before applying the
    // application's ordinary "pause in background" policy.
    let work = DispatchWorkItem { [weak self] in self?.pauseInBackgroundIfNeeded() }
    backgroundPause = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
  }

  @objc private func willEnterForeground() {
    backgroundPause?.cancel()
    if !disposed { action?("foreground", [:], {}) }
  }

  private func pauseInBackgroundIfNeeded() {
    guard !disposed, !continueInBackground, playing,
      UIApplication.shared.applicationState == .background,
      controller?.isPictureInPictureActive != true, !starting else { return }
    action?("backgroundPause", [:], {})
  }

  func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
    starting = true
    restoring = false
    backgroundPause?.cancel()
    publishState()
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
    starting = false
    publishState()
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error) {
    starting = false
    reportError(error.localizedDescription)
    publishState()
    pauseInBackgroundIfNeeded()
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
    starting = false
    publishState()
    if !disposed && !restoring { action?("close", [:], {}) }
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void) {
    restoring = true
    guard let action, !disposed else { completion(false); return }
    action("restore", [:]) { completion(true) }
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
    action?(playing ? "play" : "pause", [:], {})
  }

  func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
    if live { return CMTimeRange(start: .zero, duration: .positiveInfinity) }
    guard duration > 0 else { return .invalid }
    return CMTimeRange(start: .zero, duration: CMTime(seconds: max(0, duration), preferredTimescale: 600))
  }

  func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { !playing }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

  func pictureInPictureController(_ controller: AVPictureInPictureController,
    skipByInterval interval: CMTime, completion completionHandler: @escaping () -> Void) {
    guard let action, !disposed, !live else { completionHandler(); return }
    action("skip", ["seconds": interval.seconds], completionHandler)
  }

  func dispose() {
    disposed = true
    backgroundPause?.cancel()
    NotificationCenter.default.removeObserver(self)
    possibleObservation = nil
    controller?.delegate = nil
    controller?.canStartPictureInPictureAutomaticallyFromInline = false
    controller?.stopPictureInPicture()
    controller = nil
    surface.displayLayer.flushAndRemoveImage()
    action = nil
    event = nil
  }
}

private final class PiliVideoHost: UIView {
  private let surface: UIView
  init(surface: UIView, frame: CGRect) {
    self.surface = surface
    super.init(frame: frame)
    backgroundColor = .black
    addSubview(surface)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override func layoutSubviews() {
    super.layoutSubviews()
    if surface.superview === self { surface.frame = bounds }
  }
}

final class PiliVideoView: NSObject, FlutterPlatformView {
  private let host: UIView
  init(surface: UIView, frame: CGRect) {
    // A new Flutter platform view may replace the old one during navigation.
    // Retire the old host, never remove the shared PiP source from a new host.
    host = PiliVideoHost(surface: surface, frame: frame)
  }
  func view() -> UIView { host }
}

final class PiliVideoViewFactory: NSObject, FlutterPlatformViewFactory {
  private let manager: VideoOutputManager
  init(manager: VideoOutputManager) { self.manager = manager }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    let values = args as? [String: Any]
    guard let text = values?["handle"] as? String, let handle = Int64(text),
      let output = manager.output(for: handle) else {
      return PiliVideoView(surface: UIView(frame: frame), frame: frame)
    }
    output.pictureInPicture.surface.frame = frame
    return PiliVideoView(surface: output.pictureInPicture.surface, frame: frame)
  }
}
