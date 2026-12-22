import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import * as netease from './netease.js';
import * as qqmusic from './qqmusic.js';

const PROVIDERS = {
  netease,
  qqMusic: qqmusic,
};

const MAX_BODY_BYTES = 64 * 1024;

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, X-Relay-Cookie',
    'Access-Control-Max-Age': '86400',
  };
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    ...corsHeaders(),
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

async function readJsonBody(req) {
  let size = 0;
  const chunks = [];
  for await (const chunk of req) {
    size += chunk.length;
    if (size > MAX_BODY_BYTES) throw new Error('请求体过大');
    chunks.push(chunk);
  }
  if (chunks.length === 0) return {};
  try {
    return JSON.parse(Buffer.concat(chunks).toString('utf8'));
  } catch {
    throw new Error('请求体不是合法 JSON');
  }
}

function providerFor(source, providers) {
  const provider = providers[source];
  if (!provider) throw Object.assign(new Error(`不支持的音源：${source}`), { status: 400 });
  return provider;
}

function cookieFrom(req, body) {
  const header = req.headers['x-relay-cookie'];
  return (Array.isArray(header) ? header[0] : header) || body?.cookie || '';
}

async function handle(req, res, providers) {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const path = url.pathname.replace(/\/+$/, '') || '/';

  if (req.method === 'OPTIONS') {
    res.writeHead(204, corsHeaders());
    res.end();
    return;
  }

  if (path === '/health' && req.method === 'GET') {
    sendJson(res, 200, { ok: true, service: 'ultrapod-relay', version: '1.0.0', sources: Object.keys(providers) });
    return;
  }

  const parts = path.split('/').filter(Boolean);
  if (parts[0] !== 'api' || parts.length < 3) {
    sendJson(res, 404, { ok: false, error: '未知接口' });
    return;
  }

  const source = parts[1];
  const body = (req.method === 'POST') ? await readJsonBody(req) : {};
  const provider = providerFor(source, providers);
  const cookie = cookieFrom(req, body);
  const tail = parts.slice(2);

  try {
    // 登录：短信验证码（仅网易云）
    if (tail[0] === 'auth' && tail[1] === 'sms' && tail[2] === 'send' && req.method === 'POST') {
      if (!provider.sendSmsCaptcha) throw Object.assign(new Error(`${source} 不支持短信验证码登录，请导入 Cookie`), { status: 400 });
      sendJson(res, 200, { ok: true, ...(await provider.sendSmsCaptcha(String(body.phone ?? ''))) });
      return;
    }
    if (tail[0] === 'auth' && tail[1] === 'sms' && tail[2] === 'login' && req.method === 'POST') {
      if (!provider.loginBySms) throw Object.assign(new Error(`${source} 不支持短信验证码登录，请导入 Cookie`), { status: 400 });
      sendJson(res, 200, { ok: true, ...(await provider.loginBySms(String(body.phone ?? ''), String(body.captcha ?? ''))) });
      return;
    }
    // 登录：Cookie 导入
    if (tail[0] === 'auth' && tail[1] === 'cookie' && req.method === 'POST') {
      const result = await provider.loginByCookie(String(body.cookie ?? '').trim());
      sendJson(res, 200, { ok: true, ...result });
      return;
    }
    // 登录态校验
    if (tail[0] === 'auth' && tail[1] === 'status' && req.method === 'GET') {
      const result = await provider.profile(cookie);
      sendJson(res, 200, { ok: true, loggedIn: true, profile: result });
      return;
    }
    // 用户歌单
    if (tail[0] === 'playlists' && req.method === 'GET') {
      sendJson(res, 200, { ok: true, ...(await provider.playlists(cookie)) });
      return;
    }
    // 歌单详情
    if (tail[0] === 'playlist' && tail[1] && req.method === 'GET') {
      sendJson(res, 200, { ok: true, ...(await provider.playlistDetail(cookie, decodeURIComponent(tail[1]))) });
      return;
    }
    // 歌曲播放地址
    if (tail[0] === 'track' && tail[1] && tail[2] === 'url' && req.method === 'GET') {
      sendJson(res, 200, { ok: true, ...(await provider.trackUrl(cookie, decodeURIComponent(tail[1]))) });
      return;
    }
    // 歌词
    if (tail[0] === 'track' && tail[1] && tail[2] === 'lyric' && req.method === 'GET') {
      sendJson(res, 200, { ok: true, ...(await provider.lyric(cookie, decodeURIComponent(tail[1]))) });
      return;
    }
    sendJson(res, 404, { ok: false, error: '未知接口' });
  } catch (error) {
    const status = error?.status ?? 502;
    sendJson(res, status, { ok: false, error: error?.message || '上游服务请求失败' });
  }
}

export function createRelayServer(providers = PROVIDERS) {
  return createServer((req, res) => {
    handle(req, res, providers).catch((error) => {
      sendJson(res, error?.status ?? 400, { ok: false, error: error?.message || '请求处理失败' });
    });
  });
}

const isDirectRun = process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href;
if (isDirectRun) {
  const port = Number(process.env.PORT ?? 30087);
  const host = process.env.HOST ?? '127.0.0.1';
  createRelayServer().listen(port, host, () => {
    console.log(`UltraPod relay listening on http://${host}:${port}`);
    console.log('Personal self-hosted use only. Credentials stay on device and this relay.');
  });
}
