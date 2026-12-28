import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";

const allowChange = process.env.KWILS_ALLOW_OPENING_ANIMATION_CHANGE === "1";

const protectedFiles = [
  {
    path: "components/IntroAnimation.tsx",
    sha256: "4d86d78c010d835baf81cb4a04a554c5d3626d5a58c4d8d5cdab3af086523b92"
  },
  {
    path: "public/assets/kwils-opening.mp4",
    sha256: "3400c982e62060ae75020782913f6123852edb1102a2fb225a221c9defecb767",
    optional: true
  },
  {
    path: "public/assets/kwils-signature.mp4",
    sha256: "3400c982e62060ae75020782913f6123852edb1102a2fb225a221c9defecb767",
    optional: true
  },
  {
    path: "public/assets/kwils-signature-poster.png",
    sha256: "e85b212fbd4f06b4205923b7860e730c352bc6f06f3087c269156dd519608464",
    optional: true
  },
  {
    path: "assets/kwils-signature.mp4",
    sha256: "3400c982e62060ae75020782913f6123852edb1102a2fb225a221c9defecb767",
    optional: true
  },
  {
    path: "assets/kwils-signature-poster.png",
    sha256: "e85b212fbd4f06b4205923b7860e730c352bc6f06f3087c269156dd519608464",
    optional: true
  }
];

const protectedCssBlock = {
  path: "app/globals.css",
  start: "/* ╔══════════════════════════════════════════════════════════════════╗\n   ║  ⛔ PROTECTED: Opening Animation Styles",
  end: "/* ╔══════════════════════════════════════════════════════════════════╗\n   ║  ⛔ END PROTECTED: Opening Animation Styles",
  sha256: "6ed1119053ee9599885a802b54dab7c1deb61bcf6bc6a2aa0e0f91b391ae822a"
};

function sha256(value) {
  return createHash("sha256").update(value).digest("hex");
}

function fail(message) {
  console.error(`\n[Kwils opening protection] ${message}`);
  console.error("Opening animation is locked at the highest project permission level.");
  console.error("Only proceed when the user explicitly says: 修改开场动画.");
  console.error("For an approved opening-animation task, run with KWILS_ALLOW_OPENING_ANIMATION_CHANGE=1 and update this guard's hashes after review.\n");
  process.exit(1);
}

for (const file of protectedFiles) {
  if (!existsSync(file.path)) {
    if (file.optional) continue;
    fail(`Missing protected file: ${file.path}`);
  }

  const actual = sha256(readFileSync(file.path));
  if (actual !== file.sha256 && !allowChange) {
    fail(`Protected file changed: ${file.path}\nExpected: ${file.sha256}\nActual:   ${actual}`);
  }
}

if (!existsSync(protectedCssBlock.path)) {
  fail(`Missing protected CSS file: ${protectedCssBlock.path}`);
}

const css = readFileSync(protectedCssBlock.path, "utf8");
const startIndex = css.indexOf(protectedCssBlock.start);
if (startIndex === -1) {
  fail("Opening animation CSS start marker is missing.");
}

const endMarkerIndex = css.indexOf(protectedCssBlock.end, startIndex);
if (endMarkerIndex === -1) {
  fail("Opening animation CSS end marker is missing.");
}

const endIndex = css.indexOf("*/", endMarkerIndex);
if (endIndex === -1) {
  fail("Opening animation CSS end marker is malformed.");
}

const block = css.slice(startIndex, endIndex + 2);
const cssHash = sha256(block);
if (cssHash !== protectedCssBlock.sha256 && !allowChange) {
  fail(`Protected opening CSS block changed.\nExpected: ${protectedCssBlock.sha256}\nActual:   ${cssHash}`);
}

console.log("[Kwils opening protection] OK: opening animation guard passed.");

