"use client";

import { useState } from "react";
import { Check, Copy } from "lucide-react";

export default function ActionCommandCopy({ command }: { command: string }) {
  const [copied, setCopied] = useState(false);

  async function copyCommand() {
    try {
      await navigator.clipboard.writeText(command);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1600);
    } catch {
      setCopied(false);
    }
  }

  return (
    <button
      type="button"
      onClick={copyCommand}
      className="inline-flex items-center gap-1 rounded-lg border border-black/10 bg-white px-2 py-1 text-[10px] font-semibold text-ink hover:border-sport/40 hover:text-sport"
      title="复制占位命令"
    >
      {copied ? <Check size={12} /> : <Copy size={12} />}
      {copied ? "已复制" : "复制命令"}
    </button>
  );
}
