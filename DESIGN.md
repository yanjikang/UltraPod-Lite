# UltraPod-Lite 跨三端复古随身听项目设计文档

> **定位**：复刻经典 iPod Classic（Click Wheel）交互与 UltraPod 视觉风格，做深度功能减法，专注于纯粹听歌与语音备忘录的跨平台软件及开源硬件方案。
> **目标平台**：iOS / Android / Linux 嵌入式开发板（三端统一 UI）

---

## 1. 产品设计（经典 iPod 优先）

### 1.1 功能范围（MVP）
- **保留核心音乐能力**
  - Click Wheel 极坐标滑动手势 + 线性马达触觉反馈（Haptics）
  - 多音源独立管理（各自维护曲库、歌单、收藏、队列与断点进度，互不混杂）：
    1. **本地文件**（MP3 / FLAC / M4A / WAV / OGG，支持 ID3/Vorbis 标签与内嵌封面解析）
    2. **OpenSubsonic / Subsonic**（Navidrome、Gonic 等自建服务器，支持流式播放与离线缓存）
    3. **Spotify**（移动端 App Remote / Web Playback；Linux 端通过 `librespot` 实现 Spotify Connect + Web API 浏览）
    4. **Apple Music**（iOS 原生 MusicKit；Android MusicKit SDK；Linux 端通过 AirPlay 2 接收投屏）
    5. **开放曲库**（SoundCloud / Jamendo / Internet Archive）
    6. **网易云音乐 / QQ 音乐**（自托管社区 API 中继，个人自用；设备内手机号验证码或 Cookie 导入登录，不跳转/不打开官方 App；凭据仅存本地与自托管中继）
  - **Album Flow / Cover Flow**：3D 透视专辑封面翻动浏览
  - **完整播放控制**：播放队列编辑、收藏、进度条快进快退、LRC 歌词同步、4 种播放模式（顺序 / 单曲循环 / 列表循环 / 随机）、睡眠定时、倍速播放（0.1x–2.0x）
- **保留扩展工具**
  - **语音备忘录（Voice Memos）**：快速录音、列表回放、本地保存（M4A/WAV），支持开发板外接麦克风
- **皮肤与主题引擎**
  - **预装 2 套基础皮肤**：UltraPod 风格「曜石黑（Obsidian Black）」「经典白（Classic White）」
  - **自定义皮肤**：通过标准 `skin.json` + 资源包动态加载，支持机身材质、屏幕配色、字体、转盘纹理与图标自定义
- **已裁剪项**
  - 便签、相机、电子书、日历、健身记录、小游戏、桌面小组件、手表伴侣端

### 1.2 经典 iPod 菜单层级（模式一）

```text
主菜单 (Main Menu)
├── 音乐 (Music)  ──────────────> [当前激活音源的曲库视图]
│   ├── 播放列表 (Playlists)      (右上角/状态栏指示当前音源: 本地 / Navidrome / Spotify / ...)
│   ├── 艺术家 (Artists)
│   ├── 专辑 (Albums)
│   ├── 歌曲 (Songs)
│   ├── 文件夹 (Folders)          [仅本地/部分支持]
│   └── 切换音源 (Switch Source)  ──> 本地 / Subsonic / Spotify / Apple Music / SoundCloud / Jamendo / Archive / 网易云 / QQ 音乐
├── Album Flow                  ──> 横向 3D 专辑封面流（支持搜索过滤）
├── 语音备忘录 (Voice Memos)
│   ├── 开始新录音
│   └── 录音列表 (按时间倒序回放/删除)
├── 正在播放 (Now Playing)      ──> 封面 / 进度 / 歌词 / 队列 / 倍速
└── 设置 (Settings)
    ├── 音源账号与服务器配置 (Navidrome / Spotify / Apple Music / 网易云 / QQ 音乐 / ...)
    ├── 皮肤与外观 (默认黑 / 默认白 / 导入自定义皮肤)
    ├── 播放设置 (睡眠定时 / 淡入淡出 / 音频输出设备)
    ├── 触觉与转盘灵敏度 (Haptics 开关 / 滚动阻尼)
    └── 关于与硬件信息 (电量 / 存储 / 网络状态)
```

