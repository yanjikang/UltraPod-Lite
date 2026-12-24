# Rules

> 本文件为项目开发的最高遵循准则。所有开发工作、架构调整、代码提交与协作交流均须严格遵守。

---

## 目录
- [一、文档驱动开发规范](#一文档驱动开发规范)
- [二、决策与审批机制](#二决策与审批机制)
- [三、Git 提交规范](#三git-提交规范)
- [四、任务完成时间线追踪规范](#四任务完成时间线追踪规范)
- [五、标准任务执行流水线](#五标准任务执行流水线)
- [六、项目任务时间线记录表 (Timeline Log)](#六项目任务时间线记录表-timeline-log)

---

## 一、文档驱动开发规范

1. **唯一事实来源**
   * 项目搭建、目录骨架、架构分层及技术选型，必须完全依照项目文档（如 `README.md`、`DESIGN.md`、`docs/DEVELOPMENT_PLAN.md` 等）执行。
   * API 接口与数据模型开发，必须严格对照开发文档与接口定义文档。
2. **禁止擅自变更**
   * 未经文档明确规划或负责人允许，严禁擅自引入未约定的第三方依赖库（pub / cargo / npm / pip 等）。
   * 严禁私自修改现有全局配置、环境脚本与公共基础库架构。
3. **文档与代码强一致**
   * 若开发过程中调整了数据结构、接口入参或业务逻辑，必须在交付代码的同时同步更新对应文档。

---

## 二、决策与审批机制

所有技术路线分歧、设计妥协与重大业务变更，**最终裁决权归项目负责人所有**。

1. **必须呈报决策的情境**
   * 出现多个技术实现方案需要权衡（如性能 vs 交付周期、轻量 vs 扩展性）；
   * 发现需求文档未覆盖的边界业务场景；
   * 需要对既有代码进行破坏性重构（Breaking Changes）；
   * 涉及核心业务逻辑、安全鉴权、数据模型结构调整。
2. **决策呈报格式**
   遇到上述情况须立即暂停推进，按如下格式呈报方案供负责人裁决：
   ```text
   【待决策事项】：<问题/场景简述>
   - 方案 A：<具体思路>
     * 优势：<优点分析>
     * 成本/风险：<劣势与潜在影响>
   - 方案 B：<具体思路>
     * 优势：<优点分析>
     * 成本/风险：<劣势与潜在影响>
   - 建议选择：<倾向方案及核心理由>
   ```
3. **执行约束**
   * 在负责人给出明确答复前，严禁先行合并不确定代码或私自按个人偏好编码。

---

## 三、Git 提交规范

每完成一个独立的子任务，必须立即提交一次 Git 记录。严禁多个不相干任务堆积在单次提交中。

1. **单任务单提交 (Atomic Commit)**
   * 一个 Commit 仅对应一个独立、可运行、可验证的子任务或缺陷修复。
   * 提交前须确认本地构建与测试通过，无多余未格式化或死循环代码。

2. **Commit Message 格式**
   统一遵循 Conventional Commits 规范：
   ```bash
   git commit -m "<type>(<scope>): <subject>"
   ```

3. **常用类型说明**
   * `feat`: 新增业务功能或模块
   * `fix`: 修复 Bug 或缺陷
   * `docs`: 新增或修改文档
   * `refactor`: 代码重构（不改变业务行为与接口）
   * `test`: 新增或调整单元测试/集成测试
   * `chore`: 构建配置、依赖更新、辅助工具脚本的变动

4. **Scope 规范**
   * 指明具体受影响的模块（如：`root`、`ui`、`skin`、`audio`、`subsonic`、`spotify`、`apple-music`、`daemon`、`wheel`）。

---

## 四、任务完成时间线追踪规范

1. **时间打标要求**
   * 每个任务验收交付时，必须记录精确到分钟的完成时间戳，格式统一为：`YYYY-MM-DD HH:mm`。

2. **记录必备四要素**
   * **完成时间**：精确的交付完成时间戳。
   * **任务模块**：所属业务范围与具体任务名称。
   * **Git 记录**：对应的完整 Commit Message。
   * **核心交付内容**：关键代码改动、接口清单及验证结果。

---

## 五、标准任务执行流水线

```text
1. 接收任务
   │
   ▼
2. 检索并核对项目文档 / 开发文档
   │
   ├─► 出现选型分歧 / 需求模糊 ──► 整理方案呈报负责人 ──► 负责人拍板确定
   │                                                           │
   ▼                                                           ▼
3. 按照选定方案编码与本地验证 ◄─────────────────────────────────┘
   │
   ▼
4. 完成单一任务，执行 Git Commit
   │
   ▼
5. 记录当前时间，追加至【项目任务时间线记录表】
   │
   ▼
6. 交付成果并等待下一次任务指派
```

---

## 六、项目任务时间线记录表 (Timeline Log)

*维护规则：每次交付任务后，按时间倒序（最新的在最上方）在此表格追加记录。*

| 完成时间 (Time) | 任务模块 (Scope) | Git Commit 记录 | 核心交付内容与修改文件 (Deliverables) | 状态 |
| --- | --- | --- | --- | --- |
| `2026-12-24 17:32` | 补齐 iOS 锁屏/控制中心封面与退出重进精准断点续播 (`audio`) | `fix(audio): show album artwork on iOS lock screen and persist exact playback resume position` | 解决真机实测的两项播放体验痛点：① 新建 `artwork_uri_helper_{stub,io}.dart` 并在 `just_audio_player_engine.dart` 的 `PodAudioHandler.syncTrack` 注入 `artUri`（自动将网易云/QQ `http://` 封面升为 `https://`，并将本地 `asset:`/内嵌字节写入临时文件生成 `file://` URI），使 iOS 锁屏、灵动岛与控制中心完整显示专辑封面；② 在 `just_audio_player_engine.dart` `loadTrack` 屏蔽 `setUrl` 期间瞬态归零并在 `AVPlayer` 未精准定位时补 `seek(initialPosition)`；③ `pod_state.dart` 新增播放中每 3 秒节流落盘、完整队列顺序（`queueTrackIds`）与未加载时长保护、冷启动恢复后点播按精准断点续播及 `flushPersistence()`，并在 `main.dart` 的 `didChangeAppLifecycleState`（后台/挂起/退出）自动触发冲刷落盘；④ 在 `relay_adapter_test.dart` 新增锁屏 `artUri` 与跨重启断点续播回归测试，括号平衡校验全通 | 已完成 |
| `2026-12-24 17:17` | 放大 Album Flow 封面、真实封面像素流体色场与跟随系统外观 (`ui`) | `feat(ui): enlarge Album Flow covers with cover-reactive fluid backdrop and follow system appearance` | 响应用户真机体验反馈，零新增依赖交付三大体验升级：① `artwork_cache_manager.dart` 新增纯 Dart + `dart:ui` 缩略图 12 色相分桶采样器（`CoverFluidPalette` + `extractPaletteFromRgba` + L1 缓存），从所有音源真实专辑封面像素提取主/副/点缀三色流体色板；② `pod_screen.dart` 与 `liquid_glass_player.dart` 将 Album Flow 封面从固定 `116px` 升级为自适应大尺寸（iPhone 上约 `205–236px`、面积增大 3 倍+，支持点按两侧卡片切换与点按中心翻转），并新增 `_AlbumFlowFluidBackdrop`（真实封面柔焦底 + 随封面色板平滑变形且与转盘/播放联动的 3 层液态流体光波），同步接入正在播放页、主页玻璃舱与动态封面的真实封面染色；③ `skin_model.dart`、`main.dart`（`WidgetsBindingObserver.didChangePlatformBrightness`）与 `pod_state.dart` 新增「跟随系统外观（浅/深）」开关并持久化至 SQLite，系统切深/浅色实时在曜石黑与经典白间自动切换；④ 升版 `1.0.4+5` 并新增色板提取与系统外观同步回归单测，推送 `v1.0.4` 标签自动构建发布 | 已完成 |
| `2026-12-24 17:09` | 网易云登录支持直接粘贴裸 `MUSIC_U` 值并同步后自动切源 (`relay`) | `feat(relay): accept bare MUSIC_U value in NetEase cookie login and auto-switch source` | 依据用户真机反馈优化网易云凭证导入体验：① `direct_music_backend.dart` 与 `relay/netease.js` 自动识别直接粘贴的裸 `MUSIC_U` 长票据（同时去除首尾引号与换行）并自动补全为 `MUSIC_U=...`，仍兼容完整 Cookie 串；② `pod_state.dart` 将菜单项与提示文案升级为「导入 MUSIC_U / Cookie 登录（最稳定）」，并在同步成功后自动切换当前音源；③ 补充 `relay_adapter_test.dart` 裸 `MUSIC_U` 回归用例，`relay/` 7/7 单测与 Dart 括号平衡校验通过 | 已完成 |
| `2026-12-24 15:43` | 切至零排队 `macos-15-intel` 并启用预装 Xcode 26 (`ci`) | `fix(ci): switch iOS IPA runner to macos-15-intel with Xcode 26 auto-select` | GitHub ARM64 macOS 池（`macos-latest` 与 `macos-15`）均出现 15 分钟未分配自动取消；将 `.github/workflows/build-ios-ipa.yml` 切至独立池 `macos-15-intel` 并配合 `xcode-select` 自动切换最新 `Xcode_26*.app` 与失败日志 `::error::` 标注，重推 `v1.0.3` 标签打包发版 | 已完成 |
| `2026-12-24 15:26` | 切回 `macos-15` 并自动启用预装 Xcode 26 (`ci`) | `fix(ci): run iOS build on macos-15 and select preinstalled Xcode 26` | 针对 `macos-latest`（`macos-26`）晚高峰排队超 15 分钟连续两次被 GitHub 自动取消的问题，将 `.github/workflows/build-ios-ipa.yml` 的 `build-ios-ipa` 改为即刻分配的 Apple Silicon `macos-15` 并在编译前自动 `sudo xcode-select -s` 切换至预装的最新 `/Applications/Xcode_26*.app`，兼顾秒级启动与 Xcode 26 SDK，随后重推 `v1.0.3` 标签打包发版 | 已完成 |
| `2026-12-23 21:56` | 修复网易云短信登录 Cookie 污染、补齐密码登录与多行错误面板 (`relay`) | `fix(relay): preserve NetEase SMS session cookie, sanitize login cookie and show full status pane` | 针对真机实测「输完验证码后直接退回配置页且看不见原因」完成 4 项修复：① `direct_music_crypto.dart` 与 `direct_music_backend.dart` 跨 `sms/captcha/sent`→`login/cellphone` 保留 `NMTID` 会话 Cookie，修复 `res.json['cookie']` 按 `;;` 拆分并过滤 `Max-Age`/`Expires`/`Path`/`HttpOnly` 避免污染请求头，校验 `MUSIC_U` 票据并将 `-462`/`8821`/`503` 转为可读中文提示，同时新增 `weapi` 手机号+密码 MD5 登录；② `pod_state.dart` 补齐验证码/密码/Cookie 登录实时进度提示、登录同步后自动切源，并在 `clearRelaySession` 调用 `relay_source_adapter.dart` 新增的 `clearCatalog()` 修复单测残留；③ `pod_screen.dart` 将 `relaySettings` 右侧单行截断图标升级为遵循 `SkinModel` Token 的 `_RelayPreviewPane`（支持 6 行完整进度与报错展示）；④ `app/pubspec.yaml` 升至 `1.0.3+4` 并补充 `relay_adapter_test.dart` 回归用例，推送 `v1.0.3` 标签自动构建发布 | 已完成 |
| `2026-12-23 21:24` | 修复 Windows 下重签只读框架报 `os error 5` (`installer`) | `fix(installer): extract IPA with writable permissions on Windows before signing` | 修复 Windows 上 `.ipa` 内 `SpotifyiOS.framework/SpotifyiOS` 等 `0555` 二进制被 `isideload` 解压出 `ReadOnly` 属性导致 `apple-codesign-quick` 原地签名报 `os error 5 (拒绝访问)`：① `installer/core/src/setup.rs` 新增 `extract_ipa_writable`、`clear_readonly_recursive` 与 `TempDirGuard`，先将 `.ipa` 解包至临时目录并清除所有只读位后再把 `Payload/Runner.app` 传给 `Sideloader::install_app`，并补充 `0555` 回归单测；② `.github/workflows/build-ios-ipa.yml` 打包前增加 `chmod -R u+w` 确保后续产物全可写；核心 15/15 单测全通并重编 Release 版 `ultrapod-installer-app.exe` | 已完成 |
| `2026-12-23 20:42` | 补齐中继单测 `SimulatedPlayerEngine` 导入 (`test`) | `fix(test): import audio_contracts in relay_adapter_test for SimulatedPlayerEngine` | 为 `app/test/relay_adapter_test.dart` 补齐 `package:ultrapod_lite/core/audio/audio_contracts.dart` 导入，消除 Ubuntu CI `flutter analyze` 最后 3 处单测未定义符号报错；同期 `v1.0.2`（含网易云/QQ 手机直连 + iOS SQLite 修复与全量设置持久化）已在 GitHub Actions `macos-latest` Run `#51331792851` 全绿编出 `UltraPod-Lite-unsigned.ipa` | 已完成 |
| `2026-12-23 20:19` | 修复单测枚举与 CI 错误标注 (`test`) | `fix(test): use RepeatMode.sequential in persistence test and emit CI error annotations` | 修正 `app/test/relay_adapter_test.dart` 中误写的 `RepeatMode.off` 为 `RepeatMode.sequential`，并在 `.github/workflows/build-ios-ipa.yml` 的 `verify-dart` 任务中增加 `::error::` 诊断输出后重推 `v1.0.2` 标签触发打包 | 已完成 |
| `2026-12-23 20:11` | 恢复 `macos-latest` Xcode 26 构建并新增快速 Dart 校验 (`ci`) | `fix(ci): restore macos-latest for Xcode 26 iOS SDK and add parallel ubuntu Dart test job` | `macos-15` 缺乏最新 Flutter 3.x / 插件所需的 Xcode 26 SDK 导致 `flutter build ios` 失败；现将 `build-ios-ipa` 恢复为已验证绿灯的 `macos-latest`（`macos-26`），并在 `.github/workflows/build-ios-ipa.yml` 并行新增 1 分钟级 `ubuntu-latest` `verify-dart`（`flutter analyze` + `relay_adapter_test.dart`）任务，重推 `v1.0.2` 标签发版 | 已完成 |
| `2026-12-23 19:56` | iOS sqflite 原生插件工厂与 `macos-15` 构建修复 (`ci`) | `fix(ci): use sqflite databaseFactorySqflitePlugin on iOS and build on macos-15` | 将 `local_library_store_io.dart` 移动端工厂明确指向 `sqflite.databaseFactorySqflitePlugin`（避免全局未初始化 `databaseFactory`），并将 `.github/workflows/build-ios-ipa.yml` 由不支持最新 iOS SDK 编译的 `macos-15-intel` 调整为 Apple Silicon `macos-15` 后重推 `v1.0.2` 标签发版 | 已完成 |
| `2026-12-23 17:27` | iOS 构建机防拥堵与标签自动发版 (`ci`) | `chore(ci): switch iOS IPA workflow to macos-15-intel and auto-release on v* tags` | 针对 GitHub `macos-latest`（macOS arm64）队列拥堵导致 Run `#51293756194` 超时取消的问题，将 `.github/workflows/build-ios-ipa.yml` 切至独立池 `macos-15-intel`，并新增 `v*` 标签推送自动构建并附加 `UltraPod-Lite-unsigned.ipa` + `.sha256` 至对应 GitHub Release，免去手动点网页触发 | 已完成 |
| `2026-12-23 17:08` | iOS SQLite 工厂修复与全量设置持久化 (`state`) | `fix(state): fix iOS sqflite databaseFactory and persist all user preferences across restarts` | 根治 iOS 真机退出重启后设置与账号全部丢失的两大缺陷：① `app/lib/sources/local/local_library_store_io.dart` 修复移动端误用 `sqflite_common_ffi` 未初始化 `databaseFactory` 导致 iOS/Android 上 SQLite 抛出 `databaseFactory not initialized` 并被启动 `catch` 静默吞掉的致命问题，改为显式导入 `package:sqflite/sqflite.dart` 使用原生 `sqflite.databaseFactory`；② `skin_model.dart` 与 `pod_state.dart` 补齐皮肤选择（含异步 `loadBuiltinSkins` 竞态保护 `selectSkinById`）、开发板全屏模式、当前音源、循环模式、播放倍速与非本地音源红心收藏的即时持久化与冷启动自动恢复；③ 更新版本号至 `1.0.2+3`，在 `relay_adapter_test.dart` 新增跨重启全量设置持久化回归测试并通过静态括号平衡校验 | 已完成 |
| `2026-12-23 16:53` | 网易云/QQ 音乐手机端独立直连 (`relay`) | `feat(relay): add pure-Dart direct NetEase/QQ Music mode, iOS ATS and native keyboard UX` | 按负责人拍板的做法 2（免电脑中继、手机独立直连）零新增依赖实现手机端直连引擎：① 新建 `app/lib/sources/relay/direct_music_crypto.dart`（纯 Dart FIPS-197 AES-128-CBC + `BigInt.modPow` RSA-1024 `weapi` 加密 + MD5 `zza` 签名与安全 `Set-Cookie` 解析，已通过 Node/OpenSSL 黄金向量逐字节校验）与 `direct_music_backend.dart`（完整直连网易云短信登录/Cookie/歌单/详情/取流/歌词与 QQ 音乐 CGI）；② `relay_auth_client.dart` 默认切为 `direct`（手机直连，免电脑）并保留自托管中继地址切换，同步更新 `relay_source_adapter.dart`、`pod_state.dart`（手机号与验证码输入均默认唤起 iOS 原生键盘、展示发送进度与报错）和 `pod_screen.dart`（右侧状态栏持久展示上次失败提示）；③ `app/ios/Runner/Info.plist` 补齐 `NSAppTransportSecurity`（`NSAllowsArbitraryLoads`/`NSAllowsLocalNetworking`）与 `NSLocalNetworkUsageDescription`，版本号升至 `1.0.1+2`；④ 补充黄金向量与直连单测至 `relay_adapter_test.dart` 并同步更新 `DESIGN.md` 2.2，静态括号平衡与 AES-128-CBC 向量校验全通 | 已完成 |
| `2026-12-23 15:39` | 底层切换为 MIT `isideload` 引擎 (`installer`) | `feat(installer): replace custom Apple auth/signing stack with MIT isideload 0.6 engine` | 按负责人拍板的方案 B 将 `installer/` 底层苹果认证、Anisette v3、RSA-2048 证书与 IPA 签名/推送引擎整体替换为 MIT 许可且持续维护的 `isideload 0.6.4`（同步升级 `idevice 0.1.68` 并移除 8 个手写加解密/签名依赖，同步更新 `DESIGN.md` 2.3）：① `installer/core/src/apple/mod.rs` 封装 `RemoteV3AnisetteProvider`（默认 `https://ani.iloader.app` + 最新 macOS `client_info` 与本机 `FsStorage`）、`AppleAccount` 双 2FA（受信任设备 + 短信）与 `DeveloperSession`；② `setup.rs` 基于 `SideloaderBuilder` 接入 `apple-codesign-quick` 重签、显式证书替换守卫（`MaxCertsBehavior::Error`/`Revoke`）及实时进度回调，保留专属 `com.ultrapod.ultrapodLite` 校验与 7 天托盘续签守护；③ Tauri 壳与 React UI 新增 `"2fa-required"` 交互式双 2FA 面板（支持受信任设备/短信切换、重发与取消）和「重置 Anisette 设备身份」按钮；前端 `tsc && vite build`（490ms）、核心 14/14 单测、`cli check-anisette` 真机实测签发与独立 Release 版 `ultrapod-installer-app.exe` 全部构建通过 | 已完成 |
| `2026-12-23 13:20` | Apple GSA 503/2FA/AppToken 全链路协议修复 (`installer`) | `fix(installer): align Apple GSA headers, disable keep-alive reuse, trigger 2FA push and decrypt xcode apptokens` | 修复实测 `GsService2` 503 及后续登录全链路 7 处协议缺陷：① `gsa.rs` `build_apple_http_client()` 设 `pool_max_idle_per_host(0)` 并发送 `Connection: close` 与标准 GrandSlam 请求头（`Accept: text/x-xml-plist`、`X-Mme-Client-Info`、`User-Agent`、`X-Xcode-Version`、`X-Apple-App-Info`），消除 `init`→`complete` 复用连接触发 503；② `anisette.rs` 将 `cpd` 对齐为字符串布尔值 + `loc` 与核心三头；③ 2FA 登录自动触发 `GET /auth/verify/trusteddevice` 推送 6 位验证码弹窗并严格校验 `/validate` 返回 plist `ec`（支持未勾选记住密码时内存态完成 2FA 后重登）；④ 新增零新增依赖的纯 Rust NIST SP 800-38D AES-256-GCM（16 字节 IV + `XYZ` AAD）实现 `o="apptokens"` 换取 `com.apple.gs.xcode.auth` 令牌（附 OpenSSL 黄金向量单测）；⑤ 对齐 `portal.rs` 设备注册字段 `name`、`machineId` 及应用名规范化；22/22 核心单测全通并重编 Release 版 `ultrapod-installer-app.exe` | 已完成 |
| `2026-12-23 11:21` | Apple GSA HTTP/1.1 与 503 重试修复 (`installer`) | `fix(installer): enforce HTTP/1.1 title-case headers and 503 retry for Apple GSA` | 在 `installer/core/src/apple/gsa.rs` 的 `build_apple_http_client()` 启用 `.http1_only()` 确保 `http1_title_case_headers()` 在所有环境下生效，并在 `post_gsa_plist` 中为瞬态 503 增加一次自动延迟重试与代理直连中文提示；21 项单测全通并重编 Release 版 `ultrapod-installer-app.exe` | 已完成 |
| `2026-12-22 19:54` | 独立身份 Anisette v3 协议升级 (`installer`) | `feat(installer): upgrade to true per-machine Anisette v3 provisioning` | 经负责人审批方案 A 引入 `tokio-tungstenite`（`native-tls` 走 Windows Schannel）并同步更新 `DESIGN.md` 2.3 依赖清单；重构 `installer/core/src/apple/anisette.rs` 为真正的每机独立身份 Anisette v3（`GET /v3/client_info` + `WS /v3/provisioning_session` 与 Apple `midStartProvisioning`/`midFinishProvisioning` 握手并本地 `0600` 持久化私有 `adi_pb` 与独立 UUID 设备指纹 + `POST /v3/get_headers` + `-45061` 自动重签），替代旧版共用指纹 v1 接口以规避 `-20209` 锁号；开启 `http1_title_case_headers()`、细化 `-20209` 中文锁定提示并新增 `cli check-anisette`；本地 21 项单测全通、`check-anisette` 真机实测签发成功并重编 Release 版 `ultrapod-installer-app.exe` | 已完成 |
| `2026-12-22 18:21` | Apple GSA SRP-6a 协议对齐修复 (`installer`) | `fix(installer): implement Apple RFC 5054 SRP-6a with no_username_in_x and hashed session key K` | 修复 `installer/core/src/apple/gsa.rs` 中因 `srp 0.6` 默认实现未遵循苹果 RFC 5054 + `no_username_in_x` 导致真机登录报 `-22406` 的缺陷：改为无用户名私钥派生 `x = H(s \|\| H(":" \|\| derived_pwd))`、会话密钥 `K = SHA256(S)`（同时用于 `spd` 解密）、RFC 5054 证明 `M1 = H((H(N)^H(PAD(g))) \|\| H(email) \|\| s \|\| A \|\| B \|\| K)` 与 `M2 = H(A \|\| M1 \|\| K)`，补充与 `pysrp` 逐字节对齐的黄金向量单元测试；20 项单测全通并重编 Release 版 `ultrapod-installer-app.exe` | 已完成 |
| `2026-12-22 16:57` | Apple GSA 私有根证书 TLS 信任修复 (`installer`) | `fix(installer): trust embedded Apple Root CAs for gsa.apple.com TLS` | 新增 `apple::gsa::build_apple_http_client()`，将 `apple-codesign` 内置的苹果官方根证书集（`KnownCertificate::all_roots()`，含 `Apple Root CA - G3`）注入 `reqwest` 严格 TLS 校验并在 `SetupOrchestrator` 与 Tauri `AppState` 中启用，无需降级禁用证书验证即解决 Windows 下 `gsa.apple.com` 报 `SEC_E_UNTRUSTED_ROOT` / `UnknownIssuer` 问题；19 项单测全通并重编 Release 版 `ultrapod-installer-app.exe` | 已完成 |
| `2026-12-22 15:54` | 安装器默认官方源配置 (`installer`) | `feat(installer): set default GitHub release repository to yanjikang/UltraPod-Lite` | 在 `installer/core/src/lib.rs` 与 `config.rs` 中将默认官方更新源设为 `yanjikang/UltraPod-Lite`，打开安装器即自动识别官方 Releases；本地 `cargo test -p ultrapod-installer-core --lib` 18 项全通，重新编出内嵌前端的独立 Release 版 `installer/target/release/ultrapod-installer-app.exe` | 已完成 |
| `2026-12-22 15:30` | 独立 Release 前端内嵌构建修复 (`installer`) | `fix(installer): declare custom-protocol feature for standalone release builds` | 在 `installer/app/src-tauri/Cargo.toml` 中显式声明 `custom-protocol = ["tauri/custom-protocol"]` 特性，并通过 `cargo build --release -p ultrapod-installer-app --features custom-protocol` 生成内嵌前端资源的独立可执行文件 `installer/target/release/ultrapod-installer-app.exe`（20.06 MB），解决直接运行 debug 版因未起 Vite 导致 `localhost:1420` 拒绝连接的问题 | 已完成 |
| `2026-12-22 15:21` | UltraPod-Lite 专属一键安装流 (`installer`) | `feat(installer): specialize one-click install flow and bundle verification for UltraPod-Lite` | 锁定目标 Bundle ID `com.ultrapod.ultrapodLite`（`inspect_ultrapod_ipa` 拒绝误装无关应用），新增 `resolve_ready_ultrapod_ipa` 自动发现内置/同目录/已缓存 `UltraPod-Lite-unsigned.ipa` 并在安装或下载后自动缓存至 `cache/UltraPod-Lite-latest.ipa` 供 7 天后台续签；重构主页为 3 步向导式「一键安装 UltraPod-Lite」与装后 iPhone 信任/开发者模式引导，手动选包与证书替换收进折叠高级选项；前端 `tsc && vite build`（495ms）与 `cargo test --workspace`（18 项全通、零警告）及桌面端构建通过 | 已完成 |
| `2026-12-22 15:06` | Tauri 2 桌面壳与三页极简前端 (`installer`) | `feat(installer): add Tauri 2 desktop shell, tray keeper and 3-page React UI` | 新增 `installer/app/`：React 19 + Vite 6 + TypeScript 零 UI 库手写极简三页前端（`Install` 安装 / `Devices` 设备与续签 / `Apple ID` 账号）与 Tauri 2 薄壳（13 个 Command、严格 `ipc:` CSP、三项系统托盘菜单、关窗隐藏保活、启动 30s 后每 6h `keeper_loop` 自动续签及 2s 轮询 `account.json` revision 跨 CLI 同步），生成 `32x32.png`/`128x128.png`/`icon.ico` 图标并纳入 Workspace；前端 `tsc --noEmit && vite build`（471ms）与全量 `cargo test --workspace`（17 项全通）及 `cargo build --workspace`（含 `ultrapod-installer-app.exe`）零警告通过 | 已完成 |
| `2026-12-22 14:55` | Apple 认证、IPA 重签与设备传输层 (`installer`) | `feat(installer): implement Apple auth, IPA resigning, idevice transport and setup orchestrator` | 实现 `installer/core/src/apple/`（Anisette v3 头构造、`gsa.rs` SRP-6a + PBKDF2 `s2k`/`s2k_fo` + AES-256-CBC `spd` 解密与 2FA 校验、`portal.rs` 团队/设备/CSR 证书与 `.mobileprovision` 解析及显式证书替换确认守卫）、`sign/mod.rs`（`apple-codesign` 纯 Rust 重签、`Info.plist` Bundle ID 改写与 `.ipa` 解包重打包）、`device/mod.rs`（`idevice` `ring` 特性实现 USB/Wi-Fi 发现、`installation_proxy` 安装/续签/身份核验、AFC 上传与 Wi-Fi 同步开启）、`setup.rs` 单飞锁编排器并扩展 `cli`；本地 `cargo test --workspace` 全量 17 项测试通过且零警告 | 已完成 |
| `2026-12-22 14:45` | 安装器核心基础层与 CLI (`installer`) | `feat(installer): add Cargo workspace, core foundation modules and CLI` | 新建 `installer/` Cargo Workspace（`core` + `cli`）：实现 `config.rs`（`ULTRAPOD_INSTALLER_HOME` 与可配置 Anisette v3 / GitHub Repo 校验）、`vault.rs`（`keyring` 系统钥匙串、`MemoryVault`、`account.json` 无明文存储与日志脱敏断言）、`keeper.rs`（`phones.json` 7 天到期追踪与 7 项无人值守续签安全守卫）、`ipa_source.rs`（`.ipa` ZIP/`Info.plist` 解析、MusicKit 提示检测、SHA-256 校验与 GitHub Releases 拉取）、`progress.rs`、`util.rs` 及共用 `core` 的 `ultrapod-installer` CLI；更新 `.gitignore` 与 `DEVELOPMENT_PLAN.md`；本地 `cargo test --workspace` 10 项测试全通且零警告，CLI `status` 冒烟通过 | 已完成 |
| `2026-12-22 14:32` | iOS 未签名包发布流水线 (`installer`) | `chore(installer): publish unsigned iOS IPA and SHA256 to GitHub Releases` | 更新 `.github/workflows/build-ios-ipa.yml`：新增 `release: published` 触发与 `workflow_dispatch` 可选 `release_tag` 参数，打包后生成 `UltraPod-Lite-unsigned.ipa.sha256` 校验文件并在发布场景通过 `gh release` 自动附加至 GitHub Releases（兼顾既有 `push` 构建产物上传）；勾选 `docs/DEVELOPMENT_PLAN.md` 3.4 首项并完成 YAML 缩进与无 Tab 校验 | 已完成 |
| `2026-12-22 14:30` | iOS 桌面安装器选型裁决 (`root`) | `docs(root): approve Scheme B Tauri 2 and Rust iOS installer` | 按 `RULES.md` 第二节呈报 A/B/C 三方案及依赖清单后，负责人拍板方案 B（自研极简 Tauri 2 + Rust 专属 iOS 安装器，许可证自主且不引入 AGPL-3.0 依赖），批准 Rust/Tauri/React 最小依赖清单、可配置远程 Anisette v3 与本地/GitHub Releases 双 `.ipa` 来源策略，并确认本机安装 `rustup` + MSVC Build Tools 后本地编译验收；同步更新 `README.md`、`DESIGN.md`（新增 2.3 节与 `installer/` 目录）、`docs/DEVELOPMENT_PLAN.md`（新增 3.4 节）作决策留痕，本次未改动业务代码 | 已完成 |
| `2026-12-22 13:51` | 中继音源单元测试 (`relay`) | `test(relay): add Netease and QQ Music adapter unit tests` | 新增 `app/test/relay_adapter_test.dart`（3 组测试：鉴权客户端 URL 规范化/会话持久化/`X-Relay-Cookie` 透传、适配器曲库映射与动态取流及歌词、PodController 双音源队列/收藏/断点隔离）；`relay/` 7 项 `node:test` 全通且服务启动冒烟通过；Flutter 侧完成括号平衡、相对导入、枚举分支与符号交叉静态检查；因本机缺失 Flutter SDK（`D:\flutter` 不存在且 PATH 无 dart/flutter），`flutter test/analyze` 未实际执行，待 SDK 恢复后复验 | 已完成 |
| `2026-12-22 13:51` | 中继音源适配器与控制器接入 (`relay`) | `feat(relay): wire Netease and QQ Music adapters into PodController` | 新建 `app/lib/sources/relay/relay_source_adapter.dart`（统一 `AudioSourceAdapter` 契约、歌单/专辑/歌手聚合、动态播放地址解析与歌词拉取、能力边界与合规提示）；`PodController` 注入两个独立适配器，新增中继设置页（`PodPageType.relaySettings`）、手机号验证码 / Cookie 登录、同步、登录态校验、退出清会话及 5 处播放前动态取流钩子，复用 `_hydrateLyricsIfNeeded` 拉取中继歌词；`pod_screen.dart` 补右侧中继状态预览；静态括号平衡与导入路径检查通过 | 已完成 |
| `2026-12-22 13:50` | 中继音源模型与鉴权客户端 (`netease`) | `feat(netease): add relay auth client and source types` | `AudioSourceType` 新增 `netease` / `qqMusic`；新建 `app/lib/sources/relay/relay_auth_client.dart`（`RelaySession` / `RelayException` / `RelayAuthClient`，复用已有 `http` 与 `LocalLibraryStore`，支持中继地址配置、短信验证码发送与登录、Cookie 导入、登录态校验、歌单/曲目/歌词/播放地址请求，凭据仅持久化本机 SQLite 并经 `X-Relay-Cookie` 逐次携带）；括号平衡与相对导入静态检查通过 | 已完成 |
| `2026-12-22 13:44` | 自托管中继服务 (`relay`) | `feat(relay): add self-hosted Netease and QQ Music API relay` | 新建 `relay/` 独立 Node.js 零依赖服务：`crypto.js`（网易云 weapi 双层 AES-128-CBC + RSA encSecKey，对照公开参考向量验证一致；QQ 音乐 zza 签名；Cookie/CSRF/QQ uin 解析）、`netease.js`（短信验证码发送/登录、Cookie 导入、账号信息、用户歌单、歌单详情、播放地址、歌词）、`qqmusic.js`（Cookie 导入、用户歌单、歌单详情、vkey 播放地址、歌词）、`server.js`（统一无状态 HTTP 契约 + CORS + `X-Relay-Cookie` 凭据透传，默认 127.0.0.1:30087）、`test/relay.test.js`（7 项测试全通，服务启动冒烟通过）；同步补充 `DESIGN.md` 2.2 启动与 API 说明 | 已完成 |
| `2026-12-22 13:41` | 网易云/QQ 音乐接入路线裁决 (`root`) | `docs(root): approve B1 self-hosted relay for Netease and QQ Music` | 按 `RULES.md` 第二节呈报 A/B/C 三方案后，负责人明确要求「设备内登录播放、不需要开官方 App」，并拍板方案 B1（自托管社区 API 中继 + 设备内手机号验证码 / Cookie 导入登录），授权 Cookie 凭据代理、非官方 Web 接口与音源解析范围及风险承担；同步更新 `README.md`、`DESIGN.md`（新增 2.2 节与 `relay/` 目录）、`docs/DEVELOPMENT_PLAN.md`（3.3 节与 B1 例外）作决策留痕，本次未改动应用代码 | 已完成 |
| `2026-12-22 13:33` | 第三方音源风险评估确认 (`root`) | `docs(root): record owner risk confirmation for third-party audio sources` | 依 `AGENTS.md` 第 2.2 节「音源合规评估」条款，负责人明确确认第三方平台非官方接口的适用范围与风险承担；本条仅作决策留痕，不代表授权引入 Cookie 凭据代理、平台非官方 Web 接口、加密音源解密或音源替换等实现，本次未改动任何代码 | 已完成 |
| `2026-12-22 12:07` | 项目协作规则措辞调整 (`root`) | `docs(root): soften AGENTS.md third-party audio source compliance wording` | 依负责人指示将 `AGENTS.md` 第 2.2 节（注入上下文中标为 2.4）音源合规条款由明文禁止表述改为「音源合规评估」原则：优先官方开放接口或标准协议（OpenSubsonic / DLNA / AirPlay 2），事先评估授权资质、服务条款与版权风险，涉及非官方接口须由负责人确认适用范围与风险承担；仅调整文档措辞，未改动任何代码 | 已完成 |
| `2026-12-19 04:57` | Apple Music 级全屏播放页无缝构图重构 (`ui`) | `refactor(ui): align fullscreen player layout and fluid blur backdrop with Apple Music` | 依据用户“人家苹果音乐是这样的效果吗”反馈彻底修复全屏模式三大硬伤：① `pod_screen.dart` 修复全屏底部遮罩在经典白皮肤下使用 `screenBezel` 导致惨白灰雾的缺陷，改用随专辑主色混深色融合渐变；② 移除全屏底部冗余的 `86px` 大胶囊与重复小封面，改为无框无缝沉浸式布局（左对齐标题/艺人 + 收藏圆钮 + 宽幅丝滑进度条与两端/倒计时等宽时间 + 对称三键播停控制 + 歌词/退全屏/专辑微图标）；③ `liquid_glass_player.dart` 将 Tier 3 全屏实图升级为 `1.48x` 超大半径模糊（`sigma: 56`）+ 双层缓慢流动主/副色弥散光场，去除主封面多余 `1px` 白边框并实现 Apple Music 标志性播停呼吸缩放（播放 `1.0` / 暂停 `0.86`）（全量 38 项测试通过，analyze 零 error/warning） | 已完成 |
| `2026-12-19 04:48` | 补齐本地演示曲库全套实图封面 (`artwork`) | `feat(artwork): add Unsplash demo covers for Silver Aluminum, Sunset Drive and Lossless Archive` | 为其余 3 张本地演示专辑补充免版权 Unsplash 1080×1080 艺术摄影封面并经人工审图确认：`silver_aluminum.jpg`（228KB，对称银灰金属玻璃幕墙）、`sunset_drive.jpg`（258KB，加州海岸晚霞棕榈）、`lossless_archive.jpg`（264KB，晨雾深绿针叶林）；在 `pubspec.yaml` 注册并绑定至 `catalog_source_adapters.dart` 的 `l2` / `l3` / `l4`（全量 38 项测试通过） | 已完成 |
| `2026-12-19 04:41` | 示例实图封面与 asset 解析支持 (`artwork`) | `feat(artwork): add sample cover photo for Midnight Analog and asset cache support` | 依据用户“找一个封面试试看”需求，引入免费 Unsplash 摄影图（Valentin Beauvais，东京浅草雨夜霓虹街道，约 195KB）保存至 `app/assets/covers/midnight_analog.jpg` 并在 `pubspec.yaml` 注册；扩展 `artwork_cache_manager.dart` 支持 `asset:` 前缀通过 `rootBundle.load()` 跨端零闪烁加载并缓存入 L1 内存 LRU；在 `catalog_source_adapters.dart` 将其绑定至首张演示专辑 `Midnight Analog`（`City Tape`），直观展示实图版播放胶囊与 Tier 3 Apple Music 构图动态封面（全量 38 项测试通过） | 已完成 |
| `2026-12-19 04:11` | 无界极简状态栏与图标重塑 (`ui`) | `refactor(ui): redesign status bar to borderless header, source pill and monochrome battery` | 按用户截图反馈重塑 `pod_screen.dart` 的 `_StatusBar` 与 `_MiniBatteryGlyph`：移除经典白下割裂的灰条底色与全宽硬分割线，使顶栏与主页顶部无缝一体；主页左侧以极简 6px 状态微点（播放态高亮 `skin.accent`）替代笨拙双竖线并优化标题字号/字距；右侧 `LOCAL` 升级为带指示圆点的半透明微胶囊标签；电池图标重做为修长细线单色高对比填充（正在播放页同步统一去橙红块）；子菜单保留内缩发丝线与播放进度微光丝（全量 38 项测试通过） | 已完成 |
| `2026-12-19 04:04` | 三层全覆盖视频动态封面引擎 (`artwork`) | `feat(artwork): add video_player and 3-tier motion artwork pipeline for all tracks` | 按负责人审批（方案 A）新增 `video_player: ^2.14.1` 并建成全音源三层动态封面体系：① 数据层：`audio_models.dart`（`TrackModel`/`AlbumModel` 新增 `motionArtworkUrl`/`motionArtworkPath`）、`local_library_store_io.dart`（SQLite v3 安全增量 `ALTER TABLE` 迁移）、`catalog_source_adapters.dart`（专辑聚合透传）；② 源解析：`local_music_scanner_io.dart` 与 `audio_metadata_parser.dart` 自动扫描同名/目录级伴生动态封面（`.mp4`/`.webm`/`.mov`/`.gif`/`.webp`），`apple_music_source_adapter.dart` 合规解析官方 `editorialVideo` 字段（含 `include=albums`）；③ 自定义绑定与调度：新建 `motion_artwork_manager.dart`（持久化 Tier 2 自定义绑定，优先级 Tier 2 > Tier 1 > Tier 3，兼容 `FilePicker.pickFile`），并在 `pod_state.dart` 控制 HUD 与「曲库管理」接入导入/移除入口；④ 渲染引擎：新建跨平台 `motion_video_cover.dart`（含 `io`/`stub` 条件工厂，静音循环播停联动，RK3566 Linux 自动降级）与 `motion_image_file_*.dart`，升级 `liquid_glass_player.dart` 的 `DynamicMotionArtwork` 实现 Tier 3 Apple Music 构图（实图流动模糊背景 + 微景深大封面；无实图立体质感专辑封套海报 `_EditorialPosterCard`）；新增 `motion_artwork_engine_test.dart`（全量 38 项测试通过，analyze 零 error/warning） | 已完成 |
| `2026-12-19 02:34` | 光学染色玻璃舱与主页透光衬底升级 (`ui`) | `refactor(ui): upgrade to Chromatic Optical Glass Capsule with ribbon dial and ambient backdrop` | 依据用户反馈重塑播放舱与主页氛围：`liquid_glass_player.dart` 升级为融合厚玻璃光学折射边（`_OpticalGlassRimPainter`，纯净冷暖白 + 专辑主色微染，零彩虹色散）与专辑主/副色情绪染色透光内腔的 `LiquidGlassMiniPlayer`；取消拥挤微露黑胶边并精简主页排印为宽松 3 层 + 发光渐变进度槽（`_LuminousTrackPainter`）；重做 `AcousticPulseDial` 为玻璃圆形拨钮 + 播放态双层专辑色/柔白发光声波丝带、暂停态静谧微光地平线与圆角播放三角；优化 `DynamicMotionArtwork` 去机械靶心环为 3 团电影感流动极光；`pod_screen.dart` 新增 `_HomeGlassBackdropPainter` 仅在主页底部铺设柔和专辑光雾与微棱镜纵深衬底，令磨砂玻璃透出真实层次（全量 34 项测试通过） | 已完成 |
| `2026-12-19 02:26` | 原创「声学光学舱」播放器与黑胶声纹动态封面 (`ui`) | `refactor(ui): craft original Acoustic Glass Capsule, progress dial and vinyl-groove aurora cover` | 按用户“要有自己的设计”要求重构 `liquid_glass_player.dart`：移除参考图特征（彩虹色散泡泡边框、青碧进度条、Siri 紫粉声波球），重塑为 UltraPod-Lite 原创「声学光学舱」——克制 Squircle 20–24px 烟熏/冰瓷磨砂玻璃（严格绑定 `SkinModel` Token）、左侧带播放微露黑胶边缘的 `_MiniVinylSleeve`、中间左对齐排印 + 带等分刻度的国际橙红进度轨与定位圆点光标、右侧原创 `AcousticPulseDial`（外圈实时进度弧 + 内部极简 3 柱微律动/播放三角）；将无实图动态封面升级为极光光场 + 同心黑胶沟槽细纹 + 播放态扫光扇区（全量 34 项测试通过） | 已完成 |
| `2026-12-19 02:22` | 液态玻璃播放胶囊、动态封面与全屏动态封面模式 (`ui`) | `feat(ui): add Liquid Glass mini player, dynamic motion artwork and fullscreen toggle` | 新增 `liquid_glass_player.dart`（实现 1:1 复刻厚玻璃曲面折射与双端虹彩边缘色散的 `LiquidGlassMiniPlayer`、支持播放态 60fps 三层青/紫/白发光流体正弦光波的 `FluidWaveOrb` 与支持 GIF/WebP 原生动图 + 静态封面 Ken Burns 呼吸微推拉 + 无实图 4 球液态极光融合的 `DynamicMotionArtwork`）；在 `PodController` 新增 `isFullScreenDynamicCover` / `toggleFullScreenDynamicCover()`、控制 HUD「全屏动态封面」开关项及 `MENU` 优先退出逻辑；更新 `main.dart` 与 `pod_screen.dart` 接入主页液态玻璃播放条、正在播放页动态封面与右上角一键全屏切换（全屏下隐藏转盘铺满 100% 屏幕并悬浮大号液态玻璃播放器），清理未使用的 `_MiniEqualizerBars` 与 `_FullBleedArtwork`，新增 `liquid_glass_cover_test.dart`（全量 34 项测试通过） | 已完成 |
| `2026-12-19 02:08` | 全应用统一极简几何线条图标体系 (`ui`) | `feat(ui): unify all preview and status icons with custom minimalist PodGlyph system` | 将 `home_app_icons.dart` 扩展为 22 项全应用统一 `PodGlyph` 极简几何线条图标库（1.8–2.4px 等粗圆头 + 单点强调色，自动随 `SkinModel` 明暗切换）：涵盖一级主页 5 枚、音乐二三级 6 枚、设置二三级 6 枚（含随真实倍速偏转指针的半圆速度表盘与 4 种循环模式几何形态）以及音源/备忘录预览 5 枚；彻底修复「设置」二级菜单 `循环模式`/`播放倍速`/`睡眠定时` 误落入默认 `info` 圆圈兜底的问题；移除所有右侧预览中多余的灰色圆圈与彩色方框容器，并将正在播放页电池图标统一替换为 `_MiniBatteryGlyph`（全量 33 项测试通过） | 已完成 |
| `2026-12-19 02:01` | 播放条与菜单直触点击交互 (`ui`) | `feat(ui): wire tap-to-open album/now-playing on mini bar and direct touch on menus` | 在 `PodController` 新增 `openCurrentAlbum()`、`openNowPlaying()` 与经由 `PodInputBus` 流转的 `selectMenuIndex()`；接通主页底部悬浮播放条点击（点封面进所属专辑页、点文字/空白区进正在播放全屏页）、主页图标点击（切焦点/进子页）、二三级菜单行点击直达及右侧预览封面点击进专辑页，PC 端补充点击手型光标（全量 33 项测试通过） | 已完成 |
| `2026-12-19 01:59` | 音乐二级菜单极简瘦身 (`ui`) | `refactor(ui): streamline music menu to 6 items and move tools into library management` | 将「音乐」二级菜单从 9~10 项精简为固定 6 项（`播放列表`、`艺术家`、`专辑`、`歌曲`、`切换音源`、`曲库管理`），一屏完整展示且不触发滚动条；新增 `PodPageType.libraryManage` 三级页收纳文件夹、播放队列、本地扫描/导入/清缓存及远程曲库同步配置等全部低频操作，并在 `_RightPreviewPane` 补齐「曲库管理」极简预览图标（全量 33 项测试通过） | 已完成 |
| `2026-12-19 01:55` | 现代极简几何线条 UI 风格升级 (`ui`) | `feat(ui): switch home screen and menus to clean minimalist monochrome line-art style` | 按用户审美要求全面转向纯净现代简约风：移除两张厚重微距贴图（`music.jpg`/`album_flow.jpg`）及 `pubspec.yaml` 中 `assets/icons/` 声明；重写 `home_app_icons.dart` 为 5 枚统一 2.0px 等粗圆头几何线条图标（随 `SkinModel` 自动切换明暗主题，聚焦态高亮并带强调色点睛，其中 `nowPlaying` 图标支持播放态 60fps 声波律动）；净化主页背景为素雅哑光纯色渐变（移除竖条纹、大面积彩光与流光扫过）并精简圆角卡片与底部播放舱；同步收敛二三级菜单高亮条为干净扁平圆角色块，减弱右侧底光与圆环阴影（全量 33 项测试通过） | 已完成 |
| `2026-12-19 01:51` | 工业风 3D 拟物主页图标重塑 (`ui`) | `feat(ui): replace plastic home icon tiles with macro 3D hardware artwork and metallic painters` | 新增 `app/assets/icons/music.jpg`（绯红阳极氧化铝黑胶唱盘微距图）与 `album_flow.jpg`（午夜钴蓝 3D 包豪斯专辑封套流微距图）并在 `pubspec.yaml` 注册 `assets/icons/`；新建 `home_app_icons.dart` 为其余三枚图标（语音备忘录电容麦克风、正在播放磨砂石英声波音柱、设置 CNC 滚花机械旋钮）提供同套演播室左上光影规范的高精 3D 金属 `CustomPainter`；移除 `_HomeAppTile` 中廉价白半圆塑料反光盖子与缩成圆点的假倒影，改用满铺圆角 Squircle、1px 金属倒角边缘内高光与自然柔和投影（全量 33 项测试通过） | 已完成 |
| `2026-12-19 01:45` | 极简光学 UI 瘦身与流光动效升级 (`ui`) | `refactor(ui): simplify 2nd/3rd-level menus and add sheen sweep, cascade and spinning vinyl motion` | 根据实机验收反馈做深度减法：移除二三级菜单中冗余的 `LV.2`/`01/06` 仪表顶条、左侧多余小图标、带边框 `trailing` 胶囊与右侧套娃卡片/英文副屏标签（`LIBRARY`/`SYSTEM`/`LIST`/`RK3566`）；精简顶部 `_StatusBar` 为轻透单行并加入底边 1.5px 隐形播放进度光丝；新增 `_SpecularSheen` 斜向玻璃流光掠过组件（主页聚焦水晶图标与菜单高亮光带每次切换自动触发）；为二三级菜单加入错峰级联入场动画（Staggered Cascade）与景深缩放推进转场；将右侧 `_VinylArtworkPreviewStage` 升级为播放态真实 360° 持续旋转的立体黑胶唱片机（动态 `SweepGradient` 扇形反光），并将皮肤预览升级为 3D 侧倾迷你机身海报（全量 33 项测试通过） | 已完成 |
| `2026-12-19 01:32` | 精密声学玻璃 UI 与二三级菜单重构 (`ui`) | `feat(ui): redesign interface and 2nd/3rd-level menus with Precision Acoustic Glass console` | 升级预装皮肤 Token（`obsidian_black`/`classic_white`/`fallbackObsidian`）与 CNC 沉降式机身接缝，为 `PodController` 新增 `parentTitle`/`breadcrumbTitles` 只读属性；重构顶部状态栏（层级面包屑、呼吸感音源微灯徽章、拟物电池槽），重塑主页（动态环境弥散光晕 + 精密声学微光栅 + 3D 弧形水晶图标队列 + 分页胶囊指示器 + Frosted Hi-Fi 悬浮播放舱）；全面重做二三级分屏菜单为精密控制台（层级/序号微仪表条、语义微图标、圆角悬浮玻璃高亮游标与发光灯条、胶囊角标、物理滚动滑轨及上下文智能预览 OLED 舞台，含微露黑胶唱片机、皮肤微缩机身实时预览与二级菜单指标仪表卡片）；精修播放页毛玻璃歌词幕布、悬浮控制 HUD、Album Flow 背面高亮条与 Click Wheel 同心拉丝金属微纹路（全量 33 项测试通过） | 已完成 |
| `2026-12-13 11:38` | Spotify 适配与 Phase 3 收官 (`spotify`) | `feat(spotify): integrate OAuth 2.0 PKCE, Web API, SpotifyAppRemote channels and error hints` | 实现 `SpotifyAuthClient`（RFC 7636 PKCE + 防 CSRF 校验 + 401 无感 Refresh Token 续期）、`SpotifySourceAdapter`（Web API 个人歌单/收藏/专辑浏览、App Remote 队列路由与非 Premium/未安装官方客户端友好错误提示）、iOS 原生 `SpotifyChannelHandler.swift`（`ASWebAuthenticationSession` + `#if canImport(SpotifyiOS)` `SPTAppRemote` + `ultrapod://` 深链）与 Android 原生 `SpotifyChannelHandler.kt`（系统浏览器 OAuth + `onNewIntent` 深链拦截 + 反射安全桥接 `SpotifyAppRemote` AAR），在 `PodController`/`PodScreen` 接入 Spotify 配置页与状态预览，新增 `spotify_adapter_test.dart` 并勾选 `DEVELOPMENT_PLAN.md` Phase 3 完成状态（全量 33 项测试通过） | 已完成 |
| `2026-12-13 11:31` | Apple Music 适配（MusicKit）(`apple-music`) | `feat(apple-music): integrate MusicKit Platform Channels for iOS/Android and UI capability degradation` | 新增统一外部 DRM 播放后端路由契约（`ExternalPlaybackBackend` / `RemotePlaybackSnapshot`），实现 `AppleMusicSourceAdapter`（含 iOS MusicKit 与 Android REST API 资料库同步及 Linux AirPlay 2 接收端声明）、iOS 原生 `AppleMusicChannelHandler.swift`（`MusicAuthorization`/`MusicLibraryRequest`/`ApplicationMusicPlayer`）与 Android 原生 `AppleMusicChannelHandler.kt`（反射安全桥接 `MusicKit for Android` AAR），在 `PodController` 与 `PodScreen` 补齐 Apple Music 配置页及不支持离线导出/倍速/队列编辑的 UI 能力降级提示，新增 `apple_music_adapter_test.dart`（全量 31 项测试通过） | 已完成 |
| `2026-12-13 11:03` | 60fps 拟物微交互与动效升级 (`ui`) | `feat(ui): add 60fps micro-interactions for ClickWheel, menus, NowPlaying and AlbumFlow` | 升级 `click_wheel.dart`（四向 3D 物理翘板按压、极坐标角速度动态阻尼、松手 1~3 格轻惯性尾滑、渐隐跟手光晕与步进刻度脉冲）与 `pod_screen.dart`（二级菜单 `AnimatedPositioned` 滑动高亮游标与触顶触底橡皮筋微弹、播放页封面呼吸缩放/矢量变形图标/Hi-Fi 格式微标/转盘快进 Scrubber 弹性波形与等宽时间气泡、主页弹性曲线/毛玻璃胶囊条/3 柱律动小 EQ、Album Flow 专辑主色环境弥散光晕及嵌入式视口边框），新增 `micro_interactions_test.dart`（全量 28 项测试通过） | 已完成 |
| `2026-12-09 11:28` | 原生手机端 Edge-to-Edge 全屏外壳 (`ui`) | `feat(ui): switch app shell to native Edge-to-Edge full-screen mobile layout` | 移除 `main.dart` 中早期网页原型留下的外边框、假刘海与底部 `_PreviewToolbar` 调试栏，改为沉浸式状态栏 + 49%/51% 上下二分自适应全屏手机布局 | 已完成 |
| `2026-12-09 10:59` | Windows 中文路径 Android 构建兼容 (`root`) | `chore(root): allow non-ASCII project path in Android gradle.properties` | 在 `app/android/gradle.properties` 中添加 `android.overridePathCheck=true`，修复 Windows 中文目录名下 Android Gradle Plugin 路径校验拦截 | 已完成 |
| `2026-12-08 21:41` | 开放曲库接入与 Phase 2 收官 (`audio`) | `feat(audio): integrate Internet Archive, Jamendo and SoundCloud open source adapters` | 接入 `InternetArchiveSourceAdapter`（免 Key 检索与公开档案流）、`JamendoSourceAdapter`（独立音乐曲库与 24h 电台流）、`SoundCloudSourceAdapter`（Client ID 配置与公开 progressive 流解析），同步更新 `DEVELOPMENT_PLAN.md` Phase 2 完成状态（24 项测试全通） | 已完成 |
| `2026-12-08 21:04` | 3D Album Flow 与三级封面缓存 (`ui`) | `feat(ui): upgrade 3D Album Flow with card flip, search filter and 3-tier artwork cache` | 实现 `ArtworkCacheManager` 三级封面缓存（L1 内存 LRU + L2 本地磁盘 + L3 并发限流网络懒加载），升级 `Album Flow` 视口裁剪（千张专辑 O(1) 节点 60fps）、镜面微倒影、中心键 180° 翻转背面选曲点播及快捷检索过滤（21 项测试全通） | 已完成 |
| `2026-12-08 20:51` | OpenSubsonic 适配器与双模输入 (`subsonic`) | `feat(subsonic): add OpenSubsonic REST adapter, dual-mode wheel input and offline cache` | 实现兼容 Navidrome/Gonic 的 Subsonic REST 客户端（MD5 加盐无明文落盘认证、连通性与扩展探测、歌单/专辑/歌曲分页拉取、OpenSubsonic `getLyricsBySongId` 毫秒同步歌词转换、离线无损音频缓存管理）、跨重启多音源断点隔离及屏内字符转盘+原生键盘双模输入页（19 项测试全通） | 已完成 |
| `2026-12-08 20:27` | Android 构建参数与网络依赖声明 (`root`) | `chore(root): sync Android minSdk, safeTopInset and declare http/crypto dependencies` | 同步 Android `minSdk` 24 与 `PodScreen` `safeTopInset` 安全区内边距，经审批在 `pubspec.yaml` 显式声明 `http` 与 `crypto` 基础依赖（15 项基线测试全通） | 已完成 |
| `2026-12-08 11:30` | 桌面端原生插件注册表同步 (`root`) | `chore(root): sync Windows and Linux generated plugin registrants` | 同步 `just_audio_windows`、`record`、`file_picker` 在 Windows/Linux 平台的原生插件注册文件，保持工作区干净 | 已完成 |
| `2026-12-08 11:29` | 语音备忘录与 Phase 1 收官 (`audio`) | `feat(audio): implement Voice Memos recording, live waveform, isolated playback and deletion` | 接入 `record` 实现 M4A/WAV 双格式录音、实时分贝振幅波形展示、不污染音乐队列的独立回放、录音删除与 SQLite 持久化，补齐 Phase 1 全链路盲操验收测试（15 项测试全通） | 已完成 |
| `2026-12-08 11:18` | 音频播放引擎与正在播放完整控制 (`audio`) | `feat(audio): integrate just_audio, audio_service and full Now Playing controls` | 接入 `just_audio`/`just_audio_windows`/`audio_service`（含 Android/iOS 后台与锁屏媒体配置），实现 LRC 时间轴歌词同步、中心键三态 HUD、播放队列增删移、睡眠定时倒计时暂停及 `0.1x–2.0x` 全范围转盘精调倍速，新增测试 | 已完成 |
| `2026-12-08 11:05` | 本地音乐扫描与 SQLite 缓存 (`audio`) | `feat(audio): add local music scanner, pure-Dart tag parser and SQLite index store` | 引入 `sqflite`/`sqflite_common_ffi`，实现纯 Dart MP3(ID3v2/APIC)/FLAC(STREAMINFO/Vorbis/PICTURE)/M4A(ilst/covr)/WAV 标签与封面解析器、目录递归扫描及 SQLite 索引缓存，新增 4 项解析与数据库测试 | 已完成 |
| `2026-12-08 10:56` | `.upskin` 皮肤包本地导入 (`skin`) | `feat(skin): implement .upskin zip importer with custom textures and persistence` | 引入 `archive` 与 `file_picker`，实现 `.upskin` (ZIP) 解析器（支持 `skin.json`、机身/转盘贴图纹理、动态字体加载与本地持久化恢复），接入设置盲操菜单与单元测试 | 已完成 |
| `2026-12-08 10:47` | 核心数据模型与多音源隔离 (`audio`) | `feat(audio): define core audio models, contracts and per-source state isolation` | 定义 `TrackModel`/`AlbumModel`/`ArtistModel`/`PlaylistModel`/`PlaybackState`/`VoiceMemoModel` 与 `AudioSourceAdapter`/`PlayerEngine`/`VoiceRecorderEngine` 契约，重构 `PodController` 实现 7 大音源独立队列、断点进度与收藏隔离，新增单元测试 | 已完成 |
| `2026-12-06 10:15` | 同步设计文档与开发计划 (`docs`) | `docs(plan): sync UltraPod carousel home and visual spec to DESIGN and DEVELOPMENT_PLAN` | 将 UltraPod 原版横向图标主页、Edge-to-Edge 比例、全幅波形播放页与动效规范写入 `DESIGN.md` 与 `docs/DEVELOPMENT_PLAN.md` | 已完成 |
| `2026-12-06 10:11` | UltraPod 主页横向图标交互 (`ui`) | `feat(ui): redesign home screen to horizontal icon carousel` | 按 UltraPod 原版实拍重构主页为复古竖纹壁纸+横向居中放大图标队列+底部悬浮播放胶囊条，并更新测试 | 已完成 |
| `2026-12-06 10:05` | 动效细节增强 (`ui`) | `feat(ui): add slide transitions, wheel glow and waveform animation` | 新增菜单左右推拉转场、NowPlaying 空间放大过渡、Click Wheel 跟手光晕及播放页波形呼吸律动 | 已完成 |
| `2026-12-06 10:03` | UltraPod 原版视觉对齐 (`ui`) | `feat(ui): align layout and now-playing with original UltraPod` | 重构为上下二分 Edge-to-Edge 全屏比例、饱满大尺寸 Click Wheel、全幅封面+动态波形进度条播放页及酒红高亮黑色皮肤 | 已完成 |
| `2026-12-06 09:53` | 网页版交互原型 (`ui`) | `feat(ui): add web prototype with dual skins, Click Wheel and Album Flow` | 初始化 `app/` Flutter 工程，完成黑白双皮肤 `skin.json`、统一输入总线 `PodInputBus`、Click Wheel 拟物转盘、经典分屏菜单、3D Album Flow 及 Web 编译验证 | 已完成 |
| `2026-12-06 02:49` | 项目规范与 Git 初始化 | `chore(root): add RULES.md, AGENTS.md, .gitignore and init git` | 引入 `RULES.md` 规范，完善项目级 `AGENTS.md`，配置 `.gitignore` 并初始化 Git 仓库 | 已完成 |
| `2026-12-06 02:42` | 项目设计与开发计划 | `docs(root): add README.md, DESIGN.md and DEVELOPMENT_PLAN.md` | 完成 UltraPod-Lite 跨三端架构设计、RK3566 + Tangara 圆环选型与四阶段开发计划 | 已完成 |
