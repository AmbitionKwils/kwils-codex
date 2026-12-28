#!/usr/bin/env node
import path from "node:path";
import { fileURLToPath } from "node:url";

import {
  createProductionChainRun,
  resumeProductionChainRun,
} from "../lib/media/production-chain-runner.mjs";

function parseArgs(argv) {
  const args = { operator: "待填写", resume: "", runsRoot: process.cwd() };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--operator") args.operator = argv[++i] || args.operator;
    else if (arg === "--resume") args.resume = argv[++i] || "";
    else if (arg === "--runs-root") args.runsRoot = argv[++i] || args.runsRoot;
    else if (arg === "--help" || arg === "-h") args.help = true;
  }
  return args;
}

function usage() {
  return [
    "Kwils Production Chain QA",
    "",
    "Usage:",
    "  npm run production-chain:qa -- --operator <name>",
    "  npm run production-chain:qa -- --resume <runDir> --operator <name>",
    "",
    "The command writes SUMMARY.md and SUMMARY.json under runs/production-chain/<timestamp>/.",
    "Add the required evidence files to that folder, then run --resume to regenerate the summary.",
  ].join("\n");
}

const args = parseArgs(process.argv.slice(2));
if (args.help) {
  console.log(usage());
  process.exit(0);
}

const result = args.resume
  ? await resumeProductionChainRun({ runDir: path.resolve(args.resume), operator: args.operator })
  : await createProductionChainRun({ runsRoot: path.resolve(args.runsRoot), operator: args.operator });

const pass = result.summary.items.filter((item) => item.status === "PASS").length;
const manual = result.summary.items.filter((item) => item.status === "MANUAL").length;
const blocked = result.summary.items.filter((item) => item.status === "BLOCKED").length;
const relativeRunDir = path.relative(process.cwd(), result.runDir) || ".";

console.log("Kwils Production Chain QA summary generated.");
console.log(`Run directory: ${relativeRunDir}`);
console.log(`Status: ${result.summary.status}`);
console.log(`Evidence: PASS=${pass} MANUAL=${manual} BLOCKED=${blocked}`);
console.log(`Summary: ${path.join(relativeRunDir, "SUMMARY.md")}`);
console.log("");
console.log("Next: add the 8 required evidence files to the run directory, then run with --resume.");

export const __filename = fileURLToPath(import.meta.url);
