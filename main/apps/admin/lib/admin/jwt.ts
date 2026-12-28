// 轻量 HS256 JWT(基于 Web Crypto,Edge 中间件与 Node Route Handler 通用)。
// 无第三方依赖,避免给营销站引入额外包。

const encoder = new TextEncoder();
const decoder = new TextDecoder();

function bytesToBase64Url(bytes: Uint8Array): string {
  let bin = "";
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function base64UrlToBytes(input: string): Uint8Array {
  let s = input.replace(/-/g, "+").replace(/_/g, "/");
  const pad = s.length % 4;
  if (pad) s += "=".repeat(4 - pad);
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function strToBase64Url(str: string): string {
  return bytesToBase64Url(encoder.encode(str));
}

// 复制成一个确定的 ArrayBuffer,规避 Uint8Array<ArrayBufferLike> 与 BufferSource 的类型不匹配
function ab(u: Uint8Array): ArrayBuffer {
  const out = new ArrayBuffer(u.byteLength);
  new Uint8Array(out).set(u);
  return out;
}

async function hmacKey(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    ab(encoder.encode(secret)),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  );
}

export interface AdminClaims {
  sub: string; // email
  name: string;
  role: string;
  iat: number;
  exp: number;
}

export async function signJWT(
  payload: Pick<AdminClaims, "sub" | "name" | "role">,
  secret: string,
  expSeconds = 60 * 60 * 8
): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = strToBase64Url(JSON.stringify({ alg: "HS256", typ: "JWT" }));
  const body = strToBase64Url(
    JSON.stringify({ ...payload, iat: now, exp: now + expSeconds })
  );
  const data = `${header}.${body}`;
  const key = await hmacKey(secret);
  const sig = await crypto.subtle.sign("HMAC", key, ab(encoder.encode(data)));
  return `${data}.${bytesToBase64Url(new Uint8Array(sig))}`;
}

export async function verifyJWT(
  token: string,
  secret: string
): Promise<AdminClaims | null> {
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  const [header, body, sig] = parts;
  const data = `${header}.${body}`;
  const key = await hmacKey(secret);
  let valid = false;
  try {
    valid = await crypto.subtle.verify(
      "HMAC",
      key,
      ab(base64UrlToBytes(sig)),
      ab(encoder.encode(data))
    );
  } catch {
    return null;
  }
  if (!valid) return null;
  try {
    const claims = JSON.parse(decoder.decode(base64UrlToBytes(body))) as AdminClaims;
    if (typeof claims.exp !== "number" || claims.exp < Math.floor(Date.now() / 1000)) {
      return null;
    }
    return claims;
  } catch {
    return null;
  }
}
