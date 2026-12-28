import { randomBytes, scryptSync } from "node:crypto";
import fs from "node:fs";

const password = fs.readFileSync(0, "utf8").replace(/\r?\n$/, "");
if (password.length < 12) {
  console.error("Password must be at least 12 characters.");
  process.exit(1);
}

const salt = randomBytes(16);
const hash = scryptSync(password, salt, 64, {
  N: 16384,
  r: 8,
  p: 1,
  maxmem: 64 * 1024 * 1024,
});

process.stdout.write(`${salt.toString("base64url")}.${hash.toString("base64url")}\n`);