> **交互约定（对齐 UltraPod 原版视觉与交互）**：
> - **Edge-to-Edge 上下二分全屏比例**：移动端上半屏全幅展示（约 49% 高度），下半屏为大尺寸虚拟 Click Wheel（约 51% 高度）；**Linux 开发板端支持「全屏无虚拟转盘模式」**（由实体电容圆环驱动）。
> - **主页（`Main Menu`）**：采用复古竖纹壁纸背景上的**横向居中放大图标队列**（`音乐` / `Album Flow` / `语音备忘录` / `正在播放` / `设置`），转盘滑动时图标左右切换居中放大，底部常驻**悬浮「正在播放」磨砂胶囊条**。
> - **二级菜单**：进入子层级后采用经典**左右分屏**（左列菜单+红/蓝高亮条，右列动态封面/状态预览），并配备左右推拉（Push/Pop）转场动画。
> - **正在播放（`Now Playing`）**：专辑封面全幅铺满上半屏（配底部暗角渐变 + 左下角歌名 + 贯穿式动态呼吸音频波形进度条），支持中心键切换半透明歌词浮层与 Spatial Zoom 放大入场。

---

## 2. 跨三端软件架构（Route A）

采用 **「Flutter 统一 UI 层 + 平台音频/硬件适配层」** 架构：

```text
+-------------------------------------------------------------------+
|                   Flutter UI & 状态管理层 (Dart)                   |
|  - 经典 iPod 导航栈与菜单状态机                                    |
|  - 自定义皮肤引擎 (skin.json 解析 & 动态主题渲染)                   |
|  - Cover Flow 3D 视图 / 虚拟 Click Wheel 手势组件                  |
|  - 统一抽象接口: AudioSourceAdapter / PlayerEngine / VoiceRecorder |
+----------------------------------+--------------------------------+
                                   |
         +-------------------------+-------------------------+
         v                                                   v
+-----------------------------+               +-----------------------------+
|    移动端适配层 (iOS/Android) |               |   Linux 开发板适配层 (eLinux) |
| - just_audio + audio_service|               | - Flutter-elinux (Wayland)  |
| - MusicKit (iOS/Android)    |               | - Rust Audio Daemon (IPC)   |
| - Spotify App Remote SDK    |               |   ├─ symphonia (本地解码)   |
| - record (原生录音)          |               |   ├─ librespot (Spotify)    |
| - HapticFeedback (系统马达)  |               |   ├─ shairport-sync(AirPlay)|
+-----------------------------+               |   └─ ALSA/PipeWire 录音     |
                                              | - Linux evdev 输入映射       |
                                              +-----------------------------+
```

### 2.1 统一音源抽象接口 (`AudioSourceAdapter`)
为了避免在 UI 层出现大量 `if (source == spotify)` 判断，所有音源实现统一契约：
- `getCapabilities()`：声明该音源是否支持搜索、歌词、离线缓存、倍速、文件夹浏览、独立控制（例如开发板上的 Apple Music 仅作为 AirPlay 接收端，只展示“正在接收投屏”状态页面）。
- `fetchPlaylists() / fetchArtists() / fetchAlbums() / fetchTracks()`：分页拉取标准 `TrackModel` / `AlbumModel`。
- `playTrack(track, queue)` / `pause()` / `seek()` / `setSpeed()`：调度底层播放器执行播放。

### 2.2 网易云音乐 / QQ 音乐音源（默认手机直连 + 可选自托管中继）

> **决策留痕**：负责人于 `2026-12-22 13:41` 裁决设备内登录播放（不需要打开官方 App），授权凭据处理与非官方接口适用范围；并于 `2026-12-23 16:48` 进一步拍板**做法 2（彻底免电脑中继，手机端独立直连）**，要求 iPhone 脱离电脑与局域网、使用蜂窝流量也可直接登录与听歌。

- **双模形态（默认直连，零新增 Flutter 依赖）**：
  - **默认手机直连（`direct` 模式）**：在 `app/lib/sources/relay/direct_music_crypto.dart`（纯 Dart FIPS-197 AES-128-CBC + `BigInt.modPow` RSA 1024 + MD5 `zza` 签名，逐字节对齐 Node/OpenSSL 黄金向量）与 `direct_music_backend.dart` 中直接发起 HTTPS 请求，完全不依赖电脑端 `relay/` 进程。
  - **可选自托管中继**：在音源配置页将「连接模式 / 中继地址」改为 `http://<relay-host>:30087` 时，自动切回 `relay/` Node.js 无状态中继模式；iOS `Info.plist` 已配置 `NSAppTransportSecurity`（`NSAllowsArbitraryLoads` / `NSAllowsLocalNetworking`）与 `NSLocalNetworkUsageDescription` 以兼容音频 HTTP 流与局域网服务。
