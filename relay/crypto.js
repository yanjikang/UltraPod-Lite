import { createCipheriv, createHash, randomBytes } from 'node:crypto';

// 网易云 weapi 协议常量（社区公开协议行为，非官方 SDK）
const NETEASE_PRESET_KEY = '0CoJUm6Qyw8W8jud';
const NETEASE_IV = '0102030405060708';
const NETEASE_RSA_EXPONENT = 65537n;
const NETEASE_RSA_MODULUS =
  '00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa' +
  '76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46' +
  'bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7';

const QQ_SIGN_NONCE = 'CJBPACrRuNy7';
const QQ_SIGN_PREFIX = 'zza';
const QQ_SIGN_ALPHABET = 'abcdefghijklmnopqrstuvwxyz0123456789';

function aes128CbcBase64(text, key, iv) {
  const cipher = createCipheriv('aes-128-cbc', Buffer.from(key, 'utf8'), Buffer.from(iv, 'utf8'));
  return Buffer.concat([cipher.update(text, 'utf8'), cipher.final()]).toString('base64');
}

function randomSecretKey(length = 16) {
  const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  const bytes = randomBytes(length);
  return Array.from(bytes, (b) => chars[b % chars.length]).join('');
}

function modPow(base, exponent, modulus) {
  let result = 1n;
  let b = base % modulus;
  let e = exponent;
  while (e > 0n) {
    if ((e & 1n) === 1n) result = (result * b) % modulus;
    b = (b * b) % modulus;
    e >>= 1n;
  }
  return result;
}

/** 无填充 RSA 加密 secretKey 反转后的 ASCII 字节，输出 256 位十六进制 encSecKey */
export function rsaEncSecKey(secretKey) {
  const reversed = secretKey.split('').reverse().join('');
  const data = BigInt('0x' + Buffer.from(reversed, 'ascii').toString('hex'));
  const modulus = BigInt('0x' + NETEASE_RSA_MODULUS);
  if (data >= modulus) throw new Error('secretKey out of RSA modulus range');
  return modPow(data, NETEASE_RSA_EXPONENT, modulus).toString(16).padStart(256, '0');
}

/** 双层 AES-128-CBC + RSA 封装网易云 weapi 请求体 */
export function weapiEncrypt(payload, secretKey = randomSecretKey()) {
  const text = typeof payload === 'string' ? payload : JSON.stringify(payload);
  const first = aes128CbcBase64(text, NETEASE_PRESET_KEY, NETEASE_IV);
  const params = aes128CbcBase64(first, secretKey, NETEASE_IV);
  return { params, encSecKey: rsaEncSecKey(secretKey) };
}

/** 生成 QQ 音乐 CGI 请求签名：zza + 随机 10~16 位小写字母数字 + MD5(nonce + data) */
export function qqSign(data, randomPart) {
  const suffix = randomPart ?? Array.from(randomBytes(12), (b) => QQ_SIGN_ALPHABET[b % QQ_SIGN_ALPHABET.length]).join('');
  const md5 = createHash('md5').update(QQ_SIGN_NONCE + data, 'utf8').digest('hex');
  return (QQ_SIGN_PREFIX + suffix + md5).toLowerCase();
}

/** 解析 Cookie 头为键值表 */
export function parseCookie(cookieHeader) {
  const result = Object.create(null);
  if (!cookieHeader || typeof cookieHeader !== 'string') return result;
  for (const part of cookieHeader.split(';')) {
    const idx = part.indexOf('=');
    if (idx <= 0) continue;
    const key = part.slice(0, idx).trim();
    const value = part.slice(idx + 1).trim();
    if (key) result[key] = value;
  }
  return result;
}

/** 从 Set-Cookie 响应头数组提取完整 Cookie 串（保留 MUSIC_U / __csrf / NMTID 等登录态字段） */
export function collectSetCookies(setCookieHeaders) {
  const jar = new Map();
  const list = Array.isArray(setCookieHeaders) ? setCookieHeaders : [setCookieHeaders];
  for (const raw of list) {
    if (!raw || typeof raw !== 'string') continue;
    const first = raw.split(';')[0];
    const idx = first.indexOf('=');
    if (idx <= 0) continue;
    const key = first.slice(0, idx).trim();
    const value = first.slice(idx + 1).trim();
    if (value === '' || /expires=Thu, 01 Jan 1970/i.test(raw)) {
      jar.delete(key);
    } else {
      jar.set(key, value);
    }
  }
  return Array.from(jar, ([k, v]) => `${k}=${v}`).join('; ');
}

export function neteaseCsrf(cookieHeader) {
  return parseCookie(cookieHeader).__csrf ?? '';
}

/** QQ 音乐 Cookie 中的 uin 常带 o0 前缀，需还原为纯数字 QQ 号 */
export function qqUin(cookieHeader) {
  const raw = parseCookie(cookieHeader).uin ?? '';
  return raw.replace(/^o0?/i, '').replace(/\D/g, '');
}
