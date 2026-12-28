import fs from "node:fs";
import path from "node:path";

import { getReleaseCheckItems, getReleaseEvidenceGate, listReleaseEvidence } from "@/lib/media/remote";
import { releaseEvidenceGateItem } from "@/lib/media/media-preflight.mjs";
import { buildReleaseCheckSummary } from "@/lib/admin/release-check-summary.mjs";
import {
  buildFieldQAItemStatuses,
  buildProductionSmokeReadiness,
  cockpitOverallLabel,
  interpretSourceControl,
} from "@/lib/media/release-cockpit.mjs";
import { buildProductionSmokeProvenance } from "@/lib/admin/production-smoke-provenance.mjs";
import { buildRuntimeReadinessProvenance } from "@/lib/admin/runtime-readiness-provenance.mjs";
import { buildReleaseReviewerPack } from "@/lib/admin/release-reviewer-pack.mjs";
import { buildProductionChainProvenance } from "@/lib/media/production-chain-evidence.mjs";
import { GOAL_PROGRESS_MILESTONES, GOAL_PROGRESS_PILLARS } from "@/lib/admin/goal-progress";
import { listRows } from "@/lib/admin/store";
import ReleaseReviewerPackPanel from "./ReleaseReviewerPackPanel";

// 发布操作台(Release Operator Cockpit):把"到底还差什么才能发布"集中到一屏,
// 让非工程背景的发布操作员能自己看懂、自己执行下一步。
// 只读聚合——不重算门禁(仍以 accepted-evidence gate + RC 行为唯一权威),
// 不代跑生产 smoke,不代为 commit;后端未配置/无归档时逐区诚实降级。

const TONE = {
  ok: "border-emerald-200 bg-emerald-50 text-emerald-700",
  warn: "border-amber-200 bg-amber-50 text-amber-700",
  danger: "border-red-200 bg-red-50 text-red-700",
  muted: "border-slate-200 bg-slate-50 text-slate-600",
};

const ITEM_STATUS_UI: Record<string, { label: string; cls: string }> = {
  missing: { label: "missing · 缺证据", cls: TONE.danger },
  manual_pending_review: { label: "已归档 · 待审批", cls: TONE.warn },
  accepted: { label: "accepted", cls: TONE.ok },
  rejected: { label: "被退回 / 需修改", cls: TONE.danger },
  blocked: { label: "blocked · 后端未配置", cls: TONE.muted },
};

// 只做存在性探测,不执行 git、不读任何可能含密钥的文件内容。
function probeSourceControl(): { repoDetected: boolean; hasCommits: boolean | null } {
  try {
    let dir = process.cwd();
    for (let i = 0; i < 4; i += 1) {
      const gitDir = path.join(dir, ".git");
      if (fs.existsSync(gitDir)) {
        try {
          const head = fs.readFileSync(path.join(gitDir, "HEAD"), "utf8").trim();
          const ref = head.startsWith("ref: ") ? head.slice(5) : null;
          if (!ref) return { repoDetected: true, hasCommits: true }; // detached HEAD 直接指向提交
          if (fs.existsSync(path.join(gitDir, ref))) return { repoDetected: true, hasCommits: true };
          const packed = path.join(gitDir, "packed-refs");
          if (fs.existsSync(packed) && fs.readFileSync(packed, "utf8").includes(ref)) {
            return { repoDetected: true, hasCommits: true };
          }
          return { repoDetected: true, hasCommits: false };
        } catch {
          return { repoDetected: true, hasCommits: null };
        }
      }
      const parent = path.dirname(dir);
      if (parent === dir) break;
      dir = parent;
    }
  } catch {
    /* 探测失败按 unknown 处理 */
  }
  return { repoDetected: false, hasCommits: null };
}

