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
  <a href="#-真实界面预览">真实截图</a> •
  <a href="https://yanjikang.github.io/UltraPod-Lite/" target="_blank">在线演示</a> •
  <a href="#-系统架构">系统架构</a> •
  <a href="#-多音源与平台能力矩阵">多音源矩阵</a> •
  <a href="#-播放源使用指南">播放源指南</a> •
  <a href="#-快速开始">快速开始</a> •
  <a href="#-项目趋势与活跃度曲线">动态曲线图</a> •
  <a href="#-开源许可与免责声明">许可协议</a>
</p>

</div>

---

## 📸 真实界面预览

> 完整演示网站与在线 Web 版体验：**[https://yanjikang.github.io/UltraPod-Lite/](https://yanjikang.github.io/UltraPod-Lite/)**（由 [pages-and-screenshots.yml](./.github/workflows/pages-and-screenshots.yml) 基于真实 Flutter Web 自动构建、截取并部署）

| 主界面（Click Wheel） | 3D Album Flow | 正在播放 | 音乐菜单 | 音源配置 |
| :---: | :---: | :---: | :---: | :---: |
| <img src="./docs/screenshots/01-home.png" alt="主界面" width="180" /> | <img src="./docs/screenshots/02-album-flow.png" alt="3D Album Flow" width="180" /> | <img src="./docs/screenshots/03-now-playing.png" alt="正在播放" width="180" /> | <img src="./docs/screenshots/05-music-menu.png" alt="音乐菜单" width="180" /> | <img src="./docs/screenshots/04-sources.png" alt="音源配置" width="180" /> |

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

## 📖 播放源使用指南

> **通用入口**：
> - **配置音源**：`设置` → `音源账号与服务器配置`
> - **切换音源**：`设置` → `音源账号与服务器配置` → `切换当前激活音源`
> - 所有音源的曲库、歌单、红心收藏、播放队列与秒级断点进度均**完全隔离**，切换时不会相互覆盖。

### 1. 本地无损文件（Local）

1. 切换到「本地」音源后，进入 `音乐` → `曲库管理`。
2. 选择 **`+ 扫描音乐文件夹`** 批量索引整个目录，或选择 **`+ 导入本地音频文件`** 手动添加单曲。
3. 支持 `FLAC / MP3 / M4A / WAV` 等常见格式，扫描结果会写入本地 SQLite 索引，下次打开秒级加载；如需重建可在同一菜单点击 `清空本地索引缓存`。

### 2. Navidrome / OpenSubsonic（自建音乐服务器）

兼容 **Navidrome**、**Gonic** 等遵循 OpenSubsonic 协议的服务端：

1. 进入 `设置` → `音源账号与服务器配置` → `Navidrome / OpenSubsonic`。
2. 依次配置：
   - **服务器地址 (URL)**：例如 `https://music.example.com` 或 `192.168.1.10:4533`
   - **用户名 (Username)**：登录账号
   - **密码**：输入后自动计算加盐 MD5 Token（`MD5(password+salt)`），本地**不保存明文密码**
3. 点击 **`连通性测试 (Ping)`** 确认显示 `✓ 正常`。
4. 点击 **`立即同步远程曲库`**，同步完成后自动切换至该音源；播放页支持无损音频离线缓存（可在配置页查看与清空）。

### 3. 网易云音乐 & QQ 音乐（直连 / 自托管中继）

进入 `设置` → `音源账号与服务器配置` → `网易云音乐（直连 / 中继）` 或 `QQ 音乐（直连 / 中继）`：

- **连接模式（免电脑直连 vs 自托管中继）**：
  - 点击 **`连接模式 / 中继地址`**，留空或填 `direct` 即使用**手机端纯 Dart 直连**（默认推荐，无需电脑）。
  - 如需使用自托管中继，可在本机或服务器运行：
    ```bash
    cd relay
    node server.js   # 默认监听 http://127.0.0.1:30087（可通过 HOST / PORT 环境变量修改）
    ```
    然后将中继服务地址（如 `http://192.168.1.10:30087`）填入 `连接模式 / 中继地址`。
- **登录方式**：
  - **网易云音乐**：支持 **`手机号 + 短信验证码登录`**、**`手机号 + 密码登录`** 与 **`导入 MUSIC_U / Cookie 登录`**（最稳定：在浏览器登录网页版网易云后复制 `MUSIC_U` 的值或完整 Cookie 字符串粘贴即可）。
  - **QQ 音乐**：点击 **`导入 Cookie 登录`**，粘贴浏览器登录后的完整 Cookie 字符串。
- **同步与校验**：登录成功后可点击 `校验登录态`，然后点击 **`同步个人歌单与曲库`**，同步完毕自动切换到对应音源。

### 4. Apple Music（MusicKit）

进入 `设置` → `音源账号与服务器配置` → `Apple Music (MusicKit)`：

- **iOS**：无需填写 Developer Token，直接点击 **`授权连接 Apple Music`** 并同意系统授权，再点击 **`同步资料库歌单与专辑`**。
- **Android / REST API**：需先在 **`Developer Token (Android/API)`** 中填入 JWT Token，再进行授权与同步。
- **Linux**：运行在 **AirPlay 2 接收模式**（仅作为接收端）。
- 受 DRM 限制，不支持倍速播放与离线导出。

### 5. Spotify（OAuth 2.0 PKCE + App Remote）

1. 前往 [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) 创建应用，将 Redirect URI 设为 `ultrapod://spotify-callback`（也可在 App 内自定义）。
2. 进入 `设置` → `音源账号与服务器配置` → `Spotify (PKCE / Remote)`，填写 **`Client ID 配置`** 与 **`Redirect URI 回调地址`**。
3. 点击 **`OAuth 2.0 (PKCE) 授权登录`** 完成浏览器授权（桌面端或未自动跳回时，可点击 **`粘贴 OAuth 回调链接`** 手动粘贴 `ultrapod://spotify-callback?code=...&state=...`）。
4. 授权成功后点击 **`同步歌单、收藏与专辑`**；需要实时控播可点击 **`连接本机 SpotifyAppRemote`**。
5. 受 DRM 限制，不支持倍速播放与离线缓存。

### 6. 开放曲库（Internet Archive / Jamendo / SoundCloud）

均在 `设置` → `音源账号与服务器配置` 下进入对应项：

- **Internet Archive（免 Key）**：无需任何账号或 API Key，直接点击 **`一键加载热门公开档案`**，或通过 **`检索公开音频档案`** 输入关键词（如 `jazz`、`ambient`、`classical`）。
- **Jamendo 独立曲库与电台**：前往 [developer.jamendo.com](https://developer.jamendo.com/) 申请应用 Client ID，填入 **`Client ID 配置`** 后点击 **`同步独立曲库与电台流`** 或按关键词检索。
- **SoundCloud 公开流**：在 **`Client ID 配置`** 中填入公开流访问 Client ID，随后使用 **`检索 SoundCloud 公开曲目`** 或 **`一键加载推荐公开流`**。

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
