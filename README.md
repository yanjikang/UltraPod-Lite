<div align="center">

<img src="./assets/brand/ultrapod-icon.png" alt="UltraPod-Lite Icon" width="136" height="136" />

# UltraPod-Lite

**一款融合经典 Click Wheel 盲操交互与液态光学玻璃美学的跨端复古随身听**

*做深度功能减法，剥离社交噪音与信息流，回归纯粹的听歌体验*

<p>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-ff5630?style=flat-square" alt="MIT License" /></a>
  <a href="https://github.com/yanjikang/UltraPod-Lite/releases"><img src="https://img.shields.io/github/v/release/yanjikang/UltraPod-Lite?style=flat-square&color=111827&label=Release" alt="Latest Release" /></a>
  <a href="https://github.com/yanjikang/UltraPod-Lite/releases"><img src="https://img.shields.io/github/downloads/yanjikang/UltraPod-Lite/total?style=flat-square&color=2563eb&label=Downloads" alt="Total Downloads" /></a>
  <a href="https://github.com/yanjikang/UltraPod-Lite/stargazers"><img src="https://img.shields.io/github/stars/yanjikang/UltraPod-Lite?style=flat-square&color=f59e0b&label=Stars" alt="GitHub Stars" /></a>
  <img src="https://img.shields.io/badge/Flutter-3.x%20(iOS%20%7C%20Android%20%7C%20Linux)-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Installer-Tauri%202%20%2B%20Rust-DEA584?style=flat-square&logo=rust&logoColor=111827" alt="Tauri 2 + Rust" />
</p>

<p>
  <a href="#-核心亮点">核心亮点</a> •
  <a href="#-系统架构">系统架构</a> •
  <a href="#-多音源与平台能力矩阵">多音源矩阵</a> •
  <a href="#-快速开始">快速开始</a> •
  <a href="#-项目趋势与活跃度曲线">动态曲线图</a> •
  <a href="#-开源许可与免责声明">许可协议</a>
</p>

</div>

---

## ✨ 核心亮点

| 模块 | 设计与工程亮点 |
| :--- | :--- |
| **🎛️ 经典 Click Wheel 统一交互** | 完整还原 `音乐 / Album Flow / 语音备忘录 / 正在播放 / 设置` 五大一级入口与层级滑入动画；所有触控转盘、键盘方向键、鼠标滚轮与 RK3566 硬件电容圆环统一走 `PodInputBus`，配合系统线性马达（Haptics）提供清脆物理阻尼感。 |
| **🌊 大尺寸 3D Album Flow 与封面感知流体** | 自适应超大 3D 透视专辑封面流（支持点按两侧切换与点按中心 180° 翻转选曲）；内置零第三方依赖的 `dart:ui` 12 色相像素聚类引擎（`CoverFluidPalette`），从每张真实封面提取主/副/点缀三色，实时驱动柔焦封面底与 3 层有机流体光波。 |
| **💎 液态光学玻璃播放器 & 系统锁屏融合** | 全屏动态封面（支持实图流动模糊、MP4/GIF 动态封面、LRC 同步歌词与 0.1x–2.0x 无级倍速）；原生对接 iOS / Android 锁屏、灵动岛与控制中心封面显示及切歌控制；播放中每 3 秒节流持久化队列顺序与精准秒级断点，杀掉 App 重开精准续播。 |
| **🔀 9 大音源彻底隔离管理** | 本地无损、Navidrome/OpenSubsonic、网易云音乐、QQ 音乐、Apple Music、Spotify、Internet Archive、Jamendo、SoundCloud 各音源独立维护曲库、歌单、红心收藏、播放队列与断点进度，互不串台。 |
| **🎨 皮肤引擎 & 跟随系统外观** | 预装「曜石黑（Obsidian Black）」「经典白（Classic White）」，支持「**跟随系统外观（浅/深）**」实时响应系统深浅色切换，并支持导入自定义 `.upskin` ZIP 皮肤包。 |
| **📦 配套桌面 iOS 自签安装器 (`installer/`)** | 基于 Tauri 2 + Rust (`isideload` / `idevice`) 构建，Windows/macOS 免费个人 Apple ID 3 步一键自签安装 `.ipa`，关窗常驻系统托盘执行 7 天到期自动续签。 |

---

## 🏗️ 系统架构

```mermaid
flowchart LR
    subgraph Input["统一输入总线 (PodInputBus)"]
        I1["iOS / Android 虚拟 Click Wheel + Haptics"]
        I2["Desktop 键盘 / 滚轮"]
        I3["RK3566 实体电容圆环 (evdev / I2C)"]
    end

    subgraph Core["UltraPod-Lite 核心引擎 (Flutter / Dart)"]
        Nav["PodController\n导航栈 · 音源隔离会话 · 断点持久化"]
        Art["ArtworkCacheManager\nL1 LRU / L2 磁盘 / L3 网络 + CoverFluidPalette 取色"]
        Skin["SkinController\nToken 皮肤引擎 · 跟随系统深浅色 · .upskin"]
        Audio["JustAudioPlayerEngine\njust_audio + audio_service 锁屏封面/控制"]
    end

    subgraph Sources["多音源适配器层 (严格隔离)"]
        S1["本地无损\nFLAC/MP3/M4A/WAV"]
        S2["OpenSubsonic\nNavidrome / Gonic"]
        S3["网易云 / QQ 音乐\n纯 Dart 直连 / relay/"]
        S4["Apple Music / Spotify\nMusicKit / PKCE"]
        S5["开放档案\nArchive / Jamendo / SC"]
    end

    subgraph Companion["可选生态配套"]
        Ins["installer/\nTauri 2 + Rust iOS 自签与托盘续签"]
        Rel["relay/\n零依赖 Node.js 自托管音乐中继"]
    end

    Input --> Nav
    Nav --> Art
    Nav --> Skin
    Nav --> Audio
    Nav --> Sources
    S3 -. 可选 .-> Rel
    Ins -. USB / Wi-Fi 自签安装 .-> Core
```