- **登录方式（均无需打开官方 App）**：
  - 网易云音乐：手机号 + 短信验证码登录（`weapi/sms/captcha/sent`、`weapi/login/cellphone`），或 Cookie 导入；二维码登录可作为可选辅助（扫码确认那一下仍需手机官方 App）。
  - QQ 音乐：Cookie 导入登录（浏览器登录一次后导入 Cookie，设备内不跳转官方 App）；手机号验证码登录受上游风控限制，暂不提供。
- **状态隔离**：`AudioSourceType` 新增 `netease`、`qqMusic`，沿用 `AudioSourceAdapter` 契约与按音源独立的曲库/歌单/收藏/队列/断点隔离。
- **能力边界与限制**：仅支持个人自用的账号曲库只读与播放；不绕过会员/DRM 限制，付费音源可能仅返回试听片段或不可播放；非官方接口无 SLA，平台风控可能导致登录或取流失效，需随上游协议变化维护。
- **启动与验收**：`cd relay && npm start`（默认监听 `127.0.0.1:30087`，可用 `PORT`/`HOST` 覆盖）；`npm test` 运行零依赖 `node:test` 单元测试（weapi 加密向量、QQ 签名、Cookie 解析与 HTTP 路由契约）。
- **统一 API 契约**：`GET /health`；`POST /api/{netease|qqMusic}/auth/sms/send|login`（仅网易云）；`POST /api/{source}/auth/cookie`；`GET /api/{source}/auth/status|playlists|playlist/{id}|track/{id}/url|track/{id}/lyric`。登录态通过 `X-Relay-Cookie` 请求头由设备端逐次携带，中继无状态、不落盘凭据。
- **合规边界**：凭据仅存于设备本地与自托管中继（不上传第三方），不作为公共服务分发；如后续取得官方 OpenAPI 合作资质，应切换至方案 A 并裁剪本中继实现。

### 2.3 iOS 桌面自签安装器（`installer/`，方案 B）

> **决策留痕**：负责人于 `2026-12-22 14:29` 裁决采用**方案 B**（参考 Poki Setup 分层思路，自研极简 Tauri 2 + Rust 专属 iOS 安装器，保持许可证完全自主、不引入 AGPL-3.0 依赖），批准下方依赖清单及可配置远程 Anisette v3 + 本地/GitHub Releases 双 `.ipa` 来源策略；并于 `2026-12-23 15:12` 进一步批准将底层苹果认证与签名引擎切换为 MIT 许可、持续跟进上游协议变动的成熟 Rust 引擎 **`isideload`**（替代手写 GSA/Anisette/CSR/签名实现，保留既有 Tauri 2 壳、托盘 7 天续签守护与专属 `com.ultrapod.ultrapodLite` 校验）。

- **工程分层（Cargo Workspace）**：`installer/` 独立于 `app/` 与 `hardware-daemon/`，包含 3 个成员：
  - `installer/core`（`ultrapod-installer-core`）：无 UI 纯业务逻辑，封装 `isideload` 引擎提供 `apple/`（GSA-SRP 登录、受信任设备与短信双 2FA、Anisette v3 独立设备身份与自动重同步、开发证书与描述文件签发）、`device/`（`idevice` USB/Wi-Fi 设备发现、已装应用身份核验与 Wi-Fi 同步开启）、`keeper.rs`（7 天到期追踪 `phones.json` 与无人值守 Wi-Fi 自动续签条件守卫）、`vault.rs`（系统钥匙串凭据存储与日志脱敏）、`ipa_source.rs`（专属 `com.ultrapod.ultrapodLite` `.ipa` 校验、本地缓存与 GitHub Releases 拉取）。
  - `installer/cli`（`ultrapod-installer`）：与 GUI 共用 `core` 的命令行入口，用于本地联调、脚本化验收与排错。
  - `installer/app`（Tauri 2 + React + Vite + TypeScript）：极简薄壳，零第三方 UI 组件库、手写 CSS；仅保留 3 个核心页（`Install` 安装 / `Devices` 设备与续签 / `Apple ID` 账号），支持交互式设备/短信 2FA、关窗隐藏到系统托盘与每 6 小时 `keeper_loop` 自动续签。
