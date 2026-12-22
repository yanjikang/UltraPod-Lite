import { parseCookie, qqSign, qqUin } from './crypto.js';

const BASE_HEADERS = {
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
  Referer: 'https://y.qq.com/',
  Accept: 'application/json, text/plain, */*',
};

function requireSession(cookie) {
  const uin = qqUin(cookie);
  if (!uin) throw new Error('QQ 音乐 Cookie 缺少 uin 字段，请导入完整登录 Cookie');
  const parsed = parseCookie(cookie);
  if (!parsed.qm_keyst && !parsed.skey && !parsed.p_uin) {
    throw new Error('QQ 音乐 Cookie 缺少登录票据（qm_keyst / skey），请重新导入');
  }
  return { uin, cookie };
}

async function requestJson(url, options = {}) {
  const response = await fetch(url, options);
  const text = await response.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    // 部分 CGI 返回 JSONP 包裹，剥离回调名后再解析
    const start = text.indexOf('{');
    const end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw new Error(`QQ 音乐返回非 JSON 响应（HTTP ${response.status}）`);
    }
    try {
      json = JSON.parse(text.slice(start, end + 1));
    } catch {
      throw new Error('QQ 音乐响应解析失败');
    }
  }
  return json;
}

async function cgiPost(payload, cookie, uin = '0') {
  const data = JSON.stringify(payload);
  const sign = qqSign(data);
  const url = new URL('https://u.y.qq.com/cgi-bin/musics.fcg');
  url.searchParams.set('g_tk', '5381');
  url.searchParams.set('sign', sign);
  url.searchParams.set('loginUin', uin);
  url.searchParams.set('hostUin', '0');
  url.searchParams.set('format', 'json');
  url.searchParams.set('inCharset', 'utf8');
  url.searchParams.set('outCharset', 'utf-8');
  url.searchParams.set('notice', '0');
  url.searchParams.set('platform', 'yqq.json');
  url.searchParams.set('needNewCode', '0');
  url.searchParams.set('data', data);
  return requestJson(url.toString(), {
    method: 'GET',
    headers: { ...BASE_HEADERS, Cookie: cookie || '' },
  });
}

const COMM = {
  cv: 4747474,
  ct: 24,
  format: 'json',
  inCharset: 'utf-8',
  outCharset: 'utf-8',
  notice: 0,
  platform: 'yqq.json',
  needNewCode: 1,
  g_tk_new_20200303: 5381,
  g_tk: 5381,
};

function mapProfile(raw) {
  if (!raw) return null;
  return {
    userId: String(raw.uin ?? raw.creator?.uin ?? ''),
    nickname: raw.creator?.nick ?? raw.nick ?? '',
    avatarUrl: raw.creator?.imgurl ?? raw.imgurl ?? '',
    vipLevel: 0,
  };
}

export async function loginByCookie(cookie) {
  const session = requireSession(cookie);
  const { profile } = await playlists(session.cookie);
  return {
    cookie: session.cookie,
    profile: profile ?? { userId: session.uin, nickname: '', avatarUrl: '', vipLevel: 0 },
  };
}

export async function profile(cookie) {
  const session = requireSession(cookie);
  const result = await playlists(session.cookie);
  return result.profile ?? { userId: session.uin, nickname: '', avatarUrl: '', vipLevel: 0 };
}

export async function playlists(cookie) {
  const session = requireSession(cookie);
  const url = new URL('https://c6.y.qq.com/rsc/fcgi-bin/fcg_user_created_diss');
  url.searchParams.set('cv', '4747474');
  url.searchParams.set('ct', '24');
  url.searchParams.set('format', 'json');
  url.searchParams.set('inCharset', 'utf-8');
  url.searchParams.set('outCharset', 'utf-8');
  url.searchParams.set('notice', '0');
  url.searchParams.set('platform', 'yqq.json');
  url.searchParams.set('needNewCode', '1');
  url.searchParams.set('uin', session.uin);
  url.searchParams.set('g_tk', '5381');
  url.searchParams.set('hostuin', session.uin);
  url.searchParams.set('sin', '0');
  url.searchParams.set('size', '50');
  const json = await requestJson(url.toString(), {
    method: 'GET',
    headers: { ...BASE_HEADERS, Cookie: session.cookie },
  });
  if (Number(json?.code) !== 0 && json?.data?.code !== 0) {
    throw new Error(`QQ 音乐获取用户歌单失败：${json?.msg || json?.message || '登录态可能已过期'}`);
  }
  const rawList = json?.data?.disslist ?? json?.disslist ?? [];
  const list = rawList.map((item) => ({
    id: String(item.tid ?? item.dissid ?? ''),
    name: item.dissname ?? '',
    description: item.desc ?? '',
    coverUrl: item.imgurl ?? '',
    trackCount: Number(item.songnum ?? item.song_count ?? 0),
  }));
  const creator = json?.data?.creator ?? rawList[0]?.creator;
  return {
    profile: creator ? mapProfile(creator) : { userId: session.uin, nickname: '', avatarUrl: '', vipLevel: 0 },
    playlists: list,
  };
}