export default async function ReleaseCockpitPanel() {
  const [gate, items, evidenceList] = await Promise.all([
    getReleaseEvidenceGate(),
    getReleaseCheckItems(),
    listReleaseEvidence(),
  ]);
  const gateItem = releaseEvidenceGateItem(gate);
  const rows = items.live ? items.rows : listRows("release-check");
  const summary = buildReleaseCheckSummary({ gate: gateItem, rows });
  const overall = cockpitOverallLabel(summary.overall);

  const fieldQA = buildFieldQAItemStatuses({ live: evidenceList.live, archives: evidenceList.rows });

  // 生产 smoke:仅对 env 做存在性/协议检查,绝不把值带进 DOM。
  const baseUrlRaw = process.env.ADMIN_BROWSER_SMOKE_BASE_URL ?? "";
  const smoke = buildProductionSmokeReadiness({
    hasBaseUrl: baseUrlRaw.trim().length > 0,
    hasEmail: (process.env.ADMIN_BROWSER_SMOKE_EMAIL ?? "").trim().length > 0,
    hasPassword: (process.env.ADMIN_BROWSER_SMOKE_PASSWORD ?? "").trim().length > 0,
    baseUrlIsHttps: baseUrlRaw.trim().length > 0 ? baseUrlRaw.trim().startsWith("https://") : null,
  });

  const sc = interpretSourceControl(probeSourceControl());
  const smokeProvenance = buildProductionSmokeProvenance({ live: evidenceList.live, rows: evidenceList.rows });
  const chainProvenance = buildProductionChainProvenance({ live: evidenceList.live, rows: evidenceList.rows });
  const PROVENANCE_TONE: Record<string, string> = { muted: TONE.muted, warn: TONE.warn, info: "border-sky-200 bg-sky-50 text-sky-700", ok: TONE.ok, danger: TONE.danger };
  const smokeProvenanceCls = PROVENANCE_TONE[smokeProvenance.tone] ?? TONE.muted;
  const chainProvenanceCls = PROVENANCE_TONE[chainProvenance.tone] ?? TONE.muted;

  // Release Reviewer Pack:复用本面板已取好的脱敏状态构建交接包(服务端构建,
  // 客户端只拿 Markdown/JSON 字符串;不传任何 env 值/凭据)。
  const runtimeProvenance = buildRuntimeReadinessProvenance(evidenceList);
  const reviewerPack = buildReleaseReviewerPack({
    generatedAt: new Date().toISOString(),
    overall: summary.overall,
    gateBlockers: summary.blockers,
    gateWarnings: summary.warnings,
    goalProgress: {
      milestones: GOAL_PROGRESS_MILESTONES.map((m) => ({ label: m.label, value: m.value })),
      pillars: GOAL_PROGRESS_PILLARS.map((p) => ({ label: p.label, value: p.value })),
    },
    fieldQA,
    runtimeReadiness: runtimeProvenance,
    productionSmoke: smokeProvenance,
    productionChain: chainProvenance,
    sourceControl: sc,
    backendGate: { live: gate.live, accepted: gateItem.status === "pass", acceptedCount: gateItem.acceptedCount, detail: gateItem.detail },
  });
  const overallCls = overall.tone === "ok" ? TONE.ok : overall.tone === "warn" ? TONE.warn : TONE.danger;
  const missingCount = fieldQA.items.filter((i) => i.status === "missing" || i.status === "blocked" || i.status === "rejected").length;

  return (
    <>
    <div className="mb-6 rounded-2xl border border-black/5 bg-white p-4 shadow-sm">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="text-sm font-black text-ink">发布操作台(Release Operator Cockpit)</div>
        <span className={`rounded-full border px-2.5 py-1 text-xs font-bold ${overallCls}`}>{overall.label}</span>
      </div>
      <p className="mt-1 text-[11px] text-muted">
        本面板是只读聚合:发布判定仍由「发布证据 accepted 门禁 + RC 行」决定;这里告诉操作员还差什么、去哪补。
      </p>

      {/* 剩余阻塞 */}
      {summary.blockers.length > 0 && (
        <div className="mt-3 rounded-xl border border-red-100 bg-red-50/60 p-2.5">
          <div className="text-[11px] font-semibold text-red-700">剩余阻塞({summary.blockers.length})</div>
          <ul className="mt-1 space-y-0.5">
            {summary.blockers.map((b, i) => (
              <li key={i} className="text-[11px] text-red-700/90">· {b}</li>
            ))}
          </ul>
        </div>
      )}

      {/* 7 项真机 Field QA 证据 */}
      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-xs font-semibold text-ink">7 项真机 Field QA 证据</span>
          <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${missingCount === 0 ? TONE.ok : TONE.danger}`}>
            {missingCount === 0 ? "全部已放,以审批为准" : `${missingCount} 项未就绪`}
          </span>
          {fieldQA.source === "archive" && fieldQA.archiveId ? (
            <span className="font-mono text-[10px] text-slate-400">最新归档 #{fieldQA.archiveId.slice(0, 8)} · {fieldQA.reviewDecision}</span>
          ) : null}
          {fieldQA.source === "none" ? <span className="text-[10px] text-muted">尚无 device-field-qa 归档</span> : null}
          {fieldQA.source === "unconfigured" ? <span className="text-[10px] text-muted">后端未配置,状态不可读</span> : null}
        </div>
        <ul className="mt-2 space-y-1.5">
          {fieldQA.items.map((item) => {
            const ui = ITEM_STATUS_UI[item.status] ?? ITEM_STATUS_UI.blocked;
            return (
              <li key={item.id} className="rounded-xl border border-black/5 bg-slate-50/60 p-2.5">
                <div className="flex flex-wrap items-center gap-2">
                  <span className="text-[11px] font-semibold text-ink">{item.label}</span>
                  <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${ui.cls}`}>{ui.label}</span>
                  <span className="font-mono text-[10px] text-slate-400">{item.file}</span>
                </div>
                <div className="mt-1 grid gap-0.5 text-[11px] text-slate-600 sm:grid-cols-2">
                  <div>拍什么:{item.capture}</div>
                  <div>怎样算合格:{item.acceptance}</div>
                </div>
                <div className="mt-1 text-[11px] text-slate-500">{item.detail}</div>
              </li>
            );
          })}
        </ul>
        <p className="mt-1.5 text-[11px] text-muted">
          采集入口:Mac 上 <code>npm run ios:field-qa -- --open-summary</code> → 按 evidence/README 补文件 →
          <code> --resume</code> 刷新 → 到 <a className="font-semibold text-sport underline" href="/admin/media/dashboard">媒体控制台「Field QA 证据导入」</a>粘贴归档 → 审批 accepted。
        </p>
      </div>

      {/* 生产 smoke 就绪度 */}
      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-xs font-semibold text-ink">生产后台 Browser Smoke</span>
          <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${smoke.status === "ready_to_run" ? TONE.warn : TONE.muted}`}>
            {smoke.status === "ready_to_run" ? "env 已提供 · 可运行" : "BLOCKED · 缺运行时 env"}
          </span>
        </div>
        <p className="mt-1 text-[11px] text-slate-600">{smoke.detail}</p>
        <p className="mt-0.5 text-[11px] text-muted">下一步:{smoke.nextAction}</p>

        {/* Production Smoke Evidence:最新 production-browser-smoke 归档/审批溯源
            (与 Field QA / Runtime Readiness 溯源并列;归档存在≠可发布) */}
        <div className="mt-2 rounded-xl border border-black/5 bg-slate-50/60 p-2.5">
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-[11px] font-semibold text-ink">Production Smoke Evidence</span>
            <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${smokeProvenanceCls}`}>{smokeProvenance.label}</span>
            {smokeProvenance.archiveId ? (
              <span className="font-mono text-[10px] text-slate-400">#{smokeProvenance.archiveId.slice(0, 8)}</span>
            ) : null}
          </div>
          {smokeProvenance.status === "unconfigured" ? (
            <p className="mt-1 text-[11px] text-muted">后端未配置,无法读取 Production Smoke 归档状态。</p>
          ) : smokeProvenance.status === "missing" ? (
            <p className="mt-1 text-[11px] text-muted">
              尚无 environment=production-browser-smoke 的归档。跑一次生产 smoke 后,把生成的
              runs/admin-browser-smoke/&lt;时间戳&gt;/SUMMARY.md 粘贴到
              <a className="font-semibold text-sport underline" href="/admin/media/dashboard"> 媒体控制台「Production Smoke 证据导入」</a>归档并交审批。
            </p>
          ) : (
            <div className="mt-1 space-y-0.5 text-[11px] text-slate-600">
              <div>
                结论 {smokeProvenance.conclusion ?? "—"} · {smokeProvenance.ready ? "ready ✓" : "未就绪"} · 阻塞 {smokeProvenance.blockerCount} · 警告 {smokeProvenance.warningCount}
                {smokeProvenance.operator ? ` · 归档人 ${smokeProvenance.operator}` : ""}
                {smokeProvenance.archivedAt ? ` · ${new Date(smokeProvenance.archivedAt).toLocaleString()}` : ""}
              </div>
              <div className="text-muted">
                审批:{smokeProvenance.label}
                {smokeProvenance.reviewer ? ` · ${smokeProvenance.reviewer}` : ""}
                {smokeProvenance.reviewedAt ? ` · ${new Date(smokeProvenance.reviewedAt).toLocaleString()}` : ""}
                {smokeProvenance.reviewNote ? ` · ${smokeProvenance.reviewNote}` : ""}
              </div>
              {smokeProvenance.riskNote ? <div className="text-amber-700">{smokeProvenance.riskNote}</div> : null}
            </div>
          )}
          <p className="mt-1.5 text-[11px] text-muted">
            归档/审批入口见 <a className="font-semibold text-sport underline" href="/admin/media/dashboard">/admin/media/dashboard</a>;
            这是证据溯源,不单独决定发布门禁(仍由 accepted evidence gate + RC 行决定)。
          </p>
        </div>
      </div>

      {/* Production Chain Evidence:真机登录/live ingest/RTMP-SRS/存储/后台/SSE 全链路证据溯源 */}
      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="rounded-xl border border-black/5 bg-slate-50/60 p-2.5">
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-[11px] font-semibold text-ink">Production Chain Evidence</span>
            <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${chainProvenanceCls}`}>{chainProvenance.label}</span>
            {chainProvenance.archiveId ? (
              <span className="font-mono text-[10px] text-slate-400">#{chainProvenance.archiveId.slice(0, 8)}</span>
            ) : null}
          </div>
          {chainProvenance.status === "unconfigured" ? (
            <p className="mt-1 text-[11px] text-muted">后端未配置,无法读取 Production Chain 归档状态。</p>
          ) : chainProvenance.status === "missing" ? (
            <p className="mt-1 text-[11px] text-muted">
              尚无 environment=production-chain 的归档。请在
              <a className="font-semibold text-sport underline" href="/admin/media/dashboard"> 媒体控制台「Production Chain Evidence」</a>
              补齐 8 项真机生产链路证据后归档并交审批。
            </p>
          ) : (
            <div className="mt-1 space-y-0.5 text-[11px] text-slate-600">
              <div>
                结论 {chainProvenance.conclusion ?? "—"} · {chainProvenance.ready ? "ready ✓" : "未就绪"} · 阻塞 {chainProvenance.blockerCount} · 警告 {chainProvenance.warningCount}
                {chainProvenance.operator ? ` · 归档人 ${chainProvenance.operator}` : ""}
                {chainProvenance.archivedAt ? ` · ${new Date(chainProvenance.archivedAt).toLocaleString()}` : ""}
              </div>
              <div className="text-muted">
                审批:{chainProvenance.label}
                {chainProvenance.reviewer ? ` · ${chainProvenance.reviewer}` : ""}
                {chainProvenance.reviewedAt ? ` · ${new Date(chainProvenance.reviewedAt).toLocaleString()}` : ""}
                {chainProvenance.reviewNote ? ` · ${chainProvenance.reviewNote}` : ""}
              </div>
              {chainProvenance.riskNote ? <div className="text-amber-700">{chainProvenance.riskNote}</div> : null}
            </div>
          )}
          <p className="mt-1.5 text-[11px] text-muted">
            这是直播/存储/SSE 全链路证据溯源,不单独决定发布门禁;发布判定仍由 accepted evidence gate + RC 行决定。
          </p>
        </div>
      </div>

      {/* 源码基线 */}
      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-xs font-semibold text-ink">源码基线(Source Control)</span>
          <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${sc.status === "ok" ? TONE.ok : sc.status === "warning" ? TONE.warn : TONE.muted}`}>
            {sc.status === "ok" ? "已有提交基线" : sc.status === "warning" ? "warning · 未提交" : "unknown"}
          </span>
        </div>
        <p className="mt-1 text-[11px] text-slate-600">{sc.detail}</p>
        <p className="mt-0.5 text-[11px] text-muted">
          首次基线提交清单与"不要提交"边界见 <code>docs/KWILS_FIRST_BASELINE_COMMIT_MANIFEST.md</code>
          (含 ambiguous 资产待拍板项;由用户在本机执行,本系统不会代为 commit/push)。
        </p>
      </div>

      {/* 后端连通性 */}
      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-xs font-semibold text-ink">后端连通性 / 证据门禁</span>
          <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${gate.live ? TONE.ok : TONE.muted}`}>
            {gate.live ? "已连 Node 后端" : "后端未配置 · 演示降级"}
          </span>
          <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${gateItem.status === "pass" ? TONE.ok : TONE.danger}`}>
            accepted 门禁:{gateItem.status === "pass" ? `found(${gateItem.acceptedCount})` : "missing"}
          </span>
        </div>
        <p className="mt-1 text-[11px] text-slate-600">{gateItem.detail}</p>
      </div>
    </div>

    {/* Release Reviewer Pack:复用上方同一次取数构建的脱敏交接包(客户端只拿字符串) */}
    <ReleaseReviewerPackPanel
      conclusion={reviewerPack.conclusion}
      generatedAt={reviewerPack.generatedAt}
      markdown={reviewerPack.markdown}
      jsonText={JSON.stringify(reviewerPack.json, null, 2)}
      blockerCount={reviewerPack.blockers.length}
      nextActions={reviewerPack.nextActions}
    />
    </>
  );
}
