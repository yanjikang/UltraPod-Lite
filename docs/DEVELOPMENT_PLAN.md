# UltraPod-Lite 分阶段开发计划

本文档规划了 UltraPod-Lite 从零搭建到三端（iOS / Android / RK3566 Linux 开发板）落地的完整研发路线。  
**核心策略**：**软件先行、输入解耦、音源渐进接入、硬件后期联调**。在 PC/手机端完成绝大部分功能与 UI 验证后，再切入 Linux 开发板部署与电容触摸圆环联调。

---

## 阶段总览

| 阶段 | 名称 | 核心目标 | 预计工作重点 |
| :--- | :--- | :--- | :--- |
| **Phase 1** | 核心骨架与本地随身听 MVP | 跑通经典 iPod 交互、双皮肤引擎、本地播放与语音备忘录 | Flutter UI、状态机、InputBus、本地音频与录音 |
| **Phase 2** | 自建与开放网络音源接入 | 接入 OpenSubsonic、Album Flow 3D 视图与开放曲库 | Navidrome 客户端、离线缓存、LRC 歌词、3D 封面流 |
| **Phase 3** | 商业流媒体平台适配（移动端） | 在 iOS / Android 端打通 Apple Music 与 Spotify | 原生 Platform Channel、MusicKit、Spotify SDK |
| **Phase 4** | Linux 开发板与硬件圆环联调 | 移植到 RK3566 并接通 Tangara 电容圆环与音频服务 | `flutter-elinux`、Rust Daemon、`uinput`、I2C 驱动 |

---

## Phase 1：核心骨架、皮肤引擎与本地 MVP

### 1.1 工程初始化与核心架构
- [x] 初始化 `app/` Flutter 工程（开启 Android、iOS、Web、Windows/Linux 调试目标）
- [x] 建立目录分层：`core/`（状态机、输入总线、主题、抽象接口）、`sources/`、`features/`、`widgets/`
- [x] 定义核心数据模型：`TrackModel`、`AlbumModel`、`ArtistModel`、`PlaylistModel`、`PlaybackState`
- [x] 定义统一输入事件总线 `PodInputBus`：
  - 将虚拟 Click Wheel 旋转/按键 与 物理键盘/鼠标滚轮（PC 调试 / 未来硬件 `evdev`）统一抽象为：`scrollNext`、`scrollPrev`、`select`、`menu`、`playPause`、`nextTrack`、`prevTrack`、`longPressMenu`（回主菜单）

### 1.2 皮肤引擎与预装皮肤
- [x] 实现 `SkinModel` 与 `SkinController`（解析 `skin.json`、颜色 Token、字体与热切换）
- [x] 制作预装皮肤 1：**曜石黑（Obsidian Black）**
- [x] 制作预装皮肤 2：**经典白（Classic White）**
- [x] 实现 `.upskin`（ZIP 包）本地导入机制（已支持「开发板全屏模式隐藏虚拟转盘」开关）

### 1.3 UltraPod 原版视觉与交互组件
- [x] 实现 **Click Wheel 虚拟转盘组件**：大尺寸饱满比例、极坐标角度步进、手指跟手光晕、5 键点击与移动端 `HapticFeedback`
- [x] 实现 **UltraPod 横向居中放大图标主页**：复古竖纹背景壁纸 + 横向圆角大图标滚动队列 + 底部悬浮「正在播放」磨砂胶囊条
- [x] 实现经典 **二级左右分屏导航容器**：顶部状态栏、左侧菜单（酒红/亮蓝高亮条）+ 右侧动态预览窗，支持 Push/Pop 左右推拉转场
- [x] 完成核心页面与全幅播放页交互原型：`音乐`、`Album Flow`（3D 透视视图）、`语音备忘录`、`正在播放`（全幅封面 + 底部动态呼吸波形进度条 + Spatial Zoom 转场）、`设置`

