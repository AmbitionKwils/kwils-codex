import { createHash, createHmac, randomBytes, timingSafeEqual } from "node:crypto";

export class GatewaySecurity {
  private readonly signingSecret = randomBytes(32);
  private readonly tokenHashes = new Map<string, number>();

  constructor(
    private readonly pairingCode: string,
    private readonly tokenLifetimeSeconds = 30 * 24 * 60 * 60,
  ) {}

  issueToken(code: string): string | null {
    if (!safeEqual(code, this.pairingCode)) return null;
    const token = randomBytes(32).toString("base64url");
    this.tokenHashes.set(hash(token), Date.now() + this.tokenLifetimeSeconds * 1000);
    return token;
  }

  isAuthorized(header: string | undefined): boolean {
    const token = header?.startsWith("Bearer ") ? header.slice(7) : "";
    if (!token) return false;
    const tokenHash = hash(token);
    const expiresAt = this.tokenHashes.get(tokenHash);
    if (!expiresAt || expiresAt <= Date.now()) {
      this.tokenHashes.delete(tokenHash);
      return false;
    }
    return true;
  }

  signPath(pathname: string, expiresAtSeconds: number): string {
    return createHmac("sha256", this.signingSecret)
      .update(`${pathname}\n${expiresAtSeconds}`)
      .digest("base64url");
  }

  verifyPath(pathname: string, expiresAt: string | null, signature: string | null): boolean {
    const expiresAtSeconds = Number(expiresAt);
    if (!Number.isSafeInteger(expiresAtSeconds) || expiresAtSeconds <= Math.floor(Date.now() / 1000)) return false;
    if (!signature) return false;
    return safeEqual(signature, this.signPath(pathname, expiresAtSeconds));
  }
}

function hash(value: string): string {
  return createHash("sha256").update(value).digest("hex");
}

function safeEqual(left: string, right: string): boolean {
  const a = Buffer.from(left);
  const b = Buffer.from(right);
  return a.length === b.length && timingSafeEqual(a, b);
}
