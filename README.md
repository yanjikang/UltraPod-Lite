# UltraPod-Lite

> 一款复刻经典 iPod Classic（Click Wheel）交互与 UltraPod 视觉风格的跨三端复古随身听。  
> **核心理念**：做深度功能减法，剥离社交与杂项工具，专注纯粹的本地/多音源听歌与语音备忘录体验。

---

## 目标平台

| 平台 | 运行载体 | 核心交互方式 |
| :--- | :--- | :--- |
| **iOS** | Flutter + 原生音频/MusicKit/Spotify SDK | 屏幕下半区虚拟 Click Wheel + 系统线性马达 (Haptics) |
| **Android** | Flutter + 原生音频/MusicKit/Spotify SDK | 屏幕下半区虚拟 Click Wheel + 系统震动反馈 |
| **Linux 开发板** | **RK3566 (2GB+)** + `flutter-elinux` (Wayland) | 全屏显示 + **Tangara 方案电容触摸圆环** (`AT42QT2120` + `DRV2605L`) |

---

## 核心特性

- **经典 iPod 导航体系**：`音乐` / `Album Flow` / `语音备忘录` / `正在播放` / `设置` 五大一级入口，支持右半屏动态预览与层级入栈/出栈动画。
- **多音源独立管理**：曲库、歌单、收藏、播放队列与断点进度按音源隔离，互不混杂：
  - **本地文件**（MP3 / FLAC / M4A / WAV / OGG，支持标签与内嵌封面）
  - **OpenSubsonic / Subsonic**（Navidrome、Gonic 等自建音乐服务器）
  - **Spotify**（移动端 App Remote / Web Playback；开发板 `librespot` + Web API）
  - **Apple Music**（iOS/Android MusicKit；开发板 AirPlay 2 接收）
  - **开放曲库**（SoundCloud / Jamendo / Internet Archive）
  - **网易云音乐 / QQ 音乐**（个人自用自托管中继：设备内手机号验证码或 Cookie 导入登录，无需打开官方 App；详见 `DESIGN.md` 第 2.2 节合规边界）
- **自定义皮肤引擎**：预装 UltraPod 风格「曜石黑」「经典白」两套皮肤，支持通过 `.upskin` / `skin.json` 自定义机身纹理、配色、字体与转盘样式。
- **语音备忘录（Voice Memos）**：快速录音、列表回放与本地管理（开发板支持 I2S 硬件麦克风）。

---

## 技术栈总览

- **前端 UI（三端统一）**：Flutter (Dart) + `flutter-elinux`（Embedded Linux）
- **移动端底层**：`just_audio` + `audio_service` + `record` + Platform Channel（MusicKit / Spotify App Remote）
- **Linux 开发板底层**：Rust 音频与硬件守护进程（`symphonia`、`librespot`、`shairport-sync`、ALSA/PipeWire、`evdev/uinput` + I2C 驱动）
- **硬件方案（开发板）**：RK3566（泰山派 / Radxa Zero 3W）+ 2.8~3.5 寸 IPS 屏 + WM8960/ES8388 音频板 + Tangara Click Wheel 子板
- **iOS 桌面安装器（`installer/`，可选配套）**：Tauri 2 + Rust Workspace（`core` + `cli` + 极简 React 桌面壳），支持 Windows/macOS 个人免费 Apple ID 自签安装与托盘 7 天自动续签（详见 `DESIGN.md` 第 2.3 节）

---

## 文档索引

- [系统架构与硬件设计文档 (DESIGN.md)](./DESIGN.md)
- [分阶段开发计划 (docs/DEVELOPMENT_PLAN.md)](./docs/DEVELOPMENT_PLAN.md)
