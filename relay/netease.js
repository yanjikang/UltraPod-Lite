import { collectSetCookies, neteaseCsrf, weapiEncrypt } from './crypto.js';

const BASE_HEADERS = {
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
  Referer: 'https://music.163.com/',
  Origin: 'https://music.163.com',
  Accept: 'application/json, text/plain, */*',
};

const DEVICE_COOKIE = 'os=pc; osver=Windows-10; appver=8.9.70; channel=netease; WEVNSM=1.0.0;';

function mergeCookie(base, extra) {
  return [base, extra].filter(Boolean).join('; ');
}

function setCookieHeaders(headers) {
  if (typeof headers.getSetCookie === 'function') return headers.getSetCookie();
  const single = headers.get('set-cookie');
  return single ? single.split(/,(?=\s*[^;]+?=)/) : [];
}

async function requestJson(url, options = {}) {
  const response = await fetch(url, options);
  const text = await response.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    throw new Error(`网易云返回非 JSON 响应（HTTP ${response.status}）`);
  }
  return { json, setCookie: collectSetCookies(setCookieHeaders(response.headers)) };
}

async function weapi(path, payload, cookie = '') {
  const csrf = neteaseCsrf(cookie);
  const body = new URLSearchParams(weapiEncrypt({ ...payload, csrf_token: csrf }));
  const url = `https://music.163.com/weapi/${path}?csrf_token=${encodeURIComponent(csrf)}`;
  return requestJson(url, {
    method: 'POST',
    headers: {
      ...BASE_HEADERS,
      'Content-Type': 'application/x-www-form-urlencoded',
      Cookie: mergeCookie(DEVICE_COOKIE, cookie),
    },
    body,
  });
}

async function apiGet(path, cookie = '') {
  return requestJson(`https://music.163.com${path}`, {
    method: 'GET',
    headers: { ...BASE_HEADERS, Cookie: mergeCookie(DEVICE_COOKIE, cookie) },
  });
}

function assertOk(json, context) {
  const code = Number(json?.code);
  if (code !== 200 && code !== 201) {
    const message = json?.msg || json?.message || `code=${code}`;
    throw new Error(`网易云 ${context} 失败：${message}`);
  }
}

function mapProfile(raw) {
  if (!raw) return null;
  return {
    userId: String(raw.userId ?? raw.id ?? ''),
    nickname: raw.nickname ?? '',
    avatarUrl: raw.avatarUrl ?? '',
    vipLevel: raw.vipLevel ?? 0,
  };
}

async function fetchAccount(cookie) {
  const { json } = await weapi('w/nuser/account/get', {}, cookie);
  assertOk(json, '获取账号信息');
  return mapProfile(json.profile ?? json.account);
}

export async function sendSmsCaptcha(phone) {
  if (!/^\d{11}$/.test(phone)) throw new Error('请输入 11 位中国大陆手机号');
  const { json } = await weapi('sms/captcha/sent', { cellphone: phone, ctcode: '86' });
  assertOk(json, '发送验证码');
  return { sent: true };
}

export async function loginBySms(phone, captcha) {
  if (!/^\d{11}$/.test(phone)) throw new Error('请输入 11 位中国大陆手机号');
  if (!/^\d{4,8}$/.test(String(captcha))) throw new Error('请输入短信验证码');
  const { json, setCookie } = await weapi('login/cellphone', {
    phone,
    countrycode: '86',
    captcha: String(captcha),
    rememberLogin: true,
  });
  assertOk(json, '验证码登录');
  const merged = [
    setCookie,
    json.cookie?.MUSIC_U ? `MUSIC_U=${json.cookie.MUSIC_U}` : '',
    json.csrf_token ? `__csrf=${json.csrf_token}` : '',
  ].filter(Boolean).join('; ');
  const cookie = mergeCookie(DEVICE_COOKIE, collectSetCookies(merged));
  return { cookie, profile: mapProfile(json.profile) };
}

