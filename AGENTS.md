# UltraPod-Lite 项目协作与开发规则 (AGENTS.md)

本项目所有 AI Agent 及协作者均须严格遵循根目录 [RULES.md](./RULES.md) 的最高准则，并额外遵守以下针对 **UltraPod-Lite** 的架构与工程约束：

---

## 1. 最高遵循准则（继承自 RULES.md）
1. **文档驱动**：所有目录结构、数据模型、音源能力与硬件选型以 [README.md](./README.md)、[DESIGN.md](./DESIGN.md) 和 [docs/DEVELOPMENT_PLAN.md](./docs/DEVELOPMENT_PLAN.md) 为唯一事实来源。
2. **禁止擅自引入依赖**：新增 Flutter (`pubspec.yaml`) 或 Rust (`Cargo.toml`) 第三方包前，若未在设计文档中明确约定，必须先呈报负责人审批。
3. **重大变更先审批**：遇到技术权衡、架构改动或需求边界模糊时，严格按照 `RULES.md` 第二节的【待决策事项】模板呈报，严禁擅自拍板。
4. **单任务单提交 & 时间线追踪**：每完成一个可验证的独立子任务，立即执行 Conventional Commits 规范提交，并按时间倒序更新 `RULES.md` 第六节的 `Timeline Log`。

---

## 2. UltraPod-Lite 技术与架构红线

### 2.1 三端统一与输入解耦
- **UI 层（Flutter）**：iOS、Android 与 RK3566 (`flutter-elinux`) 共用同一套 Dart 代码，**严禁在 UI 组件中硬编码平台专属的硬件驱动逻辑**。
- **输入总线（`PodInputBus`）**：所有交互必须通过抽象事件（`scrollNext` / `scrollPrev` / `select` / `menu` / `playPause` / `nextTrack` / `prevTrack`）流转，保证鼠标滚轮/键盘、移动端虚拟 Click Wheel、开发板 `evdev/uinput` 电容圆环行为完全一致。
- **硬件模式适配**：必须支持通过皮肤配置或设置开关隐藏下半屏虚拟 Click Wheel，以适配带实体电容圆环的开发板全屏模式。

### 2.2 多音源隔离原则
- 曲库、歌单、收藏、队列与断点进度**按音源独立维护**（本地 / OpenSubsonic / Spotify / Apple Music / SoundCloud / Jamendo / Internet Archive），严禁将不同音源数据混洗入同一默认队列。
- 所有音源必须实现统一的 `AudioSourceAdapter` 契约，并通过 `getCapabilities()` 声明各自能力边界（例如开发板 Apple Music 仅作为 AirPlay 2 接收端）。
- **合规红线**：严禁引入任何非官方逆向爬虫或 DRM 破解库（如网易云/QQ音乐非官方接口）。

### 2.3 皮肤引擎规范
- 预装「曜石黑（Obsidian Black）」「经典白（Classic White）」两套基础皮肤，所有颜色、圆角、字体与纹理必须从 `SkinModel` Token 读取，**禁止在业务页面中写死颜色值**。

### 2.4 代码质量与安全
- 保持函数单一职责与浅层嵌套；音频状态同步、网络请求与本地文件扫描须做好异常捕获与空安全处理。
- 严禁将任何 API Key、Client Secret、Subsonic 密码或用户 Token 提交至 Git 仓库。