---

## 🎧 多音源与平台能力矩阵

| 音源 | 本地直连 / 认证方式 | 封面流体取色 | LRC 歌词 | 0.1x–2.0x 倍速 | 离线缓存 |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **本地文件** | 本机文件夹扫描 + SQLite 索引 | ✅ | ✅ | ✅ | ✅ 原生本地 |
| **Navidrome / OpenSubsonic** | 加盐 MD5 Token（不存明文密码） | ✅ | ✅ | ✅ | ✅ 无损缓存 |
| **网易云音乐** | 手机端纯 Dart 直连（推荐 `MUSIC_U` / Cookie 导入）或自托管 `relay/` | ✅ | ✅ | ✅ | — |
| **QQ 音乐** | 手机端纯 Dart 直连（Cookie 导入）或自托管 `relay/` | ✅ | ✅ | ✅ | — |
| **Apple Music** | iOS/Android MusicKit · Linux AirPlay 2 | ✅ | 官方 | 受 DRM 限制 | 受 DRM 限制 |
| **Spotify** | OAuth 2.0 PKCE + App Remote | ✅ | — | 受 DRM 限制 | 受 DRM 限制 |
| **Internet Archive / Jamendo / SoundCloud** | 公开流 / Client ID | ✅ | — | ✅ | — |

---

## 🚀 快速开始

### 1. 直接下载移动端成品包（推荐）

前往 [GitHub Releases](https://github.com/yanjikang/UltraPod-Lite/releases) 获取最新预编译包与 SHA-256 校验文件：

- **Android**：下载 `UltraPod-Lite-android.apk` 直接安装（支持 Android 7.0+ / `minSdk 24`）。
- **iOS**：下载 `UltraPod-Lite-unsigned.ipa`，使用仓库内置的 **`installer/`**（或 AltStore / SideStore）即可通过免费 Apple ID 自签安装至 iPhone，无需越狱。

### 2. 从源码运行 Flutter 客户端（`app/`）

```bash
cd app
flutter pub get
flutter test test/relay_adapter_test.dart
flutter run
```

编译单平台发行包：

```bash
# Android Release APK
flutter build apk --release

# iOS Unsigned Release App (macOS + Xcode)
flutter build ios --release --no-codesign
```

### 3. 构建配套桌面 iOS 安装器（`installer/`，可选）

```bash
cd installer/app
npm install && npm run build
cd ..
cargo build --release -p ultrapod-installer-app --features custom-protocol
```

### 4. 启动自托管音乐中继（`relay/`，可选）

移动端默认开启**手机直连模式（免电脑）**；如需局域网/云服务器自托管中继：

```bash
cd relay
node server.js
```

---

## 📈 项目趋势与活跃度曲线

### ⭐ Star History 增长曲线

<div align="center">
  <a href="https://www.star-history.com/#yanjikang/UltraPod-Lite&Date">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=yanjikang/UltraPod-Lite&type=Date&theme=dark" />
      <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=yanjikang/UltraPod-Lite&type=Date" />
      <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=yanjikang/UltraPod-Lite&type=Date" width="100%" />
    </picture>
  </a>
</div>

### 🔥 代码提交活跃度曲线（Commit Activity Graph）

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://github-readme-activity-graph.vercel.app/graph?username=yanjikang&repo=UltraPod-Lite&bg_color=0d1117&color=e6edf3&line=ff5630&point=ffffff&area=true&area_color=ff5630&hide_border=true&custom_title=UltraPod-Lite%20Commit%20Activity" />
    <source media="(prefers-color-scheme: light)" srcset="https://github-readme-activity-graph.vercel.app/graph?username=yanjikang&repo=UltraPod-Lite&bg_color=ffffff&color=111827&line=ff5630&point=111827&area=true&area_color=ff5630&hide_border=true&custom_title=UltraPod-Lite%20Commit%20Activity" />
    <img alt="UltraPod-Lite Commit Activity Graph" src="https://github-readme-activity-graph.vercel.app/graph?username=yanjikang&repo=UltraPod-Lite&bg_color=0d1117&color=e6edf3&line=ff5630&point=ffffff&area=true&area_color=ff5630&hide_border=true&custom_title=UltraPod-Lite%20Commit%20Activity" width="100%" />
  </picture>
</div>

---

## 📂 仓库目录结构

```text
UltraPod-Lite/
├── app/              # Flutter 三端统一主应用（iOS / Android / Desktop / Embedded Linux）
├── assets/brand/     # 品牌与项目展示图标资源
├── installer/        # Tauri 2 + Rust iOS 自签安装器（含 CLI 与系统托盘 7 天续签守护）
├── relay/            # 零依赖 Node.js 可选音乐中继服务
├── .github/workflows/# 自动化 CI：Dart 单测、iOS Unsigned IPA、Android Release APK
├── DESIGN.md         # 系统架构与 RK3566 硬件适配设计文档
└── LICENSE           # MIT License
```

---

## 📄 开源许可与免责声明

- 本项目全部原创源码基于 **[MIT License](./LICENSE)** 开源，欢迎 Star、Fork 与提交 Pull Request。
- 第三方音乐平台接口（含网易云音乐 / QQ 音乐直连与自托管中继模块）仅限个人学习与自用，请遵守对应平台服务条款与当地版权法规，切勿用于商业用途或分发受版权保护的音频内容。