### 1.4 本地音乐与语音备忘录
- [x] 本地音乐扫描与元数据解析（标题、歌手、专辑、音轨号、内嵌封面），建立本地 SQLite/Isar 索引缓存
- [x] 接入 `just_audio` + `audio_service`：支持 MP3/FLAC/M4A/WAV 播放、后台保活与锁屏控制
- [x] 实现 **正在播放（Now Playing）** 页面：封面、进度条（转盘快进快退）、4 种播放模式、播放队列管理、睡眠定时、0.1x–2.0x 倍速
- [x] 实现 **语音备忘录（Voice Memos）**：基于 `record` 录音（M4A/WAV）、计时波形展示、列表回放与删除

### Phase 1 验收标准
- 在 PC 桌面端（滚轮+键盘）及手机端可完整盲操所有菜单。
- 黑/白两套皮肤可无缝切换，且能导入自定义测试皮肤包。
- 本地歌曲扫描、播放、队列、倍速、睡眠定时及语音备忘录录音回放全部可用。

---

## Phase 2：OpenSubsonic、Album Flow 与开放曲库

### 2.1 OpenSubsonic / Subsonic 适配器
- [x] 实现 Subsonic REST API 客户端（兼容 Navidrome / Gonic / OpenSubsonic 扩展）
- [x] 支持服务器配置页（URL、用户名、密码/Token 加盐认证、连通性测试）
- [x] 支持歌单/艺术家/专辑/歌曲分页浏览、LRC 歌词获取、离线下载缓存管理
- [x] 实现音源独立状态隔离：切换音源时各自保存独立的当前队列与断点进度

### 2.2 Album Flow（Cover Flow 3D 视图）
- [x] 基于 Flutter `Transform`（`Matrix4` 透视矩阵）实现横向 3D 专辑封面流
- [x] 支持 Click Wheel 滑动快速翻动专辑、中心键翻转专辑查看曲目列表直接点播
- [x] 支持封面图片三级缓存（内存 / 磁盘 / 网络懒加载），保证千张专辑下 60fps 不卡顿
- [x] 支持 Album Flow 内快捷检索过滤

### 2.3 开放曲库接入
- [x] **Internet Archive**：检索与流式播放公开音频档案
- [x] **Jamendo**：基于公开 API 浏览独立音乐曲库与电台流
- [x] **SoundCloud**：实现公开音频流与基础浏览适配（预留 Client ID 配置项）

### Phase 2 验收标准
- 成功连接本地/公网 Navidrome 服务器并流畅播放无损音乐与歌词。
- Album Flow 在滑动时保持 60fps，支持跨音源（本地 / Subsonic）独立展示。

---

## Phase 3：商业流媒体平台适配（iOS / Android）

### 3.1 Apple Music 适配（MusicKit）
- [x] **iOS 端**：编写 Swift Platform Channel 对接系统 `MusicKit`（授权登录、读取资料库歌单/专辑、调用 `ApplicationMusicPlayer` 控制播放与读取进度）
- [x] **Android 端**：编写 Kotlin Platform Channel 接入官方 `MusicKit for Android` SDK（处理官方 App 授权与回放控制）
- [x] 针对 Apple Music 特性适配 UI 能力边界（如不支持离线文件导出、不支持倍速等能力降级提示）

### 3.2 Spotify 适配
- [x] 接入 Spotify OAuth 2.0 (PKCE) 授权与 Web API（浏览个人歌单、收藏、专辑）
- [x] **iOS / Android 端**：通过 Platform Channel 接入 `SpotifyAppRemote` SDK（控制本机 Spotify App 播放、队列与状态同步）
- [x] 完善登录态刷新、未安装官方客户端/非 Premium 账号时的友好错误提示

