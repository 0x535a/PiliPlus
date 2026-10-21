# B 站 iOS 系统 PiP 抓包分析与重写依据

分析日期：2026-10-20。输入：[pip.har](pip.har)。当前代码基线：`3b909144d`。

后续的 PiliPlus 供帧试验实现和验证情况另见 [IMPLEMENTATION.md](IMPLEMENTATION.md)；本文保留抓包分析时的证据范围。

## 1. 先回答实现上的核心问题

**这份 HAR 没有直接暴露 B 站交给 iOS 系统 PiP 的原生对象，因此不能据此断言官方使用了 `AVPlayerLayer` 或 `AVSampleBufferDisplayLayer`。**

能确认的是：官方先使用普通播放接口取得视频、音频分离的 fMP4 资源；捕获到了应用内小窗和系统 PiP 两组不同的行为埋点；系统 PiP 埋点附近仍有原资源的 Range 请求，未观察到一个专门返回“系统 PiP 播放地址”的接口。已有缓冲、原播放器输出帧、客户端本地转封装或资源代理都不会完整体现在这类远端网络抓包里。

对 PiliPlus 而言，真正要提供给系统的是 **AVKit 支持的视频呈现源**。Android 可以让 Activity 的画面进入 PiP；iOS 的 PiP 接口不能直接接收 Flutter 窗口、Flutter Texture ID 或 mpv 的整个画面。重写需要在下面两种原生边界中选一种：

| 方案 | 实际交给系统的对象 | PiliPlus 需要补齐的能力 |
| --- | --- | --- |
| 保留 mpv，桥接视频帧 | 基于 `AVSampleBufferDisplayLayer` 的 `AVPictureInPictureController.ContentSource`，以及播放代理 | 从原生播放器取得持续的视频帧，形成带正确时间戳的 `CMSampleBuffer`；提供播放、暂停、跳转和时间范围回调 |
| 让 AVPlayer 承担 PiP 视频播放 | 与 `AVPlayer` 关联的 `AVPlayerLayer` | 提供 AVPlayer 能播放且包含正确音视频关系的资源；处理分离流、编码兼容性，以及与 mpv 的播放交接 |

**建议优先做“mpv 原生帧 → sample-buffer PiP”的可行性验证，但不能把它写成已经证实的 B 站实现。** 这条路线符合保留现有 mpv、避免另起播放器的目标；当前插件的后台帧输出仍是必须先验证的阻碍，见第 6 节。

本文只分析和提出重写依据，没有恢复或新增 App 内的 PiP 代码。

## 2. 样本范围和证据边界

| 项目 | 本次样本 |
| --- | --- |
| 格式 | HAR 1.2，Charles Proxy 5.2.2 |
| 请求数 | 506 |
| 首末请求开始时间 | 2026-10-19 23:38:39.125 ～ 23:39:21.353，UTC+08:00 |
| 客户端上报信息 | 9.15.0 / build `91500100`；iPhone 16 Pro；`osVer/27.0.1` |
| 原文件 SHA-256 | `72fe45708c65e59a1f222a8f5f376d650f43deeab5a1aec60b88ccc396e36f1e` |

设备和版本是抓包中的客户端上报值。本文的 `#N` 指 `log.entries[N-1]`，即从 1 开始编号的 HAR 条目。

操作背景由用户补充：**先手动打开应用内小窗，再激活 iOS 系统 PiP。** 这个背景与下文两组埋点相符。没有屏幕录像或原生调用栈，不能仅用网络上传时间确定每次界面切换的准确时刻。

分析采用了以下解码步骤：

1. 对 HAR 标记为 `base64` 的消息体解码。
2. gRPC 按 `1 字节压缩标记 + 4 字节大端长度 + payload` 分帧；标记为 1 且 `grpc-encoding=gzip` 时再解压。
3. 用仓库现有 Protobuf 定义核对字段号，保留未识别字段。
4. 对 `dataflow.biliapi.com` 的 43 个 gzip 埋点上传请求解压；从观察到的 `RDIO` 记录结构中提取事件名和限定的参数。
5. 检查实际媒体响应的 MP4 初始化结构和 `sidx`，不单凭接口的格式字符串判断编码。

