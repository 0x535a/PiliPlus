import AVFoundation
import Flutter

/// iOS uses mpv's CPU render target, including when VideoToolbox decodes video.
/// Unlike the upstream OpenGLES output, this continues rendering during PiP
/// without depending on Flutter's raster thread or background GL commands.
public final class VideoOutput: NSObject, FlutterTexture {
  public typealias TextureUpdateCallback = (Int64, CGSize) -> Void

  let pictureInPicture = PiliPictureInPicture()
  private let handle: OpaquePointer
  private let registry: FlutterTextureRegistry
  private let sizeCallback: TextureUpdateCallback
  private let queue = DispatchQueue(label: "PiliPlus.mpv.frames", qos: .userInteractive)
  private let lock = NSLock()
  private var context: OpaquePointer?
  private var textureID: Int64 = -1
  private var currentFrame: CVPixelBuffer?
  private var framePosition = 0.0
  private var pool: CVPixelBufferPool?
  private var currentSize = CGSize.zero
  private var width: Int64?
  private var height: Int64?
  private var disposed = false
  private var renderPending = false
  private var deliveryPending = false

  init(
    handle: Int64,
    configuration: VideoOutputConfiguration,
    registry: FlutterTextureRegistry,
    textureUpdateCallback: @escaping TextureUpdateCallback
  ) {
    self.handle = OpaquePointer(bitPattern: Int(handle))!
    self.registry = registry
    sizeCallback = textureUpdateCallback
    width = configuration.width
    height = configuration.height
    super.init()
    textureID = registry.register(self)
    sizeCallback(textureID, .zero)
    queue.async { [self] in initialize() }
  }

  private func initialize() {
    let status = "sw".withCString { api in
      var parameters = [
        mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(mutating: api)),
        mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
      ]
      return mpv_render_context_create(&context, handle, &parameters)
    }
    guard status >= 0, let context else {
      DispatchQueue.main.async { [weak self] in
        self?.pictureInPicture.reportError("mpv software render context: \(status)")
      }
      return
    }
    mpv_render_context_set_update_callback(context, { pointer in
      guard let pointer else { return }
      Unmanaged<VideoOutput>.fromOpaque(pointer).takeUnretainedValue().scheduleRender()
    }, Unmanaged.passUnretained(self).toOpaque())
  }

  private func scheduleRender() {
    lock.lock()
    guard !disposed, !renderPending else { lock.unlock(); return }
    renderPending = true
    lock.unlock()
    queue.async { [self] in
      lock.lock()
      renderPending = false
      let stopped = disposed
      lock.unlock()
      if !stopped { render() }
    }
  }

  public func setSize(width: Int64?, height: Int64?) {
    queue.async { [self] in self.width = width; self.height = height }
  }

  private func render() {
    guard let context else { return }
    _ = mpv_render_context_update(context)
    let params = MPVHelpers.getVideoOutParams(handle)
    let rotated = params.rotate == 90 || params.rotate == 270
    let size = CGSize(
      width: Double(width ?? (rotated ? params.dh : params.dw)),
      height: Double(height ?? (rotated ? params.dw : params.dh))
    )
    guard size.width > 0, size.height > 0, size.width <= 8192, size.height <= 8192 else { return }
    if size != currentSize {
      currentSize = size
      let attributes: [String: Any] = [
        kCVPixelBufferWidthKey as String: Int(size.width),
        kCVPixelBufferHeightKey as String: Int(size.height),
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        kCVPixelBufferMetalCompatibilityKey as String: true,
      ]
      CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
      DispatchQueue.main.async { [weak self] in
        guard let self, !isDisposed else { return }
        sizeCallback(textureID, size)
      }
    }
    guard let pool else { return }
    var buffer: CVPixelBuffer?
    // A pool only recycles buffers after AVKit and Flutter release them.
    let limits = [kCVPixelBufferPoolAllocationThresholdKey as String: 6] as CFDictionary
    guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limits, &buffer) == kCVReturnSuccess,
          let buffer else {
      // Acknowledge a dropped frame so a full AVKit queue cannot block mpv's
      // playback clock while all pooled buffers are still retained by readers.
      var skip: Int32 = 1
      withUnsafeMutablePointer(to: &skip) { pointer in
        var parameters = [
          mpv_render_param(type: MPV_RENDER_PARAM_SKIP_RENDERING, data: pointer),
          mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
        ]
        _ = mpv_render_context_render(context, &parameters)
      }
      return
    }
    CVPixelBufferLockBaseAddress(buffer, [])
    var dimensions = [Int32(size.width), Int32(size.height)]
    var stride = CVPixelBufferGetBytesPerRow(buffer)
    let status = dimensions.withUnsafeMutableBytes { dimensions in
      withUnsafeMutablePointer(to: &stride) { stride in
        "bgra".withCString { format in
          var parameters = [
            mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: dimensions.baseAddress),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: UnsafeMutableRawPointer(mutating: format)),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: stride),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: CVPixelBufferGetBaseAddress(buffer)),
            mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
          ]
          return mpv_render_context_render(context, &parameters)
        }
      }
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    guard status >= 0 else { return }
    var seconds = 0.0
    mpv_get_property(handle, "time-pos", MPV_FORMAT_DOUBLE, &seconds)
    lock.lock()
    currentFrame = buffer
    framePosition = seconds
    // Bound the main-thread delivery backlog while Flutter is suspended/busy.
    let deliver = !deliveryPending
    if deliver { deliveryPending = true }
    lock.unlock()
    guard deliver else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      lock.lock()
      let frame = currentFrame
      let position = framePosition
      deliveryPending = false
      let stopped = disposed
      lock.unlock()
      guard !stopped, let frame else { return }
      pictureInPicture.enqueue(frame, position: position)
      registry.textureFrameAvailable(textureID)
    }
  }

  public func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    return currentFrame.map { Unmanaged.passRetained($0) }
  }

  private var isDisposed: Bool {
    lock.lock()
    defer { lock.unlock() }
    return disposed
  }

  /// Must complete before Dart destroys the mpv handle.
  func dispose(completion: @escaping () -> Void) {
    lock.lock()
    disposed = true
    lock.unlock()
    pictureInPicture.dispose()
    registry.unregisterTexture(textureID)
    queue.async { [self] in
      if let context {
        mpv_render_context_set_update_callback(context, nil, nil)
        mpv_render_context_free(context)
        self.context = nil
      }
      lock.lock()
      currentFrame = nil
      lock.unlock()
      pool = nil
      DispatchQueue.main.async(execute: completion)
    }
  }
}