- **能力与安全边界**：
  - **免费 Apple ID 限制**：免费团队签名有效期 7 天、单设备最多 3 个活跃自签 App、每 7 天最多注册 10 个 App ID；本地播放、后台音频、语音备忘录、OpenSubsonic、开放曲库、Spotify、网易云/QQ 中继均可正常工作，**Apple Music（`MusicKit`）因需付费开发者账号开通 App Service 而在免费自签下不可用**（安装器需向用户明示）。
  - **Anisette 与 `.ipa` 来源**：默认使用 `https://ani.iloader.app`（支持自定义任何 Anisette v3 地址，跨 Windows/macOS 零 iTunes DLL 依赖）；`.ipa` 支持本地选择文件或拉取 GitHub Releases 中由 `.github/workflows/build-ios-ipa.yml` 构建的 `UltraPod-Lite-unsigned.ipa`。
  - **凭据与安全防护**：Apple 密码与会话仅存系统钥匙串（`keyring`），本地状态文件收紧访问权限，日志落盘具备脱敏断言确保不输出邮箱/密码/令牌；替换已有开发证书必须用户显式确认。
- **已审批依赖清单**：
  - Rust 基础：`tokio`、`reqwest`、`rustls`、`serde`、`serde_json`、`plist`、`zip`、`chrono`、`thiserror`、`tracing`、`clap`、`keyring`、`sha2`
  - Apple 认证、签名与设备传输：`isideload`（MIT，含 `fs-storage`、`apple-codesign-quick`、Anisette v3、RSA-2048 证书与双 2FA）、`idevice`（`0.1.68`，与 `isideload` 共享 `IdeviceProvider`）
  - Tauri 2 与前端壳：`tauri`（v2）、`tauri-plugin-log`、`tauri-plugin-dialog`、`react`、`react-dom`、`@tauri-apps/api`（v2）、`vite`、`typescript`

---

## 3. 自定义皮肤规范（`skin.json` 草案）

每个皮肤为一个独立文件夹或 `.upskin`（ZIP 压缩包），内部结构如下：

```text
obsidian_black/
├── skin.json          # 皮肤元数据与样式配置
├── assets/
│   ├── chassis_bg.png # 机身外壳纹理（支持 9-patch 或平铺）
│   ├── wheel_bg.png   # 转盘底图（可选）
│   └── font.ttf       # 自定义像素/经典无衬线字体（可选）
```

`skin.json` 核心字段示例：
```json
{
  "id": "ultrapod-obsidian-black",
  "name": "曜石黑 (Obsidian Black)",
  "version": "1.0.0",
  "author": "Builtin",
  "layout": {
    "hardwareModeHideWheel": true,
    "screenCornerRadius": 12
  },
  "colors": {
    "chassis": "#1A1A1C",
    "screenBg": "#111214",
    "primaryText": "#F5F5F7",
    "secondaryText": "#8E8E93",
    "highlightBg": "#0A84FF",
    "highlightText": "#FFFFFF",
    "wheelSurface": "#2C2C2E",
    "wheelCenter": "#1A1A1C",
    "wheelIcon": "#AEAEB2",
    "accent": "#0A84FF"
  },
  "typography": {
    "fontFamily": "ClassicSans",
    "titleSize": 16,
    "itemSize": 14
  }
}
```

---

## 4. Linux 开发板硬件与输入设计

### 4.1 主控与屏幕选型（兼顾成本与 `flutter-elinux` 流畅度）
- **主控选型（锁定 RK3566 2GB+ 平台，整机 DIY 成本约 ¥280–360）**：
  - **瑞芯微 RK3566（如立创·泰山派 / Radxa Zero 3W，2GB RAM 起步）**：四核 Cortex-A55 + **Mali-G52 2EE GPU**（支持 OpenGL ES 3.2 / Vulkan 1.1），可稳跑 60fps Flutter UI（Cover Flow 3D 动效）与 Rust 音频后台（`librespot` + `shairport-sync`）。不建议 512MB 内存板卡（如 Pi Zero 2W），易 OOM 与掉帧。
- **屏幕**：2.8 寸 ~ 3.5 寸 4:3 或 1:1 IPS 屏（如 640×480 或 480×480，MIPI DSI 接口），配合纯黑/纯白面板还原实体 iPod 质感。
- **音频与录音**：I2S 音频编解码芯片 **WM8960** 或 **ES8388**（兼顾高音质 3.5mm 耳放输出与 Voice Memos 硬件麦克风输入）。