辅助脚本：[extract_evidence.py](extract_evidence.py)。它只在本地读取，输出限定字段，不重放请求，不输出账号、设备标识、Cookie 或带签名的 URL：

```sh
python3 doc/pip/extract_evidence.py > /tmp/piliplus-pip-evidence.json
```

脚本是本次抓包的定向提取器，不是完整的 B 站日志协议解析器。`playerunite` 外层在当前仓库没有完整定义；其中嵌套消息按现有 `playershared` 结构匹配，不能宣称所有字段都已还原。

## 3. 应用内小窗和系统 PiP，分别有哪些证据

### 3.1 手动打开的应用内小窗

成功响应 `#263`、`#327`：

```text
POST app.bilibili.com/bilibili.app.playerunite.v1.Player/PlayHalfChannels

菜单文案：ピーアイピー
SettingItemType：4（SETTING_SMALL_WINDOW）
option：miniPlayer

另一个独立菜单：バックグラウンド再生
SettingItemType：9（SETTING_BACKGROUND_PLAY）
option：background
```

文案虽然音译为 PiP，但**不能因此把这个菜单项认定为 iOS 系统 PiP 的接口或实现入口**。结合操作顺序及后续埋点，它对应本次手动打开的小窗操作。

在 `#314` 的埋点上传体里，可以读到：

```text
player.miniplayer.miniplayer-board.enter.click
  type = lite
  is_auto_access = false
  miniplayer_size = 2
```

`#315` 随后包含 `player.miniplayer.miniplayer-board.back.player`、`player.miniplayer.destroy.0.click`，同样带 `type=lite`；销毁记录带 `is_auto_access=false`。这是一组明确的手动、lite 小窗进入和返回行为。

### 3.2 系统 PiP 是另一组事件

`#354` 的上传体里出现了独立命名空间：

```text
main.player.pip
  player = 1
  event = 0
  rate = 1.0000
  auto = 1
  biz = 0

main.player.pip
  player = 1
  event = 1
  time = 576
  rate = 1.0000
  auto = 1
  biz = 0

player.pip.pip-board.enter.click
  is_auto_access = true
```

结合用户明确描述的操作，这组记录对应系统 PiP，而不是前一组 `type=lite` 的应用内小窗。

`#438` 还包含 `player.pip.destroy.0.click`、另一组 `main.player.pip` 和 `player.pip.pip-board.enter.click`，其中第二组 `time=579`。这里只能确认同一批上传里记录了销毁和再次进入相关事件；不能仅凭批量上传推算用户点了几次、回调发生在哪一毫秒。

以下数字含义尚无依据，**不作语义映射**：

- `player=1` 不能直接翻译为 AVPlayer、ijk、mpv 或 sample-buffer 模式。
- `event=0/1` 不能直接翻译为 `willStart` / `didStart`。
- `time=576/579` 的单位与起止点未确认，不能据此认定为系统 PiP 启动耗时。
- `miniplayer_size=2` 不能直接转换成系统 PiP 尺寸。

### 3.3 小窗相关事件存在共用命名，不能只看关键词

`#399`、`#482` 在系统 PiP 操作之后仍上传 `player.miniplayer.miniplayer-board.back.player`；`#438` 也有 `player.miniplayer.miniplayer-board.close.player`，带 `is_auto_access=true`。

因此，不能采用“所有 `miniplayer` 都是应用内小窗，所有 `pip` 都是系统 PiP”的绝对规则。**本次明确区分依据是 `type=lite`、手动/自动参数、独立的 `player.pip` 事件与用户操作顺序共同成立。** 后续共用的返回、关闭事件可能复用了上层小窗逻辑。

`#142` 的设置状态记录还同时包含：

```text
player.parameters.state.sys
  inside_auto_miniplayer = 0
  auto_pip = 1
```

两个独立设置进一步支持“应用内自动小窗”和“自动系统 PiP”是分开的功能。参数值说明上报配置，不足以代替系统 PiP 成功启动的原生回调。

