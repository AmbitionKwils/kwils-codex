import { createHmac, randomBytes, randomUUID, scrypt as scryptCallback, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";
import { AppError } from "../errors/app-error.js";

const scrypt = promisify(scryptCallback);

export type AuthUser = {
  id: string;
};

type TokenPayload = AuthUser & {
  exp: number;
};

export class AuthService {
  constructor(
    private readonly secret: string,
    private readonly expiresInSeconds: number
  ) {}

  async hashPassword(password: string): Promise<string> {
    const salt = randomBytes(16).toString("hex");
    const derivedKey = await scrypt(password, salt, 64) as Buffer;
    return `${salt}.${derivedKey.toString("hex")}`;
  }

  async verifyPassword(password: string, storedValue: string): Promise<boolean> {
    const [salt, storedHash] = storedValue.split(".");
    if (!salt || !storedHash) {
      return false;
    }
    const derivedKey = await scrypt(password, salt, 64) as Buffer;
    const actual = Buffer.from(derivedKey.toString("hex"), "utf8");
    const expected = Buffer.from(storedHash, "utf8");
    return actual.length === expected.length && timingSafeEqual(actual, expected);
  }

  issueToken(user: AuthUser): string {
    const header = encode({ alg: "HS256", typ: "JWT" });
    const payload = encode({
      id: user.id,
      exp: Math.floor(Date.now() / 1000) + this.expiresInSeconds
    });
    const signature = this.sign(`${header}.${payload}`);
    return `${header}.${payload}.${signature}`;
  }

  verifyToken(token: string): AuthUser {
    const [header, payload, signature] = token.split(".");
    if (!header || !payload || !signature) {
      throw unauthorized();
    }
    const expected = Buffer.from(this.sign(`${header}.${payload}`), "utf8");
    const actual = Buffer.from(signature, "utf8");
    if (expected.length !== actual.length || !timingSafeEqual(expected, actual)) {
      throw unauthorized();
    }

    try {
      const value = JSON.parse(Buffer.from(payload, "base64url").toString("utf8")) as TokenPayload;
      if (!value.id || !value.exp || value.exp <= Math.floor(Date.now() / 1000)) {
        throw unauthorized();
      }
      return { id: value.id };
    } catch {
      throw unauthorized();
    }
  }

  makeUserId(): string {
    return randomUUID();
  }

  private sign(value: string): string {
    return createHmac("sha256", this.secret).update(value).digest("base64url");
  }
}

function encode(value: object): string {
  return Buffer.from(JSON.stringify(value)).toString("base64url");
}

function unauthorized(): AppError {
  return new AppError(401, "UNAUTHORIZED", "登录状态已失效，请重新登录。");
}