**SDK 集成与 Spotify Developer Dashboard 配置说明**：
- **iOS (`SpotifyiOS`)**：已通过 Swift Package Manager（`app/ios/Runner.xcodeproj/project.pbxproj`）接入官方 `https://github.com/spotify/ios-sdk`（`upToNextMajorVersion`，`>= 5.0.1`），CI 构建与 Xcode 会自动解析并激活 `SpotifyChannelHandler.swift` 中的 `#if canImport(SpotifyiOS)`。
- **Android (`spotify-app-remote`)**：`app/android/app/build.gradle.kts` 已配置自动加载 `app/android/app/libs/*.aar`；将官方 `spotify/android-sdk` Releases 中的 `spotify-app-remote-release-*.aar` 放入该目录并重新构建即可生效。
- **Redirect URI**：`ultrapod://spotify-callback`（在后台填入后先点「添加 / Add」，再点「保存 / Save」）
- **代码对应位置**：
  - Dart 默认值：`app/lib/sources/spotify/spotify_source_adapter.dart`（`defaultRedirectUri`）
  - Android 回调拦截：`app/android/app/src/main/kotlin/com/ultrapod/ultrapod_lite/SpotifyChannelHandler.kt`、`app/android/app/src/main/AndroidManifest.xml`
  - iOS 回调处理：`app/ios/Runner/SpotifyChannelHandler.swift`
- **兼容性提示**：若新创建的 Spotify 应用拒绝自定义 Scheme（提示 `Please enter a valid redirect URI`），需改为 loopback 地址（`http://127.0.0.1:<端口>/callback`）并同步更新上述三端回调配置。

### 3.3 自托管中继音源（网易云 / QQ 音乐，个人自用）
- [x] 新增 `relay/` 独立 Node 服务（零第三方依赖）：网易云手机号验证码登录与 Cookie 导入、QQ 音乐 Cookie 导入、登录态校验、用户歌单/歌单详情/歌曲播放地址/歌词代理；凭据仅存本地与自托管中继
- [x] 在 `AudioSourceType` 新增 `netease` / `qqMusic`，实现 `AudioSourceAdapter` 与按音源独立的曲库/歌单/收藏/队列/断点隔离
- [x] 在设置页提供中继地址配置与设备内登录入口（验证码 / Cookie），无需打开官方 App；补充鉴权与适配器单元测试

### 3.4 iOS 桌面自签安装器（`installer/`，方案 B）
- [x] 更新 `.github/workflows/build-ios-ipa.yml`，在 Release 发布或手动指定 `release_tag` 时将 `UltraPod-Lite-unsigned.ipa` 及 `.sha256` 校验文件自动附加至 GitHub Releases
- [x] 初始化 `installer/` Cargo Workspace（`core` + `cli` + `app/src-tauri`）与 React + Vite 极简前端壳（3 核心页 + 托盘常驻）
- [x] 实现 `core` 基础模块：`vault.rs`（系统钥匙串与日志脱敏）、`keeper.rs`（7 天到期状态 `phones.json` 与自动续签守卫）、`ipa_source.rs`（本地 `.ipa` 与 GitHub Releases 拉取）及单元测试
- [x] 实现 `apple/`（GSA-SRP 登录、2FA、可配置远程 Anisette v3、证书与描述文件签发）与 `sign/`（`.ipa` 重签）
- [x] 实现 `device/`（基于 `idevice` 的 USB/Wi-Fi 发现、配对与安装）与 `setup.rs` 编排器并接入 `cli` 与 Tauri 2 桌面壳（托盘常驻、关窗隐藏、6h `keeper_loop`）
- [ ] 连接 iPhone 真机执行首次 USB 自签安装与 7 天 Wi-Fi 自动续签端到端联调

### Phase 3 验收标准
- iOS 真机可正常授权并控制 Apple Music 与 Spotify 播放；Android 真机可控制 Spotify 及授权播放 Apple Music。
- 自托管中继启动后，设备内可完成网易云（验证码/Cookie）与 QQ 音乐（Cookie）登录，拉取个人歌单并播放（受平台风控与会员权益限制）。

---

## Phase 4：RK3566 Linux 开发板与硬件圆环联调