### 3.4 便于回查的时间线

下面全是 **HTTP 请求开始时间**，埋点可能延迟或批量上传：

| 条目 | 时间（UTC+08:00） | 证据 |
| --- | --- | --- |
| #142 | 23:38:43.574 | 上报 `inside_auto_miniplayer=0`、`auto_pip=1` |
| #196、#197 | 23:38:47.010 | 正片视频、音频初始化数据请求 |
| #263 | 23:38:53.444 | 返回 `miniPlayer` 与 `background` 菜单 |
| #314 | 23:39:00.269 | 上传手动进入 `type=lite` 小窗事件 |
| #315 | 23:39:00.274 | 上传 lite 小窗返回、销毁事件 |
| #354 | 23:39:06.681 | 上传 `main.player.pip` 与自动系统 PiP 进入事件 |
| #399 | 23:39:11.964 | 上传共用的 `miniplayer...back.player` 事件 |
| #415、#417 | 23:39:13.164 / .362 | 继续请求原视频、音频资源的后续 Range |
| #438 | 23:39:16.063 | 上传系统 PiP 销毁及另一组进入事件 |
| #482 | 23:39:17.687 | 再次上传共用的返回事件 |

## 4. 官方到底取了什么媒体，PiP 时有没有换资源

### 4.1 普通播放地址接口，没有识别出专用 PiP 取流接口

四次成功播放响应为 `#202`、`#295`、`#386`、`#465`：

```text
POST app.bilibili.com/bilibili.app.playerunite.v1.Player/PlayViewUnite
```

它们分别对应 `grpc.biliapi.net` 上 `#188`、`#292`、`#378`、`#458` 的尝试。后者虽然 HTTP 状态为 200，但 `grpc-status=2`、`grpc-message=EOF`，没有可用响应体；成功响应的 `grpc-status=0`。不能把 HTTP 200 一律当成成功。

四次请求指向同一正片，核心请求参数相同：`qn=32`、`fnval=19412`、`fourk=true`、`voice_balance=1`、`qn_policy=1`（现有定义为自动清晰度）。还有现有 `VideoVod` 定义中没有的 **field 14 = 2**，保留未知，不能命名成 PiP 参数。

四次响应提供相同的清晰度梯度和音视频资源结构。未观察到因激活系统 PiP 而获取另一套专用 MP4/HLS 地址的证据。重复 `PlayViewUnite` 本身也不等于切换了播放内核。

### 4.2 实际播放的是 AV1 + AAC 分离流

| 项目 | 视频 #196 | 音频 #197 |
| --- | --- | --- |
| 文件名尾部 | `…-1-100024.m4s` | `…-1-30232.m4s` |
| 实际 `stsd` sample entry | `av01`，AV1 | `mp4a`，AAC 音频流 |
| 参数 | 1280 × 720 | 双声道，48 kHz |
| 远端完整资源大小 | 17,270,049 字节 | 8,423,656 字节 |
| 初始化结构 | `ftyp + moov`，994 字节 | `ftyp + moov`，837 字节 |
| `sidx` | offset 994，size 1636 | offset 837，size 1636 |
| 第一个 `moof` 起点 | 2630 | 2473 |
| `sidx` 引用数 | 133 | 133 |
| 首个引用时长 | 5 秒 | 约 5.013333 秒 |

这些是实际媒体字节中的结构，不是根据文件名猜测；另用 `ffprobe` 独立核验，分别识别为 AV1 720p 视频和 AAC 48 kHz 双声道音频。后续通过 `Range` 下载同一资源，响应为 HTTP 206；样本中正片视频、音频合计 17 个请求，媒体 User-Agent 均为 `Bilibili Freedoooooom/MarkII`。

**不能只看 `VodInfo.format=flv480` 或顶层 `video_codecid=7` 判断当前实际播放的是 FLV/H.264。** 本次每档 `dash_video.codecid=13`，且真正下载的初始化段清楚写着 `av01`，实际请求的还是 720p 对应的视频文件。顶层默认值、自动清晰度选择与具体流信息不应混为一谈。

