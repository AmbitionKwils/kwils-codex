export function redactSmokeEvidenceSecrets(value, secrets = []) {
  let text = String(value ?? "");
  for (const secret of secrets) {
    if (secret) text = text.split(String(secret)).join("<redacted-secret>");
  }
  return text
    .replace(/Authorization:\s*Bearer\s+[A-Za-z0-9._-]{8,}/gi, "Authorization: Bearer <redacted>")
    .replace(/\bBearer\s+[A-Za-z0-9._-]{8,}/g, "Bearer <redacted>")
    .replace(/\bsk-[A-Za-z0-9_-]{8,}/g, "sk-<redacted>")
    .replace(/x-admin-token:\s*[A-Za-z0-9._-]{8,}/gi, "x-admin-token: <redacted>")
    .replace(/\beyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}/g, "<redacted-jwt>");
}
