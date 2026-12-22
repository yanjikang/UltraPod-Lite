import { useEffect, useState } from "react";
import {
  api,
  type ConnectedDevice,
  type InstallerConfig,
  type IpaMetadata,
  type KeeperDeviceResult,
  type ProgressEvent,
  type StatusSnapshot,
} from "./api";

type Tab = "install" | "devices" | "account";

function daysLeft(isoDate: string): number {
  const diffMs = new Date(isoDate).getTime() - Date.now();
  return Math.floor(diffMs / 86_400_000);
}

export function App() {
  const [tab, setTab] = useState<Tab>("install");
  const [status, setStatus] = useState<StatusSnapshot | null>(null);
  const [devices, setDevices] = useState<ConnectedDevice[]>([]);
  const [selectedUdid, setSelectedUdid] = useState<string>("");
  const [ipa, setIpa] = useState<IpaMetadata | null>(null);
  const [approveCertReplace, setApproveCertReplace] = useState(false);
  const [enableWifi, setEnableWifi] = useState(true);
  const [progress, setProgress] = useState<ProgressEvent | null>(null);
  const [working, setWorking] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState<string | null>(null);
  const [keeperResults, setKeeperResults] = useState<KeeperDeviceResult[]>([]);

  // Account form state
  const [appleId, setAppleId] = useState("");
  const [password, setPassword] = useState("");
  const [savePassword, setSavePassword] = useState(true);
  const [twoFaCode, setTwoFaCode] = useState("");

  // Settings form state
  const [anisetteUrl, setAnisetteUrl] = useState("");
  const [githubRepo, setGithubRepo] = useState("");
  const [autoRenew, setAutoRenew] = useState(true);

  const refreshStatus = async () => {
    try {
      const s = await api.getStatus();
      setStatus(s);
      setAnisetteUrl(s.config.anisette_url);
      setGithubRepo(s.config.github_repo ?? "");
      setAutoRenew(s.config.auto_renew_enabled);
      if (!ipa && s.config.last_local_ipa) {
        try {
          const meta = await api.inspectLocalIpa(s.config.last_local_ipa);
          setIpa(meta);
        } catch {
          // Ignore stale cached local path
        }
      }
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
        setIpa(meta);
        setInfo(`已加载本地 IPA：${meta.display_name} v${meta.short_version}`);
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
      setIpa(meta);
      setInfo(`已从 GitHub Releases 下载并校验 SHA-256：${meta.display_name} v${meta.short_version}`);
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    } finally {
      setWorking(false);
    }
  };

  const handleInstall = async () => {
    if (!selectedUdid || !ipa) return;
    setError(null);
    setInfo(null);
    setWorking(true);
    try {
      const rec = await api.installUltrapod(selectedUdid, ipa.path, approveCertReplace, enableWifi);
      setInfo(`已成功安装到 ${rec.name}（Bundle ID: ${rec.bundle_id}）`);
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
      const res = await api.renewNow(ipa?.path);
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
    setWorking(true);
    try {
      const resp = await api.signInAppleId(appleId, password, savePassword);
      setPassword("");
      if (resp.needs_2fa) {
        setInfo("Apple 已发送 6 位双重认证验证码，请在下方输入完成登录。");
      } else {
        setInfo("Apple ID 登录成功。");
      }
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    } finally {
      setWorking(false);
    }
  };

  const handleVerify2fa = async () => {
    setError(null);
    setInfo(null);
    setWorking(true);
    try {
      await api.submit2faCode(twoFaCode);
      setTwoFaCode("");
      setInfo("双重认证完成，已建立有效会话。");
      await refreshStatus();
    } catch (e) {
      setError(String(e));
    } finally {
      setWorking(false);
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
            <p>iOS 自签与 7 天续签</p>
          </div>
        </div>

        <button
          className={`nav-btn ${tab === "install" ? "active" : ""}`}
          onClick={() => setTab("install")}
        >
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M12 3v12m0 0l-4-4m4 4l4-4M4 17v2a2 2 0 002 2h12a2 2 0 002-2v-2" />
          </svg>
          安装 UltraPod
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
            账号：{" "}
            <span className={account?.signed_in ? "badge badge-ok" : "badge"}>
              {account?.signed_in ? account.apple_id_masked : "未登录"}
            </span>
          </div>
          <div>关窗后自动缩入系统托盘常驻</div>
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
                <h2>安装 UltraPod-Lite</h2>
                <p>选择本地未签名 .ipa 或从 GitHub Releases 拉取，签名后推送到已连接的 iPhone。</p>
              </div>
              <button className="btn" onClick={refreshDevices} disabled={working}>
                刷新设备
              </button>
            </div>

            {status?.free_limits_notice && <div className="notice">{status.free_limits_notice}</div>}

            <div className="card">
              <h3 className="card-title">1. 选择未签名 IPA</h3>
              <div className="row">
                <button className="btn" onClick={handlePickIpa} disabled={working}>
                  选择本地 .ipa 文件
                </button>
                <button className="btn" onClick={handleDownloadRelease} disabled={working || !githubRepo}>
                  拉取最新 GitHub Release
                </button>
              </div>
              {ipa ? (
                <div className="kv-grid">
                  <div>
                    <div className="kv-label">应用与版本</div>
                    <div>
                      {ipa.display_name} v{ipa.short_version} ({ipa.build_version})
                    </div>
                  </div>
                  <div>
                    <div className="kv-label">原始 Bundle ID</div>
                    <div className="mono">{ipa.bundle_id}</div>
                  </div>
                  <div>
                    <div className="kv-label">文件 SHA-256</div>
                    <div className="mono">{ipa.sha256.slice(0, 24)}…</div>
                  </div>
                  <div>
                    <div className="kv-label">大小</div>
                    <div>{(ipa.size_bytes / (1024 * 1024)).toFixed(2)} MB</div>
                  </div>
                </div>
              ) : (
                <div className="mono">尚未选择 .ipa（支持由 .github/workflows/build-ios-ipa.yml 构建的未签名包）</div>
              )}
            </div>

            <div className="card">
              <h3 className="card-title">2. 目标 iPhone 与签名选项</h3>
              <div className="field">
                <label>已连接设备（USB / 局域网 Wi-Fi）</label>
                <select
                  value={selectedUdid}
                  onChange={(e) => setSelectedUdid(e.target.value)}
                  disabled={devices.length === 0}
                >
                  {devices.length === 0 ? (
                    <option value="">未检测到 iPhone（请通过 USB 连接并在手机上点「信任」）</option>
                  ) : (
                    devices.map((d) => (
                      <option key={d.udid} value={d.udid}>
                        {d.name} · {d.connection_type.toUpperCase()} {d.ios_version ? `· iOS ${d.ios_version}` : ""}
                      </option>
                    ))
                  )}
                </select>
              </div>

              <label className="checkbox-row">
                <input
                  type="checkbox"
                  checked={enableWifi}
                  onChange={(e) => setEnableWifi(e.target.checked)}
                />
                首次 USB 安装时开启 Wi-Fi 同步（用于后续 7 天免插线自动续签）
              </label>

              <label className="checkbox-row">
                <input
                  type="checkbox"
                  checked={approveCertReplace}
                  onChange={(e) => setApproveCertReplace(e.target.checked)}
                />
                明确允许在开发证书名额已满时撤销旧开发证书并重新签发
              </label>

              <div className="row">
                <button
                  className="btn btn-primary"
                  onClick={handleInstall}
                  disabled={working || !selectedUdid || !ipa || !account?.signed_in}
                >
                  {working ? "正在签名与安装…" : "签名并安装到 iPhone"}
                </button>
                {!account?.signed_in && (
                  <button className="btn" onClick={() => setTab("account")}>
                    先去登录 Apple ID
                  </button>
                )}
              </div>
            </div>
          </>
        )}

        {tab === "devices" && (
          <>
            <div className="page-header">
              <div>
                <h2>设备与 7 天自动续签</h2>
                <p>托盘守护每 6 小时检查一次 phones.json，到期前 ≤ 2 天且满足安全守卫时无人值守续签。</p>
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
              <h3 className="card-title">已纳管设备 ({status?.tracked_devices.length ?? 0})</h3>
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
                          {d.bundle_id} · v{d.app_version}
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
                <div className="mono">暂无已安装的设备记录，完成首次安装后会自动纳入 7 天续签守护。</div>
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
              <h3 className="card-title">续签与中继源配置</h3>
              <div className="row">
                <div className="field">
                  <label>Anisette v3 服务地址（支持自建 https:// 或 localhost）</label>
                  <input
                    type="text"
                    value={anisetteUrl}
                    onChange={(e) => setAnisetteUrl(e.target.value)}
                    placeholder="https://ani.sidestore.io"
                  />
                </div>
                <div className="field">
                  <label>GitHub Releases 仓库（owner/repo，用于拉取未签名 IPA）</label>
                  <input
                    type="text"
                    value={githubRepo}
                    onChange={(e) => setGithubRepo(e.target.value)}
                    placeholder="owner/UltraPod-Lite"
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

            {account?.pending_2fa && (
              <div className="card">
                <h3 className="card-title">输入 6 位双重认证（2FA）验证码</h3>
                <div className="row">
                  <div className="field">
                    <label>受信任设备收到的 6 位数字</label>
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
                    disabled={working || twoFaCode.trim().length !== 6}
                  >
                    提交验证码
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