这说明：若 PiliPlus 重写时另建 `AVPlayer`，把视频 `.m4s` URL 单独塞进去不能自动获得那条独立音轨；现有 mpv 的 `edl://` 拼接描述也不是 AVPlayer 的媒体输入格式。必须另行解决音视频组合和设备编码支持。

### 4.3 抓到的 HLS 属于前面的直播内容

`#94`、`#174` 的 `index.m3u8` 路径是 `/live-bvc/...`，出现在正片初始化请求之前，含 `EXT-X-MAP` 和约 1 秒的 fMP4 分片。不能把它当作正片进入系统 PiP 时新生成的 HLS。

同样，`#192`、`#251` 的 `main.ijk.*` 埋点里可见 `vdecoder=VideoToolbox`、`vcodec=h264`；它们关联前面的直播播放记录，**不能据此认定正片 AV1 或正片系统 PiP 的解码路径**。出现 `http_by_ffmpeg=0` 也不支持“PiP 就是 FFmpeg”这一推断。

### 4.4 从网络证据能排除什么，仍不能排除什么

| 假设 | 本次判断 |
| --- | --- |
| 官方必须请求一个远端 PiP 专用播放接口才能激活系统 | 本次没有观察到，不能作为 PiliPlus 的实现前提 |
| 系统 PiP 自动改成另一个 HLS/合并 MP4 远端资源 | 没有观察到对应的请求变化 |
| 把当前解码帧送进 sample-buffer PiP | 与网络现象相容，但 HAR 没有原生对象或调用的直接证据 |
| AVPlayer 从缓存、本地 HLS/代理或资源加载器读取原媒体 | 同样不能排除；远端 HAR 未必能看到本机资源桥接 |
| 媒体 UA 能证明用了哪个 AVKit 初始化方法 | 不能；请求层可以由自定义加载器实现 |

即使媒体网络连接没有变化，也不等于没有创建第二个播放器；已有预缓冲可能掩盖切换。反过来，重复取地址也不自动证明换了播放器。

## 5. 配置字段能说明什么

`#49` 的全局 `PlayConf` 返回 `small_window_conf`：`show=true`、`conf_type=23`、`field_value.switch=true`，但没有 `conf_value`。其中 `field_value` 是配置字段，不是系统 PiP 已开启的状态。

四次成功 `PlayViewUnite` 响应都包含相同的功能配置：

| 功能类型 | 内容能力 `ArcConf` | 设备配置 `DeviceConf.conf_value` |
| --- | --- | --- |
| 9，`BACKGROUNDPLAY` | `is_support=true`，`disabled` 未编码（默认 false），`unsupport_scene=[1]` | 显式 `switch_val=true` |
| 23，`SMALLWINDOW` | `is_support=true`，`disabled` 未编码（默认 false），`unsupport_scene=[1]` | 存在空 `conf_value`，没有选定 oneof 值 |

这里不能把空 `ConfValue` 解释成“显式关闭 PiP”。`switch_val` 和 `selected_val` 属于 oneof，**未设置**与**显式 false**不同。`unsupport_scene=1` 是整数场景值，本仓库没有足够定义把它翻译成前台、后台或系统 PiP 禁止。

三个编号体系也要区分：菜单 `SettingItemType=4` 是小窗项，能力配置 `ConfType=23` 是 `SMALLWINDOW`，埋点的 `player=1` 又是未确认的播放器枚举；它们不能互相替代。

全局配置及四次响应的上述能力字段，已另外用仓库生成的 Dart Protobuf 类解码核验；不只依赖辅助脚本的手工字段映射。

`GetUserPreference` 的 `#224/#311/#407/#484` 返回 `SpecificPlayConfig` 类型的配置，当前仓库缺少对应字段定义；不把未知字段猜成 PiP 开关。首页 `#19` 的 `close_small_window=1` 也不能用来推导系统 PiP 的原生接入方式。

## 6. 对 PiliPlus 重写的具体含义

### 6.1 优先验证：保持一个 mpv，提供 sample-buffer 视频源

