# iOS 原生 sample-buffer PiP 试验实现

本实现是在 [HAR 分析](README.md) 后验证 PiliPlus 自己的供帧路线，不能用来证明 B 站官方采用了同样的内部实现。

## 数据与控制链路

```text
现有视频地址、音频地址
    → 同一个 media_kit / mpv
        ├─ 原来的音频输出
        └─ mpv software render API
            → 有界 CVPixelBufferPool
            → CMSampleBuffer（mpv 播放位置）
            → AVSampleBufferDisplayLayer（前台原生视频视图）
            → AVPictureInPictureController.ContentSource（系统 PiP）

AVKit 播放 / 暂停 / 跳转
    → MethodChannel
    → PlPlayerController
    → 同一个 mpv

audio_service → 系统媒体信息、锁屏和灵动岛的远程控制
```

没有增加 PiP 专用取流接口，没有启动第二个 AVPlayer，没有另写一份 Now Playing 信息。帧在原生侧传递，不经 Dart 图片序列或 Flutter 截图。

`media_kit_video` 以本地 package 固定在 `packages/media_kit_video`；来源及改动见 [PILIPLUS_CHANGES.md](../../packages/media_kit_video/PILIPLUS_CHANGES.md)。上游的其余平台代码保留原版本，macOS 不使用新增的 iOS 渲染器。

## 与 Android 对齐的管理

- 继续使用 `autoPiP` 和播放设置中的“后台画中画”，视频、直播控制栏使用原来的画中画入口。
- 自动进入只为当前视频/直播页、正在播放的视频启用；纯音频模式不启用。
- iOS 开启由 `canStartPictureInPictureAutomaticallyFromInline` 和 AVKit 完成，不在 Flutter 的退后台回调里强行模拟 Android 行为。
- 手动入口检查 `isPictureInPicturePossible` 后调用 `startPictureInPicture()`；真正的状态取自 AVKit delegate。
- 系统 PiP 的播放、暂停和跳转操作回到现有播放控制器。直播采用线性播放，不开放跳转。
- 返回 App 恢复视频页；关闭 PiP 暂停播放；换视频继续使用原播放器。
- “后台继续播放”仍控制没有进入 PiP 时的音频后台策略。iOS 原生侧等待自动 PiP 的开启回调，再应用后台暂停，避免 Flutter 提前暂停而打断 PiP。
- 释放时先停止 PiP、解除原生回调并释放 render context，再销毁 mpv，避免跨线程访问已释放的播放器。

iOS 的 `isIosPipMode` 单独记录原生状态。Android 的 `isPipMode` 还负责把 Flutter Activity 内容改成小窗布局，iOS 不复用这个布局切换。

## 当前实现边界

当前验证路线使用 `auto-copy` 解码与 CPU 帧输出，明确关闭硬解时仍使用 `no`。VideoToolbox 可以负责解码，但颜色转换、缩放和输出由 mpv 软件渲染器完成。这解决了原 OpenGLES 输出不能直接作为后台系统 PiP 帧源的问题，也会增加 CPU 和内存带宽开销。高分辨率、高帧率、HDR 和着色器效果需要后续单独评估，不能认为与原 GPU 路线等价。

系统 PiP 包含原生视频层，不包含 Flutter 叠加的弹幕、外部字幕和控制栏。因此 Android 的“画中画不加载弹幕”选项仍只在 Android 展示。

## 验证记录

- 正常 App 的 iOS Simulator Debug 构建成功。
- 正常入口 `lib/main.dart` 的 iOS Release 构建成功，签名核验通过；已覆盖安装到原来的 `com.example.piliplus`，没有卸载正式 App。
- 桥接和原有系统媒体控制合计 8 项测试通过：`flutter test --no-pub test/services/ios_pip_test.dart test/services/audio_handler_test.dart`。
- PiP 桥接、播放控制器和新增测试的 `dart analyze` 无问题。
- 使用独立临时入口和本地 H.264/AAC 测试视频，模拟器可持续显示原生 sample-buffer 视频；测试入口没有放进正常 App。
- 当前 iPhone 18 Pro 模拟器的 `AVPictureInPictureController.isPictureInPictureSupported()` 返回 false，故未用模拟器声称系统 PiP 开启成功。
- 临时真机测试包使用独立的 `com.example.piliplus.debug`，与现有正式 App 的 bundle ID 分开；已在测试后移除。
- 2026-10-21，用户在已安装的 iPhone 16 Pro Release 包上确认系统 PiP、灵动岛上岛动画和前述播放控制、返回操作均正常。

后续扩展回归可覆盖直播、更多设备及系统版本，以及高分辨率、高帧率、HDR 的性能和显示效果；这些不影响当前已确认的基本链路。