### 4.1 嵌入式环境与 `flutter-elinux` 部署
- [ ] 准备 RK3566 开发板（泰山派 / Radxa Zero 3W）基础 Linux 镜像（启用 Mali-G52 GPU DRM/Wayland 加速）
- [ ] 交叉编译并部署 `flutter-elinux` 运行环境，验证 60fps 全屏模式（隐藏虚拟转盘）渲染与硬件编码键盘/滚轮响应

### 4.2 Rust 音频与投屏守护进程（`hardware-daemon/audio-engine`）
- [ ] 搭建本地 IPC 服务（Unix Domain Socket + JSON-RPC / gRPC），对接 Flutter 端 `LinuxAudioAdapter`
- [ ] 集成 **`symphonia` / ALSA**：本地无损解码与 OpenSubsonic/开放曲库拉流输出至 WM8960/ES8388
- [ ] 集成 **`librespot`**：将开发板注册为局域网 **Spotify Connect** 接收设备，并同步曲目元数据与控制指令到 UI
- [ ] 集成 **`shairport-sync`**：开启 **AirPlay 2** 接收端，支持 iPhone Apple Music 无线投屏到开发板播放并展示封面/进度
- [ ] 集成 **ALSA/PipeWire 录音**：打通板载/I2S 麦克风，支持硬件版 Voice Memos

### 4.3 Tangara 电容触摸圆环硬件与 `uinput` 驱动（`hardware-daemon/wheel-driver`）
- [ ] 复用 Tangara 开源 KiCad 设计制作 Click Wheel 子板（`AT42QT2120` + `DRV2605L` + LRA 线性马达，可选 5 颗贴片微动）
- [ ] 编写 Rust/C `wheel-driver` 服务：
  - 监听 `AT42QT2120` 的 `INT` 中断引脚，通过 I2C 读取滚轮角度增量与按键状态
  - 角度每步进阈值（可配置，默认 15°）时：向 `DRV2605L` 发送 I2C 波形指令触发线性马达震动，同时向 `/dev/uinput` 注入 `REL_WHEEL` 事件
  - 映射中心键与四向键为 `KEY_ENTER`、`KEY_ESC`、`KEY_PLAYPAUSE`、`KEY_NEXTSONG`、`KEY_PREVIOUSSONG`

### Phase 4 验收标准
- RK3566 开发板开机自启进入全屏 UltraPod-Lite 界面。
- 手指滑动电容圆环时线性马达同步产生清脆震动，屏幕列表与 Album Flow 顺滑响应。
- 本地无损、Navidrome、Spotify Connect、AirPlay 2 投屏及硬件麦克风录音均正常工作。

---

## 风险与应对策略

1. **商业平台接口限制与过审风险**
   - *应对*：官方合作音源严格使用 Apple MusicKit 与 Spotify 官方 SDK；不内置任何逆向/盗链接口；各音源通过 `AudioSourceAdapter` 完全解耦，必要时可通过编译开关裁剪音源。
   - *B1 例外（负责人 2026-12-22 13:41 裁决）*：网易云 / QQ 音乐仅限个人自用的自托管 `relay/` 中继（非官方 Web 接口 + Cookie 凭据代理 + 音源 URL 解析），凭据不落第三方、不作为公共服务分发；已知存在服务条款与账号风控风险，不绕过会员/DRM 限制，取得官方 OpenAPI 资质后应迁回方案 A。
2. **Linux 开发板音频焦点与多后端冲突**
   - *应对*：由 `audio-engine` 统一管理音频输出设备占用（切换音源或收到 AirPlay/Spotify Connect 接入时自动暂停当前本地/Subsonic 播放，释放 ALSA/PipeWire 通道）。
3. **电容圆环误触与手感调优**
   - *应对*：复用 Tangara 的 Guard 保护通道，并在 `wheel-driver` 配置文件中暴露步进角度阈值、防抖时间与 `DRV2605L` 波形编号，支持在 Flutter 设置页实时调节并热生效。