建议的原生数据边界是：

```text
mpv 原生视频帧 + 播放时钟
    → CVPixelBuffer / CMVideoFormatDescription
    → 带 PTS 的 CMSampleBuffer
    → AVSampleBufferDisplayLayer
    → AVPictureInPictureController.ContentSource
         + AVPictureInPictureSampleBufferPlaybackDelegate

系统播放/暂停/跳转 → 同一个 PlPlayerController / mpv
音频输出            → 原来的播放链路
系统媒体信息        → audio_service 统一发布
```

这是实现建议，不是从 HAR 还原出的官方调用链。项目当前最低 iOS 版本为 15.0，满足 sample-buffer ContentSource 的版本门槛，但具体设备仍需检查 PiP 支持性。关键工作是持续帧输出、帧内存生命周期、PTS 与音频主时钟同步、暂停/倍速/seek 后刷新时间线，以及系统 PiP 的播放代理。开始前还要让源 layer 正确挂载、获得有效画面并等待系统就绪，不能只创建一个未挂载的隐藏 layer 就认为可以开始。

当前项目已经使用 `media_kit` / mpv；`DataSource` 保留 `videoSource` 和独立的 `audioSource`，`_createVideoController()` 通过 mpv EDL 组合音视频。复用它们有利于避免重新取流和音视频播放权交接。

但当前依赖中的 iOS `TextureHW.swift` 虽然实现了 `copyPixelBuffer()`，这些 buffer 来自 `EAGLContext` / OpenGLES FBO 的渲染输出。**存在 CVPixelBuffer 不等于已经有适用于后台 PiP 的视频帧源。** 要先验证：

- 进入后台后是否还能稳定产帧，是否仍依赖 Flutter 的取纹理节奏。
- OpenGLES 渲染路径在后台是否可用，能否改为合适的原生解码帧输出路径。
- buffer 被 PiP 异步消费期间是否会被原来的循环缓冲复写。
- 所需解码/后台行为能否在目标 iPhone 和最低支持系统版本上成立。

不建议用 Flutter 截图、周期性抓整个窗口来供帧。那既没有解决后台产帧，也会额外引入拷贝、延迟和画面元素取舍问题。

### 6.2 备选：AVPlayer + 可播放的音视频输入

如果原生帧桥接无法满足后台持续播放，再验证 AVPlayer 路线。分离 fMP4 可研究本地 HLS/资源桥接或合适的重封装，但这属于 PiliPlus 的实现设计，本次 HAR 没有证明官方也这样做。

本样本已有 `sidx`，说明可取得分片大小和时间信息；然而不能把两条 URL 拼进一个文本就当作完整可用的 HLS。至少还需正确处理初始化段、字节范围、音视频不同的分片时长、seek、签名 URL 失效、HTTP 请求头和服务器 Range 行为。AV1 的系统播放支持也要按设备验证，必要时使用已验证兼容的 H.264/HEVC 资源。

若保留 mpv 前台播放、AVPlayer 仅用于 PiP，需要明确切换前的播放位置、暂停状态、倍速、音量和返回时的状态，并保证只有一个音频输出者。否则容易重现双声音、跳进度、系统控件状态与实际播放不一致等问题。

### 6.3 先做原生验证，再接 Flutter 界面

第一阶段只证明“能把选定的视频源交给系统，并在后台持续播放”：

1. 用确定的视频帧源验证 sample-buffer PiP 的开始、后台持续显示、暂停和恢复。
2. 接入当前 mpv 的真实帧和时钟；验证退后台后的产帧，而不只验证前台能弹窗。
3. 通过后，再接 iOS PiP 按钮、自动进入策略、恢复视频页、关闭/失败处理。
4. 用本次类似的 AV1 + AAC 分离流，再覆盖 H.264/HEVC、直播、seek、倍速和网络缓冲。

系统 PiP 支持性和是否能开始应以 `isPictureInPictureSupported()`、`isPictureInPicturePossible` 及 delegate 回调为准；不能把一次 Flutter method-channel 返回值或“已切后台”当成成功。

