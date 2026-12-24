# UltraPod-Lite

> 一款复刻经典 iPod Classic（Click Wheel）交互与液态光学玻璃视觉风格的跨端复古音乐播放器。  
> **核心理念**：做深度功能减法，剥离社交与杂项噪音，专注纯粹的本地与多音源听歌体验。

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Releases](https://img.shields.io/github/v/release/yanjikang/UltraPod-Lite)](https://github.com/yanjikang/UltraPod-Lite/releases)

---

## 核心特性

- **经典 Click Wheel 导航体系**：`音乐` / `Album Flow` / `语音备忘录` / `正在播放` / `设置` 五大一级入口，支持统一输入总线（移动端虚拟触控转盘 + 线性马达震动、桌面键盘/鼠标滚轮、RK3566 实体电容圆环）。
- **大尺寸 3D Album Flow 与封面感知流体背景**：自动采样真实专辑封面像素三色板，随专辑切换与播放实时驱动柔焦流体光波，支持点按封面翻转选曲。
- **光学玻璃播放器与系统锁屏集成**：
  - 全屏动态封面（支持实图流动模糊、视频/GIF 动态封面、LRC 同步歌词）；
  - 完整适配 iOS / Android 锁屏、灵动岛与控制中心封面显示及媒体控制；
  - 播放中自动节流持久化队列与秒级断点，退出重开精准续播。
- **多音源独立隔离管理**（曲库、歌单、收藏、队列与断点互不混杂）：
  - **本地文件**：MP3 / FLAC / M4A / WAV / OGG（自动解析标签与内嵌封面）
  - **Navidrome / OpenSubsonic**：自建音乐服务器与离线无损缓存
  - **网易云音乐 / QQ 音乐**：支持手机端直连（免电脑中继）与自托管 `relay/` 服务，支持 `MUSIC_U` / Cookie 导入登录
  - **Apple Music / Spotify / SoundCloud / Jamendo / Internet Archive**
- **皮肤引擎与跟随系统外观**：预装「曜石黑（Obsidian Black）」「经典白（Classic White）」，支持「跟随系统外观（浅/深）」实时切换与自定义 `.upskin` 皮肤包导入。
- **语音备忘录（Voice Memos）**：支持 WAV / M4A 录制、实时振幅波形预览与本地管理。

---

## 快速开始

### 1. 下载安装移动端（iOS / Android）

- 前往 [GitHub Releases](https://github.com/yanjikang/UltraPod-Lite/releases) 下载对应平台安装包：
  - **Android**：下载 `UltraPod-Lite-android.apk` 直接安装。
  - **iOS**：下载 `UltraPod-Lite-unsigned.ipa`，配合仓库自带的 **`installer/`**（Tauri 2 + Rust 跨平台桌面安装器）使用个人免费 Apple ID 一键自签安装至 iPhone，并常驻系统托盘自动续签。

### 2. 从源码运行 Flutter 客户端（`app/`）

```bash
cd app
flutter pub get
flutter test test/relay_adapter_test.dart
flutter run
```

### 3. 运行桌面 iOS 安装器（`installer/`，可选）

```bash
cd installer/app
npm install && npm run build
cd ..
cargo build --release -p ultrapod-installer-app --features custom-protocol
```

### 4. 启动自托管音乐中继（`relay/`，可选）

手机端默认使用内置直连模式；如需自托管中继服务：

```bash
cd relay
node server.js
```

---

## 仓库结构

```text
├── app/          # Flutter 三端统一主应用（iOS / Android / Desktop / Embedded Linux）
├── installer/    # Tauri 2 + Rust iOS 自签与 7 天托盘续签桌面安装器
├── relay/        # 可选零依赖 Node.js 自托管音乐 API 中继服务
├── DESIGN.md     # 系统架构与硬件适配设计文档
└── LICENSE       # MIT License
```

---

## 开源许可与免责声明

- 本项目源码基于 [MIT License](./LICENSE) 开源。
- 第三方音乐平台音源（含网易云音乐 / QQ 音乐直连与自托管中继模块）仅限个人学习与自用，请遵守对应平台服务条款与当地版权法规，切勿用于商业用途或分发受版权保护的音频内容。
