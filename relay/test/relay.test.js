import { after, before, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  collectSetCookies,
  neteaseCsrf,
  parseCookie,
  qqSign,
  qqUin,
  rsaEncSecKey,
  weapiEncrypt,
} from '../crypto.js';
import { createRelayServer } from '../server.js';

describe('crypto primitives', () => {
  it('weapiEncrypt produces deterministic base64 params and 256-hex encSecKey', () => {
    const fixedKey = 'TA3YiYCfY2dDJQgg';
    const a = weapiEncrypt({ csrf_token: '', phone: '13800138000' }, fixedKey);
    const b = weapiEncrypt({ csrf_token: '', phone: '13800138000' }, fixedKey);
    assert.equal(a.params, b.params);
    assert.equal(a.encSecKey, b.encSecKey);
    assert.match(a.params, /^[A-Za-z0-9+/]+=*$/);
    assert.match(a.encSecKey, /^[0-9a-f]{256}$/);
  });

  it('rsaEncSecKey matches published reference vector for static secretKey', () => {
    const known = '84ca47bca10bad09a6b04c5c927ef077d9b9f1e37098aa3eac6ea70eb59df0aa28b691b7e75e4f1f9831754919ea784c8f74fbfadf2898b0be17849fd656060162857830e241aba44991601f137624094c114ea8d17bce815b0cd4e5b8e2fbaba978c6d1d14dc3d1faf852bdd28818031ccdaaa13a6018e1024e2aae98844210';
    assert.equal(rsaEncSecKey('TA3YiYCfY2dDJQgg'), known);
  });

  it('qqSign returns zza prefix + random + 32-char md5', () => {
    const sign = qqSign('{"comm":{"ct":24}}', 'abcd1234efgh');
    assert.equal(sign.length, 3 + 12 + 32);
    assert.ok(sign.startsWith('zzaabcd1234efgh'));
    assert.match(sign.slice(15), /^[0-9a-f]{32}$/);
  });

  it('parses cookies, csrf and QQ uin correctly', () => {
    const cookie = 'MUSIC_U=abc123; __csrf=token42; uin=o0123456789; qm_keyst=KEY';
    assert.equal(parseCookie(cookie).MUSIC_U, 'abc123');
    assert.equal(neteaseCsrf(cookie), 'token42');
    assert.equal(qqUin(cookie), '123456789');
    assert.equal(collectSetCookies(['MUSIC_U=fresh; Path=/; HttpOnly', '__csrf=csrf7; Path=/']), 'MUSIC_U=fresh; __csrf=csrf7');
  });
});

describe('relay HTTP contract', () => {
  let server;
  let base;
  const calls = [];
  const provider = {
    async sendSmsCaptcha(payload) {
      calls.push(['send', payload]);
      return { sent: true };
    },
    async loginBySms(phone, captcha) {
      calls.push(['sms', phone, captcha]);
      return { cookie: 'MUSIC_U=ok; __csrf=c1', profile: { userId: '7', nickname: 'Tester' } };
    },
    async loginByCookie(cookie) {
      calls.push(['cookie', cookie]);
      return { cookie, profile: { userId: '7', nickname: 'Tester' } };
    },
    async profile(cookie) {
      calls.push(['profile', cookie]);
      return { userId: '7', nickname: 'Tester' };
    },
    async playlists(cookie) {
      calls.push(['playlists', cookie]);
      return { playlists: [{ id: 'p1', name: '我喜欢的音乐' }] };
    },
    async playlistDetail(cookie, id) {
      calls.push(['detail', cookie, id]);
      return { playlist: { id, name: '我喜欢的音乐' }, tracks: [{ id: 't1', title: 'Song' }] };
    },
    async trackUrl(cookie, id) {
      calls.push(['url', cookie, id]);
      return { url: 'https://example.invalid/a.m4a', available: true };
    },
    async lyric(cookie, id) {
      calls.push(['lyric', cookie, id]);
      return { lrc: '[00:00.00]Song' };
    },
  };

  before(async () => {
    server = createRelayServer({ netease: provider });
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    base = `http://127.0.0.1:${server.address().port}`;
  });

  after(async () => {
    await new Promise((resolve) => server.close(resolve));
  });

  it('answers health check and CORS preflight', async () => {
    const health = await fetch(`${base}/health`);
    assert.equal(health.status, 200);
    assert.deepEqual(await health.json(), { ok: true, service: 'ultrapod-relay', version: '1.0.0', sources: ['netease'] });
    const preflight = await fetch(`${base}/api/netease/playlists`, { method: 'OPTIONS' });
    assert.equal(preflight.status, 204);
    assert.equal(preflight.headers.get('access-control-allow-origin'), '*');
  });

  it('dispatches auth, catalog and playback routes with X-Relay-Cookie', async () => {
    const cookie = 'MUSIC_U=secret; __csrf=c1';
    const send = await fetch(`${base}/api/netease/auth/sms/send`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ phone: '13800138000' }),
    });
    assert.equal((await send.json()).sent, true);

    const login = await fetch(`${base}/api/netease/auth/sms/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ phone: '13800138000', captcha: '1234' }),
    });
    assert.equal((await login.json()).cookie, 'MUSIC_U=ok; __csrf=c1');

    const headers = { 'X-Relay-Cookie': cookie };
    const playlists = await (await fetch(`${base}/api/netease/playlists`, { headers })).json();
    assert.equal(playlists.playlists[0].id, 'p1');
    const detail = await (await fetch(`${base}/api/netease/playlist/p1`, { headers })).json();
    assert.equal(detail.tracks[0].id, 't1');
    const url = await (await fetch(`${base}/api/netease/track/t1/url`, { headers })).json();
    assert.equal(url.available, true);
    const lrc = await (await fetch(`${base}/api/netease/track/t1/lyric`, { headers })).json();
    assert.equal(lrc.lrc, '[00:00.00]Song');
    assert.ok(calls.some((c) => c[0] === 'playlists' && c[1] === cookie));
  });

  it('rejects unsupported sources and unknown routes', async () => {
    const bad = await fetch(`${base}/api/spotify/playlists`);
    assert.equal(bad.status, 400);
    assert.equal((await bad.json()).ok, false);
    const missing = await fetch(`${base}/api/netease/unknown`);
    assert.equal(missing.status, 404);
  });
});