### 4.2 电容触摸圆环方案（仅复用 Tangara 开源圆环设计）
主控与系统完全采用上述 RK3566 + Flutter-elinux，输入硬件仅借鉴/复用 **Tangara 开源项目的 Click Wheel 前面板子系统**（子板 BOM 成本约 ¥35–50）：

1. **电容圆环与触摸芯片（AT42QT2120）**：
   - 采用 **Microchip AT42QT2120**（I2C 地址 `0x1C` + `INT` 中断线），直接挂载到 RK3566 的 I2C 总线，无需额外单片机中转。
   - 电极布局复用 Tangara 方案：`KEY0/1/2` 组成 3 组交错环形铜箔电极（芯片内置 QTouchADC 滚轮模式直接插值输出 0–255 角度），`KEY3` 为中心确认键，`KEY4` 为外圈 Guard 防手掌误触通道；可选背面叠加 5 颗贴片锅仔片微动保留物理按压手感。
2. **触觉反馈（DRV2605L + LRA 线性马达）**：
   - 共用同一组 I2C 总线挂载 TI **DRV2605L**（地址 `0x5A`）驱动一颗 LRA 线性马达。每转过设定角度（如 15°）即触发内置清脆“咔哒”波形，模拟物理机械阻尼。
3. **标准 Linux 输入解耦（`evdev` / `uinput`）**：
   - `wheel-driver` 守护进程监听 `INT` 中断并读取 `AT42QT2120` 增量，通过内核 `/dev/uinput` 注入标准 **`REL_WHEEL`** 与 **`KEY_ESC` / `KEY_ENTER` / `KEY_PLAYPAUSE` / `KEY_NEXTSONG` / `KEY_PREVIOUSSONG`** 事件。
   - **好处**：Flutter UI 层完全无感知硬件差异，PC 开发阶段直接用**鼠标滚轮 + 键盘**即可 1:1 模拟开发板操作。

---

## 5. 建议的仓库目录结构

```text
d:\音乐软件\
├── DESIGN.md                  # 本文档
├── app/                       # Flutter 三端统一前端应用 (iOS / Android / eLinux)
│   ├── lib/
│   │   ├── core/              # 导航状态机、音频抽象层、皮肤引擎
│   │   ├── sources/           # 本地 / Subsonic / Spotify / AppleMusic / 开放曲库 / 中继音源适配器
│   │   ├── features/          # 主菜单 / Album Flow / 正在播放 / 语音备忘录 / 设置
│   │   └── widgets/           # ClickWheel 组件 / CoverFlow 组件
│   └── assets/skins/          # 预装 黑/白 两套 UltraPod 风格皮肤
├── relay/                     # 自托管网易云 / QQ 音乐 API 中继 (Node.js, 零第三方依赖)
├── installer/                 # iOS 桌面自签安装器 (Tauri 2 + Rust Workspace: core/cli/app)
├── hardware-daemon/           # Linux 开发板专用后台服务 (Rust)
│   ├── audio-engine/          # symphonia + librespot + shairport-sync 封装 + IPC
│   └── wheel-driver/          # 电容触摸圆环 I2C 读取 -> evdev 映射 + DRV2605L 震动
└── hardware-pcb/              # (预留) 电容触摸圆环 PCB 原理图与封装设计
```

---

## 6. 建议的推进路线（Phase 1 → Phase 4）

1. **Phase 1：Flutter 核心骨架 + 皮肤引擎 + 本地播放（PC/手机先跑通）**
   - 搭建项目，完成 Click Wheel 虚拟转盘 + 键盘/滚轮映射、黑白两套皮肤、经典菜单栈、本地音乐播放与语音备忘录。
2. **Phase 2：开放网络音源接入**
   - 接入 **OpenSubsonic (Navidrome)**、**SoundCloud / Jamendo / Internet Archive**、**Album Flow** 与歌词。
3. **Phase 3：商业平台适配**
   - 移动端接入 **Apple Music (MusicKit)** 与 **Spotify (App Remote)**。
4. **Phase 4：Linux 开发板联调**
   - 在目标 Linux 开发板上部署 `flutter-elinux` + Rust 音频/硬件守护进程（`librespot` + `shairport-sync` + 电容触摸圆环 `evdev` 驱动）。