应用内小窗、仅后台音频、系统 PiP 应分别建状态和测试入口。自动 PiP 是用户策略；是否允许及何时能开始仍由 iOS 决定。恢复界面时要完成路由和播放器视图恢复，并正确完成系统的恢复回调。

### 6.4 保持刚修好的系统媒体行为

上一轮灵动岛应用身份问题已通过修复 Release 的签名 `application-identifier` 解决。重写 PiP 时保留 Xcode 生成的完整 App ID，不再覆盖成通配标识。

PiP 模块也不应建立另一套无协调的 `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` 写入逻辑。当前 `lib/services/audio_handler.dart` 已负责媒体信息和远程控制；无论使用哪个视频源，状态和命令都需要回到同一个播放控制者。自动 PiP 关闭时，还要回归测试纯后台音频的上岛收起动画、点击岛返回和系统暂停/播放。

## 7. 要真正证实官方传入的对象，需要补哪种证据

要回答“B 站到底把什么交给系统 PiP”，缺的是原生运行时观测，而不是再猜一个 HTTP 参数。应在可合法调试的环境中观察创建 PiP 控制器的调用及调用栈：

| 原生证据 | 可以确定的结论 |
| --- | --- |
| `AVPictureInPictureController.init(playerLayer:)` | 使用 `AVPlayerLayer` 路线 |
| `AVPictureInPictureController.init(contentSource:)`，其中 source 由 `sampleBufferDisplayLayer:playbackDelegate:` 创建 | 使用 sample-buffer 路线 |
| PiP 对应层的类、供帧调用和播放代理回调 | 能继续追到它消费的帧、时钟与原播放器的关系 |
| 开始/停止前后的原生播放器实例、资源加载和音频输出日志 | 能判断是否另起播放器或复用当前管线 |

仅见 `init(contentSource:)` 还不够，因为 ContentSource 也可以封装 player layer。仅见 `startPictureInPicture()` 同样不能区分源类型。

本次抓包足以说明官方确实区分了 lite 应用内小窗与系统 PiP，并且没有展示必须使用的远端 PiP 专用流；**它尚不足以证明官方的 AVKit 输入类型。** 对 PiliPlus 最有价值的下一步，是验证当前 mpv 是否能提供后台持续的原生帧，再决定 sample-buffer 桥接或 AVPlayer 音视频桥接。

## 8. 字段与 API 参考

- [全局播放器配置定义](../../lib/grpc/bilibili/app/playurl/v1.pbjson.dart)：`PlayConfReply`、`PlayAbilityConf`、`CloudConf`。
- [共享播放结构定义](../../lib/grpc/bilibili/playershared.pbjson.dart)：`ArcConf`、`ConfValue`、`PlayArcConf`、`PlayDeviceConf`、`VideoVod`、`VodInfo`。
- [共享枚举定义](../../lib/grpc/bilibili/playershared.pbenum.dart)：`ConfType`、`SettingItemType`。
- [当前播放器](../../lib/plugin/pl_player/controller.dart)、[数据源](../../lib/plugin/pl_player/models/data_source.dart)、[系统媒体控制](../../lib/services/audio_handler.dart)。
- 当前解析到的依赖：`ios/.symlinks/plugins/media_kit_video/ios/Classes/plugin/TextureHW.swift`。它位于依赖缓存的链接目录，不是建议直接修改的项目源码位置。
- Apple：[AVPictureInPictureController](https://developer.apple.com/documentation/avkit/avpictureinpicturecontroller)、[ContentSource](https://developer.apple.com/documentation/avkit/avpictureinpicturecontroller/contentsource)、[AVPictureInPictureSampleBufferPlaybackDelegate](https://developer.apple.com/documentation/avkit/avpictureinpicturesamplebufferplaybackdelegate)。

原 HAR 含登录、设备、埋点和 CDN 签名信息；文档及脚本输出只保留分析所需字段。仓库仅纳入本目录的分析文档、实现记录和提取脚本，原始 `pip.har` 继续被 Git 忽略，不随提交上传。