function albumCover(albumMid) {
  if (!albumMid) return '';
  return `https://y.qq.com/music/photo_new/T002R300x300M000${albumMid}.jpg?max_age=2592000`;
}

function mapTrack(raw, index) {
  const artists = (raw.singer ?? []).map((s) => s.name).filter(Boolean).join(' / ');
  return {
    id: String(raw.songmid ?? raw.mid ?? ''),
    title: raw.songname ?? raw.title ?? '',
    artist: artists || '未知歌手',
    album: raw.albumname ?? '',
    albumId: String(raw.albummid ?? ''),
    durationMs: Number(raw.interval ?? 0) * 1000,
    artworkUrl: albumCover(raw.albummid),
    trackNumber: index + 1,
  };
}

export async function playlistDetail(cookie, playlistId) {
  const session = requireSession(cookie);
  const json = await cgiPost({
    comm: COMM,
    req_1: {
      module: 'music.srfDissInfo.aiDissInfo',
      method: 'uniform_get_Dissinfo',
      param: { song_begin: 0, song_num: 100, disstid: String(playlistId), ctx: 1 },
    },
  }, session.cookie, session.uin);
  const res = json?.req_1;
  if (!res || (res.code !== 0 && Number(res.code) !== 0)) {
    throw new Error(`QQ 音乐获取歌单详情失败：${res?.msg || 'code=' + res?.code}`);
  }
  const data = res.data ?? {};
  const tracks = (data.songlist ?? []).map(mapTrack);
  return {
    playlist: {
      id: String(playlistId),
      name: data.dissname ?? data.title ?? '',
      description: data.desc ?? '',
      coverUrl: data.imgurl ?? '',
      trackCount: tracks.length,
    },
    tracks,
  };
}

export async function trackUrl(cookie, trackId) {
  const session = requireSession(cookie);
  const mid = String(trackId);
  const json = await cgiPost({
    comm: COMM,
    req_1: {
      module: 'music.vkey.GetVkeyServer',
      method: 'CgiGetVkey',
      param: {
        guid: '10000',
        songmid: [mid],
        songtype: [1],
        uin: session.uin,
        loginflag: 1,
        platform: 'h5',
      },
    },
  }, session.cookie, session.uin);
  const data = json?.req_1?.data ?? {};
  const info = (data.midurlinfo ?? [])[0];
  const host = (data.sip ?? [])[0] ?? '';
  if (!info?.purl || info.purl === '') {
    return {
      url: '',
      available: false,
      reason: '当前账号/音源无法获取播放地址（可能受会员或版权限制）',
    };
  }
  return {
    url: host + info.purl,
    available: true,
    level: 'standard',
  };
}

export async function lyric(cookie, trackId) {
  requireSession(cookie);
  const url = new URL('https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg');
  url.searchParams.set('songmid', String(trackId));
  url.searchParams.set('format', 'json');
  url.searchParams.set('platform', 'yqq.json');
  url.searchParams.set('nobase64', '0');
  const json = await requestJson(url.toString(), {
    method: 'GET',
    headers: { ...BASE_HEADERS, Cookie: cookie },
  });
  const raw = json?.lyric ?? '';
  let lrc = '';
  if (raw) {
    try {
      lrc = Buffer.from(raw, 'base64').toString('utf8');
    } catch {
      lrc = raw;
    }
  }
  return { lrc };
}