export async function loginByCookie(cookie) {
  let normalized = String(cookie ?? '').trim().replace(/[\r\n]+/g, '');
  if ((normalized.startsWith('"') && normalized.endsWith('"')) ||
      (normalized.startsWith("'") && normalized.endsWith("'"))) {
    normalized = normalized.slice(1, -1).trim();
  }
  if (normalized && !normalized.includes('MUSIC_U=') && !normalized.includes('=') && !normalized.includes(';') && normalized.length >= 32) {
    normalized = `MUSIC_U=${normalized}`;
  }
  if (!normalized || !normalized.includes('MUSIC_U=')) {
    throw new Error('请输入完整的 MUSIC_U 值或包含 MUSIC_U= 的 Cookie');
  }
  const profile = await fetchAccount(normalized);
  return { cookie: normalized, profile };
}

export async function profile(cookie) {
  return fetchAccount(cookie);
}

export async function playlists(cookie) {
  let info = await fetchAccount(cookie);
  if (!info?.userId) throw new Error('无法获取当前登录用户 ID，请重新登录');
  const { json } = await weapi('user/playlist', {
    uid: info.userId,
    offset: 0,
    limit: 100,
    includeMusicList: false,
  });
  assertOk(json, '获取用户歌单');
  const list = (json.playlist ?? []).map((item) => ({
    id: String(item.id),
    name: item.name ?? '',
    description: item.description ?? '',
    coverUrl: item.coverImgUrl ?? '',
    trackCount: Number(item.trackCount ?? 0),
  }));
  return { profile: info, playlists: list };
}

function mapTrack(raw, index) {
  const artists = (raw.ar ?? raw.artists ?? []).map((a) => a.name).filter(Boolean).join(' / ');
  const album = raw.al ?? raw.album ?? {};
  return {
    id: String(raw.id),
    title: raw.name ?? '',
    artist: artists || '未知歌手',
    album: album.name ?? '',
    albumId: String(album.id ?? ''),
    durationMs: Number(raw.dt ?? raw.duration ?? 0),
    artworkUrl: album.picUrl ?? '',
    trackNumber: index + 1,
  };
}

export async function playlistDetail(cookie, playlistId) {
  if (!/^\d+$/.test(String(playlistId))) throw new Error('无效歌单 ID');
  const { json } = await apiGet(`/api/v6/playlist/detail?id=${encodeURIComponent(playlistId)}&n=100`, cookie);
  assertOk(json, '获取歌单详情');
  const result = json.result ?? {};
  const tracks = (result.tracks ?? []).map(mapTrack);
  return {
    playlist: {
      id: String(playlistId),
      name: result.name ?? '',
      description: result.description ?? '',
      coverUrl: result.coverImgUrl ?? '',
      trackCount: tracks.length,
    },
    tracks,
  };
}

export async function trackUrl(cookie, trackId) {
  if (!/^\d+$/.test(String(trackId))) throw new Error('无效歌曲 ID');
  const { json } = await weapi('song/enhance/player/url/v1', {
    ids: JSON.stringify([Number(trackId)]),
    level: 'exhigh',
    encodeType: 'aac',
    imme: true,
  }, cookie);
  assertOk(json, '获取播放地址');
  const item = (json.data ?? [])[0];
  if (!item?.url) {
    return {
      url: '',
      available: false,
      reason: item?.code === -404 ? '歌曲下架或无版权' : '当前账号/网络环境无法获取播放地址（可能受会员或风控限制）',
    };
  }
  return { url: item.url, available: true, level: item.level ?? 'exhigh' };
}

export async function lyric(cookie, trackId) {
  if (!/^\d+$/.test(String(trackId))) throw new Error('无效歌曲 ID');
  const { json } = await apiGet(`/api/song/lyric?id=${encodeURIComponent(trackId)}&lv=1&kv=1&tv=-1`, cookie);
  assertOk(json, '获取歌词');
  return { lrc: json.lrc?.lyric ?? '' };
}
