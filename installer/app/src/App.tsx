import { useEffect, useState } from "react";
import {
  api,
  type ConnectedDevice,
  type InstallerConfig,
  type IpaOrigin,
  type KeeperDeviceResult,
  type ProgressEvent,
  type ResolvedIpa,
  type StatusSnapshot,
  type TwoFactorPrompt,
} from "./api";

type Tab = "install" | "devices" | "account";

function daysLeft(isoDate: string): number {
  const diffMs = new Date(isoDate).getTime() - Date.now();
  return Math.floor(diffMs / 86_400_000);
}

function originLabel(origin: IpaOrigin): string {
  switch (origin) {
    case "bundled":
      return "内置离线包";
    case "cached":
      return "已缓存版本";
    case "local":
      return "本地导入";
    case "github_release":
      return "GitHub Release";
  }
}

export function App() {
  const [tab, setTab] = useState<Tab>("install");
  const [status, setStatus] = useState<StatusSnapshot | null>(null);
  const [devices, setDevices] = useState<ConnectedDevice[]>([]);
  const [selectedUdid, setSelectedUdid] = useState<string>("");
  const [readyIpa, setReadyIpa] = useState<ResolvedIpa | null>(null);
  const [approveCertReplace, setApproveCertReplace] = useState(false);
  const [enableWifi, setEnableWifi] = useState(true);
  const [progress, setProgress] = useState<ProgressEvent | null>(null);
  const [working, setWorking] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState<string | null>(null);
  const [installedJustNow, setInstalledJustNow] = useState(false);
  const [keeperResults, setKeeperResults] = useState<KeeperDeviceResult[]>([]);

  // Account form state
  const [appleId, setAppleId] = useState("");
  const [password, setPassword] = useState("");
  const [savePassword, setSavePassword] = useState(true);
  const [twoFaCode, setTwoFaCode] = useState("");
  const [twoFaPrompt, setTwoFaPrompt] = useState<TwoFactorPrompt | null>(null);
  const [twoFaSending, setTwoFaSending] = useState(false);

  // Settings form state
  const [anisetteUrl, setAnisetteUrl] = useState("");
  const [githubRepo, setGithubRepo] = useState("");
  const [autoRenew, setAutoRenew] = useState(true);

  const refreshStatus = async () => {
    try {
      const s = await api.getStatus();
      setStatus(s);
      setReadyIpa(s.ready_ipa);
      setAnisetteUrl(s.config.anisette_url);
      setGithubRepo(s.config.github_repo ?? "");
      setAutoRenew(s.config.auto_renew_enabled);
    } catch (e) {
      setError(String(e));
    }
  };

  const refreshDevices = async () => {
    try {
      const list = await api.discoverDevices();
      setDevices(list);
      if (list.length > 0 && !list.some((d) => d.udid === selectedUdid)) {
        setSelectedUdid(list[0].udid);
      }
    } catch (e) {
      setDevices([]);
      setError(String(e));
    }
  };

  useEffect(() => {
    void refreshStatus();
    void refreshDevices();

    const unlisteners: Array<Promise<() => void>> = [
      api.onProgress((ev) => setProgress(ev)),
      api.onKeeperResult((res) => {
        setKeeperResults(res);
        void refreshStatus();
      }),
      api.onAccountChanged(() => {
        void refreshStatus();
      }),
      api.onTwoFactorRequired((prompt) => {
        setTwoFaPrompt(prompt);
        setTwoFaCode("");
        setTwoFaSending(false);
        setTab("account");
        setInfo(
          prompt.sms
            ? "Apple 已发送短信双重认证验证码，请输入下方 6 位数字。"
            : "Apple 已向你的受信任设备推送 6 位验证码，请在下方输入。"
        );
      }),
      api.onTwoFactorCleared(() => {
        setTwoFaPrompt(null);
        setTwoFaSending(false);
      }),
      api.onRenewRequested(() => {
        setTab("devices");
        void handleRenewNow();
      }),
    ];

    return () => {
      unlisteners.forEach((p) => {
        p.then((fn) => fn()).catch(() => undefined);
      });
    };
  }, []);

  const handlePickIpa = async () => {
    setError(null);
    setInfo(null);
    try {
      const meta = await api.pickLocalIpa();
      if (meta) {
        setReadyIpa({ origin: "local", metadata: meta });
        setInfo(`已校验并缓存 UltraPod-Lite v${meta.short_version}（${meta.build_version}）`);
        await refreshStatus();
      }
    } catch (e) {
      setError(String(e));
    }
  };

  const handleDownloadRelease = async () => {
    setError(null);
    setInfo(null);
    setWorking(true);
    try {
      const meta = await api.downloadLatestRelease(githubRepo || undefined);
      setReadyIpa({ origin: "github_release", metadata: meta });
      setInfo(`已下载并校验最新 UltraPod-Lite v${meta.short_version}`);
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    } finally {
      setWorking(false);
    }
  };

  const handleInstall = async () => {
    if (!selectedUdid) return;
    setError(null);
    setInfo(null);
    setInstalledJustNow(false);
    setWorking(true);
    try {
      const rec = await api.installUltrapod(
        selectedUdid,
        readyIpa?.metadata.path ?? null,
        approveCertReplace,
        enableWifi
      );
      setInstalledJustNow(true);
      setInfo(`UltraPod-Lite v${rec.app_version} 已成功安装到 ${rec.name}！`);
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    } finally {
      setWorking(false);
    }
  };

  const handleRenewNow = async () => {
    setError(null);
    setInfo(null);
    setWorking(true);
    try {
      const res = await api.renewNow(readyIpa?.metadata.path);
      setKeeperResults(res);
      const renewedCount = res.filter((r) => r.renewed).length;
      setInfo(`续签检查完成：共 ${res.length} 台设备，本次成功续签 ${renewedCount} 台。`);
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    } finally {
      setWorking(false);
    }
  };

  const handleSaveConfig = async () => {
    if (!status) return;
    setError(null);
    setInfo(null);
    const next: InstallerConfig = {
      ...status.config,
      anisette_url: anisetteUrl.trim(),
      github_repo: githubRepo.trim() ? githubRepo.trim() : null,
      auto_renew_enabled: autoRenew,
    };
    try {
      await api.saveConfig(next);
      setInfo("配置已保存。");
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    }
  };

  const handleSignIn = async () => {
    setError(null);
    setInfo(null);
    setTwoFaPrompt(null);
    setWorking(true);
    try {
      await api.signInAppleId(appleId, password, savePassword);
      setPassword("");
      setTwoFaPrompt(null);
      setInfo("Apple ID 登录成功，可以回到主页一键安装 UltraPod-Lite。");
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    } finally {
      setWorking(false);
      setTwoFaSending(false);
    }
  };

  const handleVerify2fa = async () => {
    setError(null);
    setTwoFaSending(true);
    try {
      await api.respond2fa({ action: "submit_code", code: twoFaCode.trim() });
      setTwoFaCode("");
    } catch (e) {
      setError(String(e));
      setTwoFaSending(false);
    }
  };

  const handle2faAction = async (
    reply:
      | { action: "send_sms"; number_id: number }
      | { action: "send_to_devices" }
      | { action: "resend_code" }
      | { action: "abort" }
  ) => {
    setError(null);
    setTwoFaSending(true);
    try {
      await api.respond2fa(reply);
    } catch (e) {
      setError(String(e));
      setTwoFaSending(false);
    }
  };

  const handleResetAnisette = async () => {
    setError(null);
    setInfo(null);
    try {
      await api.resetAnisette();
      setInfo("已重置本机 Anisette v3 设备指纹，下次登录将自动签发全新设备身份。");
    } catch (e) {
      setError(String(e));
    }
  };

  const handleSignOut = async () => {
    setError(null);
    setInfo(null);
    try {
      await api.signOutAppleId();
      setInfo("已退出 Apple ID 并清除系统钥匙串中的密码与会话。");
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    }
  };

  const account = status?.account;
  const hasPackageSource = Boolean(readyIpa || status?.config.github_repo);
  const canOneClickInstall = Boolean(!working && selectedUdid && account?.signed_in && hasPackageSource);

  return (
    <div className="shell">
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-mark" aria-hidden="true">
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none">
              <circle cx="12" cy="12" r="9" stroke="#ff4f28" strokeWidth="2.2" />
              <circle cx="12" cy="12" r="3" fill="#f3f4f6" />
            </svg>
          </div>
          <div>
            <h1>UltraPod Installer</h1>
            <p>UltraPod-Lite 专属安装器</p>
          </div>
        </div>

        <button
          className={`nav-btn ${tab === "install" ? "active" : ""}`}
          onClick={() => setTab("install")}
        >
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M12 3v12m0 0l-4-4m4 4l4-4M4 17v2a2 2 0 002 2h12a2 2 0 002-2v-2" />
          </svg>
          安装 UltraPod-Lite
        </button>

        <button
          className={`nav-btn ${tab === "devices" ? "active" : ""}`}
          onClick={() => setTab("devices")}
        >
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2">
            <rect x="7" y="2" width="10" height="20" rx="2" />
            <line x1="12" y1="18" x2="12.01" y2="18" />
          </svg>
          设备与续签
        </button>

        <button
          className={`nav-btn ${tab === "account" ? "active" : ""}`}
          onClick={() => setTab("account")}
        >
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2">
            <circle cx="12" cy="8" r="4" />
            <path d="M4 20c1.5-4 5-6 8-6s6.5 2 8 6" />
          </svg>
          Apple ID
        </button>

        <div className="sidebar-foot">
          <div>
            安装包：{" "}
            <span className={readyIpa ? "badge badge-ok" : "badge"}>
              {readyIpa ? `v${readyIpa.metadata.short_version}` : "待获取"}
            </span>
          </div>
          <div>
            账号：{" "}
            <span className={account?.signed_in ? "badge badge-ok" : "badge"}>
              {account?.signed_in ? account.apple_id_masked : "未登录"}
            </span>
          </div>
          <div>关窗后自动缩入系统托盘保活续签</div>
        </div>
      </aside>

      <main className="main">
        {error && <div className="error-banner">{error}</div>}
        {info && <div className="ok-banner">{info}</div>}

        {progress && working && (
          <div className="card">
            <div className="card-title">
              <span>{progress.message}</span>
              <span className="mono">{progress.percent}%</span>
            </div>
            <div className="progress-track">
              <div className="progress-fill" style={{ width: `${progress.percent}%` }} />
            </div>
          </div>
        )}

        {tab === "install" && (
          <>
            <div className="page-header">
              <div>
                <h2>一键安装 UltraPod-Lite 到 iPhone</h2>
                <p>专为 UltraPod-Lite 打造的个人自签与 7 天 Wi-Fi 自动续签安装器，无需 Xcode 或付费开发者账号。</p>
              </div>
              <span className={readyIpa ? "badge badge-ok" : "badge badge-warn"}>
                {readyIpa
                  ? `${originLabel(readyIpa.origin)} · v${readyIpa.metadata.short_version}`
                  : status?.config.github_repo
                    ? "安装时自动拉取最新 Release"
                    : "未检测到内置安装包"}
              </span>
            </div>

            <div className="card">
              <h3 className="card-title">安装准备（3 步完成）</h3>
              <div className="step-list">
                <div className="step-row">
                  <div className="step-left">
                    <span className={`step-num ${devices.length > 0 ? "done" : ""}`}>
                      {devices.length > 0 ? "✓" : "1"}
                    </span>
                    <div>
                      <div>
                        <strong>连接你的 iPhone</strong>
                      </div>
                      <div className="mono">
                        {devices.length > 0
                          ? `已检测到 ${devices.length} 台设备`
                          : "请用数据线连接电脑，并在 iPhone 弹窗点击「信任」"}
                      </div>
                    </div>
                  </div>
                  <button className="btn" onClick={refreshDevices} disabled={working}>
                    重新扫描
                  </button>
                </div>

                {devices.length > 0 && (
                  <div className="field">
                    <label>选择要安装 UltraPod-Lite 的设备</label>
                    <select value={selectedUdid} onChange={(e) => setSelectedUdid(e.target.value)}>
                      {devices.map((d) => (
                        <option key={d.udid} value={d.udid}>
                          {d.name} · {d.connection_type.toUpperCase()}{" "}
                          {d.ios_version ? `· iOS ${d.ios_version}` : ""}
                        </option>
                      ))}
                    </select>
                  </div>
                )}

                <div className="step-row">
                  <div className="step-left">
                    <span className={`step-num ${account?.signed_in ? "done" : ""}`}>
                      {account?.signed_in ? "✓" : "2"}
                    </span>
                    <div>
                      <div>
                        <strong>登录个人 Apple ID</strong>
                      </div>
                      <div className="mono">
                        {account?.signed_in
                          ? `${account.apple_id_masked}（${account.team_is_free ? "免费 7 天签名" : "付费开发者"}）`
                          : "仅用于向 Apple 签发你自己的个人描述文件，密码仅存系统钥匙串"}
                      </div>
                    </div>
                  </div>
                  <button className="btn" onClick={() => setTab("account")} disabled={working}>
                    {account?.signed_in ? "管理账号" : "去登录"}
                  </button>
                </div>

                <div className="step-row">
                  <div className="step-left">
                    <span className={`step-num ${hasPackageSource ? "done" : ""}`}>
                      {hasPackageSource ? "✓" : "3"}
                    </span>
                    <div>
                      <div>
                        <strong>UltraPod-Lite 安装包就绪</strong>
                      </div>
                      <div className="mono">
                        {readyIpa
                          ? `UltraPod-Lite v${readyIpa.metadata.short_version} (${(
                              readyIpa.metadata.size_bytes /
                              (1024 * 1024)
                            ).toFixed(1)} MB) · 已校验专属标识`
                          : status?.config.github_repo
                            ? `将自动从 GitHub (${status.config.github_repo}) 拉取并校验 SHA-256`
                            : "可将 UltraPod-Lite-unsigned.ipa 放于安装器同目录，或点右侧导入"}
                      </div>
                    </div>
                  </div>
                  {!readyIpa && (
                    <div className="row">
                      {status?.config.github_repo && (
                        <button className="btn" onClick={handleDownloadRelease} disabled={working}>
                          下载最新版
                        </button>
                      )}
                      <button className="btn" onClick={handlePickIpa} disabled={working}>
                        导入安装包
                      </button>
                    </div>
                  )}
                </div>
              </div>

              <label className="checkbox-row">
                <input
                  type="checkbox"
                  checked={enableWifi}
                  onChange={(e) => setEnableWifi(e.target.checked)}
                />
                安装后开启 Wi-Fi 同步（同局域网下托盘自动完成每 7 天续签，无需再插线）
              </label>

              <div className="row">
                <button className="btn btn-primary" onClick={handleInstall} disabled={!canOneClickInstall}>
                  {working ? "正在签名并安装 UltraPod-Lite…" : "一键安装 UltraPod-Lite"}
                </button>
              </div>
            </div>

            {installedJustNow && (
              <div className="card">
                <h3 className="card-title">在 iPhone 上完成最后 2 步即可打开 UltraPod-Lite</h3>
                <div className="mono">
                  1. 打开 iPhone「设置 → 通用 → VPN 与设备管理」，点你的 Apple ID 并选择「信任」。
                </div>
                <div className="mono">
                  2. iOS 16+ 需在「设置 → 隐私与安全性 → 开发者模式」中开启开关并按提示重启一次。
                </div>
              </div>
            )}

            {status?.free_limits_notice && <div className="notice">{status.free_limits_notice}</div>}

            <details className="advanced">
              <summary>高级选项（切换本地 UltraPod-Lite .ipa / 证书替换确认）</summary>
              <div className="step-list">
                <div className="row">
                  <button className="btn" onClick={handlePickIpa} disabled={working}>
                    选择其他本地 UltraPod-Lite .ipa
                  </button>
                  <button
                    className="btn"
                    onClick={handleDownloadRelease}
                    disabled={working || !status?.config.github_repo}
                  >
                    从 GitHub Releases 更新最新版
                  </button>
                </div>
                <label className="checkbox-row">
                  <input
                    type="checkbox"
                    checked={approveCertReplace}
                    onChange={(e) => setApproveCertReplace(e.target.checked)}
                  />
                  当免费账号开发证书名额已满时，明确授权撤销旧证书并重新签发
                </label>
                {readyIpa && (
                  <div className="mono">
                    当前包路径：{readyIpa.metadata.path}（SHA-256: {readyIpa.metadata.sha256.slice(0, 20)}…）
                  </div>
                )}
              </div>
            </details>
          </>
        )}

        {tab === "devices" && (
          <>
            <div className="page-header">
              <div>
                <h2>设备与 7 天自动续签</h2>
                <p>托盘守护每 6 小时检查一次已安装的 UltraPod-Lite，到期前 ≤ 2 天且满足安全守卫时自动 Wi-Fi 续签。</p>
              </div>
              <div className="row">
                <button className="btn" onClick={refreshDevices} disabled={working}>
                  扫描设备
                </button>
                <button className="btn btn-primary" onClick={handleRenewNow} disabled={working}>
                  立即续签检查
                </button>
              </div>
            </div>

            <div className="card">
              <h3 className="card-title">已安装 UltraPod-Lite 的设备 ({status?.tracked_devices.length ?? 0})</h3>
              {status && status.tracked_devices.length > 0 ? (
                status.tracked_devices.map((d) => {
                  const left = daysLeft(d.profile_expires_at);
                  const badgeClass =
                    left <= 0 ? "badge badge-danger" : left <= 2 ? "badge badge-warn" : "badge badge-ok";
                  return (
                    <div key={d.udid} className="list-item">
                      <div>
                        <div>
                          <strong>{d.name}</strong>{" "}
                          <span className={badgeClass}>
                            {left <= 0 ? "已过期" : `剩余 ${left} 天`}
                          </span>
                        </div>
                        <div className="mono">
                          UltraPod-Lite v{d.app_version} · {d.bundle_id}
                          {d.wifi_address ? ` · Wi-Fi ${d.wifi_address}` : ""}
                        </div>
                        {d.last_error && <div className="mono">上次失败：{d.last_error}</div>}
                      </div>
                      <button
                        className="btn btn-danger"
                        onClick={async () => {
                          await api.removeTrackedDevice(d.udid);
                          await refreshStatus();
                        }}
                      >
                        移除记录
                      </button>
                    </div>
                  );
                })
              ) : (
                <div className="mono">暂无设备记录，在首页完成首次安装后会自动纳入 7 天续签守护。</div>
              )}

              {keeperResults.length > 0 && (
                <div className="mono">
                  最近一轮检查：
                  {keeperResults
                    .map((r) => `${r.name}(${r.renewed ? "已续签" : r.decision}${r.error ? `: ${r.error}` : ""})`)
                    .join(" / ")}
                </div>
              )}
            </div>

            <div className="card">
              <h3 className="card-title">更新源与续签配置</h3>
              <div className="row">
                <div className="field">
                  <label>UltraPod-Lite GitHub Releases 仓库（owner/repo）</label>
                  <input
                    type="text"
                    value={githubRepo}
                    onChange={(e) => setGithubRepo(e.target.value)}
                    placeholder="your-name/UltraPod-Lite"
                  />
                </div>
                <div className="field">
                  <label>Anisette v3 服务地址（支持自建 https:// 或 localhost）</label>
                  <input
                    type="text"
                    value={anisetteUrl}
                    onChange={(e) => setAnisetteUrl(e.target.value)}
                    placeholder="https://ani.iloader.app"
                  />
                </div>
              </div>
              <label className="checkbox-row">
                <input
                  type="checkbox"
                  checked={autoRenew}
                  onChange={(e) => setAutoRenew(e.target.checked)}
                />
                启用托盘后台 6 小时自动续签守护（仅在已保存密码、无待输 2FA、未被限流时运行）
              </label>
              <div className="row">
                <button className="btn" onClick={handleSaveConfig} disabled={working}>
                  保存配置
                </button>
                <button className="btn" onClick={handleResetAnisette} disabled={working}>
                  重置 Anisette 设备身份
                </button>
              </div>
            </div>
          </>
        )}

        {tab === "account" && (
          <>
            <div className="page-header">
              <div>
                <h2>Apple ID 账号</h2>
                <p>密码与会话仅存入系统原生钥匙串（Windows 凭据管理器 / macOS 钥匙串），日志与磁盘文件绝不记录明文。</p>
              </div>
            </div>

            {account?.signed_in && (
              <div className="card">
                <h3 className="card-title">
                  <span>当前已登录</span>
                  <span className={account.team_is_free ? "badge badge-warn" : "badge badge-ok"}>
                    {account.team_is_free ? "免费个人团队（7 天有效）" : "付费开发者团队（1 年有效）"}
                  </span>
                </h3>
                <div className="kv-grid">
                  <div>
                    <div className="kv-label">账号（已脱敏）</div>
                    <div>{account.apple_id_masked}</div>
                  </div>
                  <div>
                    <div className="kv-label">Team ID</div>
                    <div className="mono">{account.team_id ?? "-"}</div>
                  </div>
                  <div>
                    <div className="kv-label">钥匙串已存密码</div>
                    <div>{account.password_saved ? "是（支持无人值守续签）" : "否（仅手动续签）"}</div>
                  </div>
                  <div>
                    <div className="kv-label">状态版本 Revision</div>
                    <div className="mono">#{account.revision}</div>
                  </div>
                </div>
                <div className="row">
                  <button className="btn btn-danger" onClick={handleSignOut} disabled={working}>
                    退出并清除钥匙串凭据
                  </button>
                </div>
              </div>
            )}

            <div className="card">
              <h3 className="card-title">{account?.signed_in ? "切换或重新登录 Apple ID" : "登录 Apple ID"}</h3>
              <div className="row">
                <div className="field">
                  <label>Apple ID 邮箱</label>
                  <input
                    type="email"
                    value={appleId}
                    onChange={(e) => setAppleId(e.target.value)}
                    placeholder="you@icloud.com"
                  />
                </div>
                <div className="field">
                  <label>密码</label>
                  <input
                    type="password"
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    placeholder="••••••••••••"
                  />
                </div>
              </div>
              <label className="checkbox-row">
                <input
                  type="checkbox"
                  checked={savePassword}
                  onChange={(e) => setSavePassword(e.target.checked)}
                />
                保存密码到系统钥匙串（托盘 7 天无人值守自动续签需要）
              </label>
              <div className="row">
                <button
                  className="btn btn-primary"
                  onClick={handleSignIn}
                  disabled={working || !appleId.trim() || !password}
                >
                  {working ? "正在连接 Apple GSA…" : "登录 Apple ID"}
                </button>
              </div>
            </div>

            {twoFaPrompt && (
              <div className="card">
                <h3 className="card-title">
                  {twoFaPrompt.sms ? "输入短信 6 位双重认证验证码" : "输入受信任设备 6 位双重认证验证码"}
                </h3>
                {twoFaPrompt.last_error && <div className="error-banner">{twoFaPrompt.last_error}</div>}
                {!twoFaPrompt.unknown && (
                  <div className="row">
                    <div className="field">
                      <label>
                        {twoFaPrompt.sms
                          ? "手机短信收到的 6 位数字"
                          : "iPhone / Mac 弹窗显示的 6 位数字"}
                      </label>
                      <input
                        type="text"
                        value={twoFaCode}
                        onChange={(e) => setTwoFaCode(e.target.value)}
                        placeholder="123456"
                        maxLength={6}
                      />
                    </div>
                    <button
                      className="btn btn-primary"
                      onClick={handleVerify2fa}
                      disabled={twoFaSending || twoFaCode.trim().length !== 6}
                    >
                      {twoFaSending ? "校验中…" : "提交验证码"}
                    </button>
                  </div>
                )}
                <div className="row">
                  {!twoFaPrompt.unknown && (
                    <button
                      className="btn"
                      onClick={() => void handle2faAction({ action: "resend_code" })}
                      disabled={twoFaSending}
                    >
                      重新发送验证码
                    </button>
                  )}
                  {(twoFaPrompt.sms || twoFaPrompt.unknown) && (
                    <button
                      className="btn"
                      onClick={() => void handle2faAction({ action: "send_to_devices" })}
                      disabled={twoFaSending}
                    >
                      改用受信任设备弹窗
                    </button>
                  )}
                  {twoFaPrompt.numbers
                    .filter((n) => n.id !== twoFaPrompt.selected_number_id)
                    .map((n) => (
                      <button
                        key={n.id}
                        className="btn"
                        onClick={() => void handle2faAction({ action: "send_sms", number_id: n.id })}
                        disabled={twoFaSending}
                      >
                        改用短信验证码（{n.number_with_dial_code}）
                      </button>
                    ))}
                  <button
                    className="btn btn-danger"
                    onClick={() => void handle2faAction({ action: "abort" })}
                    disabled={twoFaSending}
                  >
                    取消登录
                  </button>
                </div>
              </div>
            )}
          </>
        )}
      </main>
    </div>
  );
}
