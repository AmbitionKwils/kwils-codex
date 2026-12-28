"use client";

import { useEffect, useMemo, useState } from "react";
import { Database, History, KeyRound, Plus, Server, ShieldCheck, Star, Trash2, Plug, Save, Sparkles } from "lucide-react";
import type { AIProvider, AIProviderAuditLog } from "@/lib/ai-providers";

const CAPS: { key: keyof AIProvider; label: string }[] = [
  { key: "supportsToolCalling", label: "工具调用" },
  { key: "supportsVision", label: "视觉" },
  { key: "supportsFileUpload", label: "文件上传" },
  { key: "supportsJsonMode", label: "JSON 模式" },
];

const PROVIDER_HELP: Record<string, string> = {
  deepseek: "DeepSeek 使用 OpenAI-compatible /v1 接口,在这里填写 DeepSeek API Key。",
  hunyuan: "腾讯混元建议使用兼容模式或网关地址,API Key/Secret 可由后端换签后写入这里。",
  qwen: "通义千问使用 DashScope compatible-mode /v1,在这里填写 DashScope API Key。",
  siliconflow: "硅基流动使用 https://api.siliconflow.cn/v1,可选择 Qwen/DeepSeek 等国产模型。",
  ollama: "Ollama 本地模型通常不需要 API Key,只需保持本地服务地址可访问。",
};

type ProviderSource = "node" | "mock-memory" | "unknown";

type GatewayResult = {
  ok?: boolean;
  source?: ProviderSource | string;
  status?: string;
  providerId?: string | null;
  model?: string;
  content?: string;
  message?: string;
  usage?: {
    promptTokens?: number;
    completionTokens?: number;
    totalTokens?: number;
  };
};

type ProviderNotice = {
  tone: "success" | "error";
  message: string;
};

function emptyDraft(): Partial<AIProvider> {
  return {
    providerId: "",
    providerName: "",
    baseUrl: "",
    apiKey: "",
    defaultModel: "",
    fallbackModel: "",
    fallbackPriority: 100,
    availableModels: [],
    temperature: 0.3,
    maxTokens: 4096,
    supportsToolCalling: true,
    supportsVision: false,
    supportsFileUpload: false,
    supportsJsonMode: true,
    enabled: true,
  };
}

function modelsToCsv(p: AIProvider | Partial<AIProvider>): string {
  return (p.availableModels ?? []).join(", ");
}

export default function AIProvidersClient() {
  const [list, setList] = useState<AIProvider[]>([]);
  const [loading, setLoading] = useState(true);
  const [adding, setAdding] = useState(false);
  const [draft, setDraft] = useState<Partial<AIProvider>>(emptyDraft());
  const [modelsCsv, setModelsCsv] = useState("");
  const [test, setTest] = useState<Record<string, string>>({});
  const [editKey, setEditKey] = useState<Record<string, string>>({});
  const [edits, setEdits] = useState<Record<string, Partial<AIProvider> & { modelsCsv?: string }>>({});
  const [selectedProviderId, setSelectedProviderId] = useState("");
  const [providerNotices, setProviderNotices] = useState<Record<string, ProviderNotice>>({});
  const [deleteConfirmId, setDeleteConfirmId] = useState<string | null>(null);
  const [auditLogs, setAuditLogs] = useState<AIProviderAuditLog[]>([]);
  const [providerSource, setProviderSource] = useState<ProviderSource>("unknown");
  const [auditSource, setAuditSource] = useState<ProviderSource>("unknown");
  const [gatewayProviderId, setGatewayProviderId] = useState("");
  const [gatewayFallbackMode, setGatewayFallbackMode] = useState<"auto" | "off">("auto");
  const [gatewayPrompt, setGatewayPrompt] = useState("用一句话说明当前 Kwils 后台 AI Provider 是否可用。");
  const [gatewayLoading, setGatewayLoading] = useState(false);
  const [gatewayResult, setGatewayResult] = useState<GatewayResult | null>(null);

  async function load() {
    setLoading(true);
    const [res, auditRes] = await Promise.all([
      fetch("/api/admin/ai-providers", { cache: "no-store" }),
      fetch("/api/admin/ai-providers/audit", { cache: "no-store" }).catch(() => null),
    ]);
    const data = await res.json();
    const providers = data.providers ?? [];
    setProviderSource(data.source === "node" || data.source === "mock-memory" ? data.source : "unknown");
    setList(providers);
    setEdits(Object.fromEntries(providers.map((p: AIProvider) => [p.providerId, { ...p, modelsCsv: modelsToCsv(p) }])));
    setSelectedProviderId((current) => (
      providers.some((provider: AIProvider) => provider.providerId === current)
        ? current
        : providers.find((provider: AIProvider) => provider.isDefault)?.providerId ?? providers[0]?.providerId ?? ""
    ));
    if (auditRes?.ok) {
      const auditData = await auditRes.json();
      setAuditSource(auditData.source === "node" || auditData.source === "mock-memory" ? auditData.source : "unknown");
      setAuditLogs(auditData.logs ?? []);
    } else {
      setAuditSource("unknown");
    }
    setLoading(false);
  }
  useEffect(() => { load(); }, []);

  async function patch(id: string, body: Record<string, unknown>) {
    const response = await fetch(`/api/admin/ai-providers/${id}`, {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(data.error || data.message || "Provider 配置保存失败");
    await load();
  }

  async function saveConfig(p: AIProvider) {
    const e = edits[p.providerId] ?? {};
    setProviderNotices((current) => ({ ...current, [p.providerId]: { tone: "success", message: "正在保存配置…" } }));
    try {
      await patch(p.providerId, {
        providerName: e.providerName,
        baseUrl: e.baseUrl,
        defaultModel: e.defaultModel,
        fallbackModel: e.fallbackModel,
        fallbackPriority: Number(e.fallbackPriority ?? p.fallbackPriority ?? 100),
        availableModels: (e.modelsCsv ?? "").split(",").map((s) => s.trim()).filter(Boolean),
        temperature: Number(e.temperature ?? p.temperature),
        maxTokens: Number(e.maxTokens ?? p.maxTokens),
        supportsToolCalling: !!e.supportsToolCalling,
        supportsVision: !!e.supportsVision,
        supportsFileUpload: !!e.supportsFileUpload,
        supportsJsonMode: !!e.supportsJsonMode,
        enabled: !!e.enabled,
      });
      setProviderNotices((current) => ({ ...current, [p.providerId]: { tone: "success", message: "配置已保存并写入审计日志。" } }));
    } catch (error) {
      setProviderNotices((current) => ({
        ...current,
        [p.providerId]: { tone: "error", message: error instanceof Error ? error.message : "Provider 配置保存失败" },
      }));
    }
  }

  async function saveKey(id: string) {
    const key = editKey[id]?.trim();
    if (!key) return;
    try {
      await patch(id, { apiKey: key });
      setEditKey((k) => ({ ...k, [id]: "" }));
      setProviderNotices((current) => ({ ...current, [id]: { tone: "success", message: "密钥已安全提交，前端不保留明文。" } }));
    } catch (error) {
      setProviderNotices((current) => ({
        ...current,
        [id]: { tone: "error", message: error instanceof Error ? error.message : "API Key 保存失败" },
      }));
    }
  }

  async function testConn(id: string) {
    setTest((t) => ({ ...t, [id]: "测试中…" }));
    try {
      const res = await fetch("/api/admin/ai-providers/test", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ providerId: id }),
      });
      const d = await res.json();
      setTest((t) => ({ ...t, [id]: d.ok ? `连接成功 · ${d.latencyMs}ms · ${d.models?.length ?? 0} models` : `连接失败: ${d.message}` }));
      await load();
    } catch {
      setTest((t) => ({ ...t, [id]: "连接失败: 网络请求未完成" }));
    }
  }

  async function runGatewaySmoke() {
    setGatewayLoading(true);
    setGatewayResult(null);
    try {
      const body: {
        systemPrompt: string;
        userPrompt: string;
        providerId?: string;
        fallbackMode?: "auto" | "off";
      } = {
        systemPrompt: "你是 Kwils 后台的 AI Provider 试运行检查器。请只基于本次请求返回简短、可审计的中文结果。",
        userPrompt: gatewayPrompt.trim() || "请返回 Kwils AI Gateway 已收到请求。",
        fallbackMode: gatewayFallbackMode,
      };
      if (gatewayProviderId) body.providerId = gatewayProviderId;
      const res = await fetch("/api/admin/ai-gateway/chat-completions", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
      });
      const data = await res.json();
      setGatewayResult(res.ok ? data : { ok: false, status: String(res.status), message: data.error ?? data.message ?? "AI Gateway request failed." });
      await load();
    } catch (error) {
      setGatewayResult({ ok: false, status: "network_error", message: error instanceof Error ? error.message : "AI Gateway 网络请求失败。" });
    } finally {
      setGatewayLoading(false);
    }
  }

  async function del(id: string) {
    try {
      const response = await fetch(`/api/admin/ai-providers/${id}`, { method: "DELETE" });
      const data = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(data.error || data.message || "Provider 删除失败");
      setDeleteConfirmId(null);
      await load();
    } catch (error) {
      setProviderNotices((current) => ({
        ...current,
        [id]: { tone: "error", message: error instanceof Error ? error.message : "Provider 删除失败" },
      }));
    }
  }

  async function setDefaultProvider(id: string) {
    try {
      await patch(id, { isDefault: true });
      setProviderNotices((current) => ({ ...current, [id]: { tone: "success", message: "已设为默认 Provider。" } }));
    } catch (error) {
      setProviderNotices((current) => ({
        ...current,
        [id]: { tone: "error", message: error instanceof Error ? error.message : "默认 Provider 更新失败" },
      }));
    }
  }

  async function create() {
    const body = { ...draft, availableModels: modelsCsv.split(",").map((s) => s.trim()).filter(Boolean) };
    const res = await fetch("/api/admin/ai-providers", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
    if (res.ok) {
      setAdding(false);
      setDraft(emptyDraft());
      setModelsCsv("");
      await load();
    } else {
      const d = await res.json();
      alert(d.error || "创建失败");
    }
  }

  const configured = useMemo(() => list.filter((p) => p.apiKeyMasked || p.providerId === "ollama").length, [list]);
  const kmsPending = useMemo(() => list.filter((p) => p.secretStorage === "kms_pending").length, [list]);
  const localEncrypted = useMemo(() => list.filter((p) => p.secretStorage === "local_encrypted").length, [list]);
  const selectedProvider = useMemo(
    () => list.find((provider) => provider.providerId === selectedProviderId) ?? list[0] ?? null,
    [list, selectedProviderId],
  );
  const selectedEdit = selectedProvider ? edits[selectedProvider.providerId] ?? selectedProvider : null;
  const selectedDirty = selectedProvider && selectedEdit ? providerHasChanges(selectedProvider, selectedEdit) : false;

  if (loading) return <div className="rounded-2xl border border-black/5 bg-white p-10 text-center text-muted shadow-sm">加载中…</div>;

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-black/5 bg-white p-4 shadow-sm">
        <div>
          <div className="text-sm font-bold text-ink">AI Provider 配置</div>
          <p className="mt-1 text-xs text-muted">API Key 只在保存时提交;Node 可使用本地加密 Secret Store,生产需接数据库/KMS 或 Secret Manager。前端只显示脱敏状态。</p>
        </div>
        <div className="flex flex-wrap items-center gap-2 text-xs text-muted">
          <SourcePill source={providerSource} label="Provider 数据源" />
          <span className="inline-flex items-center gap-1 rounded-full border border-black/10 bg-fog px-2.5 py-1">
            <ShieldCheck size={15} className="text-emerald-600" />
            已配置 {configured}/{list.length}
          </span>
          {kmsPending > 0 && (
            <span className="inline-flex items-center gap-1 rounded-full border border-amber-200 bg-amber-50 px-2.5 py-1 font-semibold text-amber-700">
              <KeyRound size={14} />
              KMS 待接入 {kmsPending}
            </span>
          )}
          {localEncrypted > 0 && (
            <span className="inline-flex items-center gap-1 rounded-full border border-emerald-200 bg-emerald-50 px-2.5 py-1 font-semibold text-emerald-700">
              <ShieldCheck size={14} />
              本地加密 {localEncrypted}
            </span>
          )}
        </div>
        <button onClick={() => setAdding((v) => !v)} className="inline-flex items-center gap-1.5 rounded-xl bg-sport px-4 py-2 text-sm font-semibold text-white hover:brightness-110">
          <Plus size={16} /> 新增自定义 Provider
        </button>
      </div>

      <div className="grid gap-3 md:grid-cols-3">
        <StatusCard
          title="配置存储"
          value={providerSource === "node" ? "Node 后端" : providerSource === "mock-memory" ? "mock-memory" : "未知"}
          detail={providerSource === "node" ? "Provider 元数据来自 Node/SQLite。" : "当前使用本机 mock-memory fallback,重启后会重置。"}
        />
        <StatusCard
          title="密钥状态"
          value={localEncrypted > 0 ? `本地加密 ${localEncrypted}` : kmsPending > 0 ? "KMS 待接入" : "未发现待接入密钥"}
          detail={localEncrypted > 0 ? "Node 已启用本地加密 Secret Store;生产仍建议接 KMS/Secret Manager。" : "当前仅元数据持久化;真实可调用密钥仍需接 KMS/Secret Manager。"}
        />
        <StatusCard
          title="审计来源"
          value={auditSource === "node" ? "Node 后端" : auditSource === "mock-memory" ? "mock-memory" : "未知"}
          detail={auditSource === "node" ? "审计记录来自 Node Provider audit 表。" : "审计记录来自本机进程内存。"}
        />
      </div>

      <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <div className="flex items-center gap-2 text-sm font-bold text-ink">
              <Sparkles size={16} className="text-sport" />
              Gateway 试运行
            </div>
            <p className="mt-1 max-w-3xl text-xs leading-5 text-muted">
              通过同源 AI Gateway 调用一次真实 Provider。Node AI Gateway 未配置或 Provider 没有可解密密钥时会返回阻断结果,不提供 mock AI 回复。
            </p>
          </div>
          <SourcePill source={providerSource} label="Provider 数据源" />
        </div>
        <div className="mt-4 grid gap-3 lg:grid-cols-[220px_220px_1fr_auto]">
          <Field label="Provider">
            <select className={inp} value={gatewayProviderId} onChange={(event) => setGatewayProviderId(event.target.value)}>
              <option value="">默认 Provider / 自动 fallback</option>
              {list.filter((p) => p.enabled).map((p) => (
                <option key={p.providerId} value={p.providerId}>{p.providerName}</option>
              ))}
            </select>
          </Field>
          <Field label="Fallback 策略">
            <select className={inp} value={gatewayFallbackMode} onChange={(event) => setGatewayFallbackMode(event.target.value as "auto" | "off")}>
              <option value="auto">自动 fallback</option>
              <option value="off">只测当前 Provider</option>
            </select>
          </Field>
          <Field label="测试 Prompt">
            <input
              className={inp}
              value={gatewayPrompt}
              onChange={(event) => setGatewayPrompt(event.target.value)}
              placeholder="输入一次性测试 Prompt"
            />
          </Field>
          <div className="flex items-end">
            <button
              onClick={runGatewaySmoke}
              disabled={gatewayLoading}
              className="inline-flex h-10 min-w-[120px] items-center justify-center gap-1.5 rounded-lg bg-ink px-4 text-xs font-semibold text-white disabled:cursor-not-allowed disabled:opacity-60"
            >
              <Sparkles size={14} />
              {gatewayLoading ? "调用中…" : "运行测试"}
            </button>
          </div>
        </div>
        {gatewayResult && (
          <div className={`mt-4 rounded-xl border px-3 py-3 text-sm ${gatewayResult.ok ? "border-emerald-200 bg-emerald-50 text-emerald-800" : "border-amber-200 bg-amber-50 text-amber-800"}`}>
            <div className="flex flex-wrap items-center gap-2 text-xs font-semibold">
              <span>{gatewayResult.ok ? "调用成功" : "调用未完成"}</span>
              {gatewayResult.source && <span>source={gatewayResult.source}</span>}
              {gatewayResult.providerId && <span>provider={gatewayResult.providerId}</span>}
              {gatewayResult.model && <span>model={gatewayResult.model}</span>}
              {gatewayResult.usage?.totalTokens !== undefined && <span>tokens={gatewayResult.usage.totalTokens}</span>}
            </div>
            <div className="mt-2 whitespace-pre-wrap leading-6">
              {gatewayResult.ok ? gatewayResult.content || "模型返回为空。" : gatewayResult.message || gatewayResult.status || "Node AI Gateway 未配置或 Provider 暂不可用。"}
            </div>
          </div>
        )}
      </div>

      {adding && (
        <div className="rounded-2xl border border-sport/30 bg-sport/5 p-5">
          <div className="mb-3 text-sm font-bold">新增自定义 OpenAI-compatible Provider</div>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <Field label="Provider ID"><input className={inp} value={draft.providerId ?? ""} onChange={(e) => setDraft({ ...draft, providerId: e.target.value })} placeholder="my-llm" /></Field>
            <Field label="名称"><input className={inp} value={draft.providerName ?? ""} onChange={(e) => setDraft({ ...draft, providerName: e.target.value })} placeholder="My LLM" /></Field>
            <Field label="Base URL"><input className={inp} value={draft.baseUrl ?? ""} onChange={(e) => setDraft({ ...draft, baseUrl: e.target.value })} placeholder="https://api.example.com/v1" /></Field>
            <Field label="API Key"><input type="password" className={inp} value={draft.apiKey ?? ""} onChange={(e) => setDraft({ ...draft, apiKey: e.target.value })} placeholder="sk-..." /></Field>
            <Field label="默认模型"><input className={inp} value={draft.defaultModel ?? ""} onChange={(e) => setDraft({ ...draft, defaultModel: e.target.value })} placeholder="gpt-4o" /></Field>
            <Field label="备用模型"><input className={inp} value={draft.fallbackModel ?? ""} onChange={(e) => setDraft({ ...draft, fallbackModel: e.target.value })} placeholder="gpt-4o-mini" /></Field>
            <Field label="Fallback 优先级"><input type="number" min="0" step="1" className={inp} value={Number(draft.fallbackPriority ?? 100)} onChange={(e) => setDraft({ ...draft, fallbackPriority: Number(e.target.value) })} /></Field>
            <Field label="可用模型(逗号分隔)"><input className={inp} value={modelsCsv} onChange={(e) => setModelsCsv(e.target.value)} placeholder="modelA, modelB" /></Field>
          </div>
          <div className="mt-3">
            <CapabilityEditor value={draft} onChange={(patchValue) => setDraft({ ...draft, ...patchValue })} />
          </div>
          <div className="mt-4 flex gap-2">
            <button onClick={create} className="rounded-lg bg-sport px-4 py-2 text-sm font-semibold text-white">创建</button>
            <button onClick={() => setAdding(false)} className="rounded-lg border border-black/10 px-4 py-2 text-sm text-muted">取消</button>
          </div>
        </div>
      )}

      <section className="overflow-hidden rounded-2xl border border-black/5 bg-white shadow-sm">
        <div className="flex flex-wrap items-start justify-between gap-3 border-b border-black/5 px-5 py-4">
          <div>
            <div className="text-sm font-bold text-ink">Provider 路由</div>
            <p className="mt-1 text-xs leading-5 text-muted">默认 Provider 优先;调用失败后按较小的 Fallback 优先级依次尝试已启用 Provider。</p>
          </div>
          <div className="text-right text-xs text-muted">
            <div>{list.filter((provider) => provider.enabled).length} 个已启用</div>
            <div className="mt-0.5">{configured} 个具备调用凭据</div>
          </div>
        </div>

        <div className="grid min-h-[540px] lg:grid-cols-[320px_minmax(0,1fr)]">
          <div className="border-b border-black/5 bg-fog/60 lg:border-b-0 lg:border-r">
            <div className="border-b border-black/5 px-4 py-3 text-[11px] font-bold uppercase text-muted">路由顺序</div>
            <div className="divide-y divide-black/5">
              {list.map((provider) => {
                const selected = provider.providerId === selectedProvider?.providerId;
                const hasCredential = !!provider.apiKeyMasked || provider.providerId === "ollama";
                const connection = provider.lastConnectionTest;
                return (
                  <button
                    key={provider.providerId}
                    type="button"
                    aria-pressed={selected}
                    onClick={() => {
                      setSelectedProviderId(provider.providerId);
                      setDeleteConfirmId(null);
                    }}
                    className={`w-full px-4 py-3 text-left transition-colors ${selected ? "bg-white shadow-[inset_3px_0_0_#1677FF]" : "hover:bg-white/70"}`}
                  >
                    <div className="flex items-start gap-3">
                      <div className={`mt-0.5 flex h-8 w-8 shrink-0 items-center justify-center rounded-lg ${selected ? "bg-sport text-white" : "bg-white text-muted"}`}>
                        <Server size={15} />
                      </div>
                      <div className="min-w-0 flex-1">
                        <div className="flex flex-wrap items-center gap-1.5">
                          <span className="truncate text-sm font-bold text-ink">{provider.providerName}</span>
                          {provider.isDefault && <Star size={12} className="fill-gold text-gold" />}
                        </div>
                        <div className="mt-0.5 truncate font-mono text-[11px] text-muted">{provider.defaultModel || "未设置模型"}</div>
                        <div className="mt-2 flex flex-wrap items-center gap-1.5">
                          <span className={`rounded px-1.5 py-0.5 text-[10px] font-semibold ${provider.enabled ? "bg-emerald-50 text-emerald-700" : "bg-black/5 text-muted"}`}>
                            {provider.enabled ? "启用" : "停用"}
                          </span>
                          <span className={`rounded px-1.5 py-0.5 text-[10px] font-semibold ${hasCredential ? "bg-emerald-50 text-emerald-700" : "bg-red-50 text-red-600"}`}>
                            {hasCredential ? "凭据就绪" : "未配置 Key"}
                          </span>
                          <span className={`rounded px-1.5 py-0.5 text-[10px] font-semibold ${connection?.status === "connected" ? "bg-emerald-50 text-emerald-700" : connection ? "bg-amber-50 text-amber-700" : "bg-black/5 text-muted"}`}>
                            {connection?.status === "connected" ? `测试通过${connection.latencyMs === null ? "" : ` · ${connection.latencyMs}ms`}` : connection ? "测试未通过" : "未测试"}
                          </span>
                          {!provider.isDefault && <span className="text-[10px] text-muted">优先级 {provider.fallbackPriority ?? 100}</span>}
                        </div>
                      </div>
                    </div>
                  </button>
                );
              })}
            </div>
          </div>

          {selectedProvider && selectedEdit ? (
            <div className="min-w-0 p-5">
              <div className="flex flex-wrap items-start justify-between gap-3 border-b border-black/5 pb-4">
                <div className="min-w-0">
                  <div className="flex flex-wrap items-center gap-2">
                    <h3 className="text-lg font-bold text-ink">{selectedProvider.providerName}</h3>
                    {selectedProvider.isDefault && <span className="inline-flex items-center gap-1 rounded-full bg-gold/20 px-2 py-0.5 text-[11px] font-semibold text-amber-700"><Star size={11} /> 默认路由</span>}
                    {selectedProvider.custom && <span className="rounded-full bg-pulse/10 px-2 py-0.5 text-[11px] text-pulse">自定义</span>}
                    {selectedDirty && <span className="rounded-full bg-amber-50 px-2 py-0.5 text-[11px] font-semibold text-amber-700">有未保存更改</span>}
                  </div>
                  <div className="mt-1 font-mono text-xs text-muted">{selectedProvider.providerId}</div>
                </div>
                <div className="flex flex-wrap items-center gap-2">
                  {!selectedProvider.isDefault && (
                    <button onClick={() => setDefaultProvider(selectedProvider.providerId)} className="inline-flex h-9 items-center gap-1.5 rounded-lg border border-black/10 px-3 text-xs font-semibold text-ink hover:bg-fog">
                      <Star size={13} /> 设为默认
                    </button>
                  )}
                  <button
                    disabled={selectedDirty}
                    title={selectedDirty ? "请先保存当前配置" : "测试当前已保存配置"}
                    onClick={() => testConn(selectedProvider.providerId)}
                    className="inline-flex h-9 items-center gap-1.5 rounded-lg border border-sport/30 bg-sport/5 px-3 text-xs font-semibold text-sport disabled:cursor-not-allowed disabled:opacity-40"
                  >
                    <Plug size={13} /> {selectedDirty ? "先保存再测试" : "测试连接"}
                  </button>
                  <button onClick={() => saveConfig(selectedProvider)} className="inline-flex h-9 items-center gap-1.5 rounded-lg bg-sport px-3 text-xs font-semibold text-white hover:brightness-110">
                    <Save size={14} /> 保存配置
                  </button>
                </div>
              </div>

              {PROVIDER_HELP[selectedProvider.providerId] && (
                <div className="mt-4 rounded-lg border border-sport/10 bg-sport/5 px-3 py-2 text-xs leading-5 text-sport">
                  {PROVIDER_HELP[selectedProvider.providerId]}
                </div>
              )}

              {(test[selectedProvider.providerId] || providerNotices[selectedProvider.providerId]) && (
                <div className="mt-4 space-y-2" aria-live="polite">
                  {test[selectedProvider.providerId] && (
                    <div className="rounded-lg border border-black/5 bg-fog px-3 py-2 text-xs font-medium text-ink">{test[selectedProvider.providerId]}</div>
                  )}
                  {providerNotices[selectedProvider.providerId] && (
                    <div className={`rounded-lg border px-3 py-2 text-xs font-medium ${providerNotices[selectedProvider.providerId].tone === "success" ? "border-emerald-200 bg-emerald-50 text-emerald-800" : "border-red-200 bg-red-50 text-red-700"}`}>
                      {providerNotices[selectedProvider.providerId].message}
                    </div>
                  )}
                </div>
              )}

              {selectedProvider.lastConnectionTest && (
                <div className="mt-4 grid gap-px overflow-hidden rounded-lg border border-black/5 bg-black/5 sm:grid-cols-4">
                  <ProviderHealthMetric label="最近状态" value={connectionStatusLabel(selectedProvider.lastConnectionTest.status)} />
                  <ProviderHealthMetric label="测试时间" value={new Date(selectedProvider.lastConnectionTest.testedAt).toLocaleString("zh-CN")} />
                  <ProviderHealthMetric label="响应耗时" value={selectedProvider.lastConnectionTest.latencyMs === null ? "未获得" : `${selectedProvider.lastConnectionTest.latencyMs} ms`} />
                  <ProviderHealthMetric label="模型数量" value={String(selectedProvider.lastConnectionTest.modelCount)} />
                  <div className="bg-fog/80 px-3 py-2.5 text-xs text-muted sm:col-span-4">{selectedProvider.lastConnectionTest.message}</div>
                </div>
              )}

              <div className="mt-5 grid grid-cols-1 gap-4 md:grid-cols-2">
                <Field label="Provider 名称"><input className={inp} value={String(selectedEdit.providerName ?? "")} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, providerName: event.target.value } }))} /></Field>
                <Field label="Base URL"><input className={inp} value={String(selectedEdit.baseUrl ?? "")} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, baseUrl: event.target.value } }))} /></Field>
                <Field label="默认模型"><input className={inp} value={String(selectedEdit.defaultModel ?? "")} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, defaultModel: event.target.value } }))} /></Field>
                <Field label="备用模型"><input className={inp} value={String(selectedEdit.fallbackModel ?? "")} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, fallbackModel: event.target.value } }))} /></Field>
                <Field label="Fallback 优先级"><input type="number" min="0" step="1" className={inp} value={Number(selectedEdit.fallbackPriority ?? 100)} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, fallbackPriority: Number(event.target.value) } }))} /></Field>
                <Field label="可用模型"><input className={inp} value={String(selectedEdit.modelsCsv ?? "")} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, modelsCsv: event.target.value } }))} /></Field>
                <Field label="Temperature"><input type="number" min="0" max="2" step="0.1" className={inp} value={Number(selectedEdit.temperature ?? 0)} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, temperature: Number(event.target.value) } }))} /></Field>
                <Field label="Max Tokens"><input type="number" min="256" step="256" className={inp} value={Number(selectedEdit.maxTokens ?? 4096)} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, maxTokens: Number(event.target.value) } }))} /></Field>
              </div>

              <div className="mt-5 border-t border-black/5 pt-5">
                <div className="text-xs font-bold text-ink">调用能力</div>
                <div className="mt-3 flex flex-wrap items-center gap-4">
                  <label className="flex items-center gap-1.5 text-xs font-semibold text-ink">
                    <input type="checkbox" checked={!!selectedEdit.enabled} onChange={(event) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, enabled: event.target.checked } }))} /> 启用 Provider
                  </label>
                  <CapabilityEditor value={selectedEdit} onChange={(patchValue) => setEdits((current) => ({ ...current, [selectedProvider.providerId]: { ...selectedEdit, ...patchValue } }))} />
                </div>
              </div>

              <div className="mt-5 border-t border-black/5 pt-5">
                <div className="text-xs font-bold text-ink">API Key / Secret</div>
                <p className="mt-1 text-xs leading-5 text-muted">
                  {selectedProvider.apiKeyMasked ? `当前密钥 ${selectedProvider.apiKeyMasked};仅输入新值时覆盖。` : selectedProvider.providerId === "ollama" ? "本地 Ollama 默认无需 API Key。" : "尚未配置调用密钥。"}
                </p>
                <div className="mt-3 flex max-w-xl gap-2">
                  <input
                    type="password"
                    placeholder={selectedProvider.apiKeyMasked ? "输入新 Key 才会覆盖" : "请输入 API Key"}
                    value={editKey[selectedProvider.providerId] ?? ""}
                    onChange={(event) => setEditKey((current) => ({ ...current, [selectedProvider.providerId]: event.target.value }))}
                    className={inp}
                  />
                  <button
                    title="保存 API Key"
                    disabled={!editKey[selectedProvider.providerId]?.trim()}
                    onClick={() => saveKey(selectedProvider.providerId)}
                    className="inline-flex shrink-0 items-center gap-1.5 rounded-lg border border-black/10 px-3 text-xs font-semibold text-sport hover:bg-sport/5 disabled:cursor-not-allowed disabled:opacity-40"
                  >
                    <KeyRound size={15} /> 保存密钥
                  </button>
                </div>
              </div>

              {selectedProvider.custom && (
                <div className="mt-5 border-t border-black/5 pt-5">
                  {deleteConfirmId === selectedProvider.providerId ? (
                    <div className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-red-200 bg-red-50 px-3 py-3">
                      <div>
                        <div className="text-xs font-bold text-red-700">确认删除 {selectedProvider.providerName}？</div>
                        <div className="mt-1 text-xs text-red-600">Provider 配置将被移除，操作会写入审计日志，删除后不可自动恢复。</div>
                      </div>
                      <div className="flex gap-2">
                        <button onClick={() => setDeleteConfirmId(null)} className="h-8 rounded-lg border border-red-200 bg-white px-3 text-xs font-semibold text-red-700">取消</button>
                        <button onClick={() => del(selectedProvider.providerId)} className="inline-flex h-8 items-center gap-1 rounded-lg bg-red-600 px-3 text-xs font-semibold text-white"><Trash2 size={13} /> 确认删除</button>
                      </div>
                    </div>
                  ) : (
                    <button onClick={() => setDeleteConfirmId(selectedProvider.providerId)} className="inline-flex items-center gap-1 rounded-lg px-3 py-2 text-xs font-semibold text-red-600 hover:bg-red-50"><Trash2 size={13} /> 删除自定义 Provider</button>
                  )}
                </div>
              )}
            </div>
          ) : (
            <div className="flex items-center justify-center p-10 text-sm text-muted">暂无 Provider 配置。</div>
          )}
        </div>
      </section>

      <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
        <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2 text-sm font-bold text-ink">
            <History size={16} className="text-sport" />
            Provider 操作日志
          </div>
          <SourcePill source={auditSource} label="审计数据源" />
        </div>
        {auditLogs.length === 0 ? (
          <div className="rounded-xl border border-dashed border-black/10 bg-fog/60 px-3 py-4 text-sm text-muted">
            暂无 Provider 操作日志。新增、修改、测试连接或删除 Provider 后会在这里显示;API Key 值不会进入日志。
          </div>
        ) : (
          <div className="divide-y divide-black/5 overflow-hidden rounded-xl border border-black/5">
            {auditLogs.slice(0, 12).map((log) => (
              <div key={log.logId} className="grid gap-2 bg-white px-3 py-3 text-xs md:grid-cols-[1.2fr_1fr_1fr_1.4fr]">
                <div>
                  <div className="font-semibold text-ink">{auditActionLabel(log.action)}</div>
                  <div className="mt-0.5 font-mono text-[11px] text-muted">{new Date(log.at).toLocaleString("zh-CN")}</div>
                </div>
                <div>
                  <div className="text-muted">Provider</div>
                  <div className="font-semibold text-ink">{log.providerName}</div>
                  <div className="font-mono text-[11px] text-muted">{log.providerId}</div>
                </div>
                <div>
                  <div className="text-muted">操作人</div>
                  <div className="font-mono text-[11px] text-ink">{log.actor}</div>
                  <span className={`mt-1 inline-block rounded-full px-2 py-0.5 ${log.result === "success" ? "bg-mint/15 text-emerald-600" : "bg-red-500/10 text-red-500"}`}>{log.result}</span>
                </div>
                <div>
                  <div className="text-muted">字段 / 说明</div>
                  <div className="text-ink">{log.changedFields.length ? log.changedFields.join(", ") : "无配置字段变更"}</div>
                  <div className="mt-1 text-muted">{log.detail}</div>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  );
}

const inp = "w-full rounded-lg border border-black/10 bg-white px-3 py-2 text-sm outline-none focus:border-sport";

function SourcePill({ source, label }: { source: ProviderSource; label: string }) {
  const isNode = source === "node";
  return (
    <span className={`inline-flex items-center gap-1 rounded-full border px-2.5 py-1 text-xs font-semibold ${isNode ? "border-emerald-200 bg-emerald-50 text-emerald-700" : "border-amber-200 bg-amber-50 text-amber-700"}`}>
      <Database size={14} />
      {label}: {isNode ? "Node 后端" : source === "mock-memory" ? "mock-memory" : "未知"}
    </span>
  );
}

function StatusCard({ title, value, detail }: { title: string; value: string; detail: string }) {
  return (
    <div className="rounded-2xl border border-black/5 bg-white p-4 shadow-sm">
      <div className="text-xs font-semibold text-muted">{title}</div>
      <div className="mt-1 text-sm font-bold text-ink">{value}</div>
      <div className="mt-1 text-xs leading-5 text-muted">{detail}</div>
    </div>
  );
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return <label className="block"><span className="mb-1 block text-xs font-semibold text-muted">{label}</span>{children}</label>;
}

function ProviderHealthMetric({ label, value }: { label: string; value: string }) {
  return (
    <div className="min-w-0 bg-fog/80 px-3 py-2.5">
      <div className="text-[11px] font-semibold text-muted">{label}</div>
      <div className="mt-0.5 truncate text-xs font-bold text-ink" title={value}>{value}</div>
    </div>
  );
}

function connectionStatusLabel(status: string): string {
  if (status === "connected") return "连接正常";
  if (status === "missing_api_key") return "未配置 Key";
  if (status === "kms_not_connected") return "密钥不可用";
  if (status === "invalid_base_url") return "地址无效";
  return "连接失败";
}

function providerHasChanges(provider: AIProvider, edit: Partial<AIProvider> & { modelsCsv?: string }): boolean {
  const editedModels = (edit.modelsCsv ?? modelsToCsv(provider)).split(",").map((model) => model.trim()).filter(Boolean);
  const scalarFields: (keyof AIProvider)[] = [
    "providerName",
    "baseUrl",
    "defaultModel",
    "fallbackModel",
    "fallbackPriority",
    "temperature",
    "maxTokens",
    "enabled",
    "supportsToolCalling",
    "supportsVision",
    "supportsFileUpload",
    "supportsJsonMode",
  ];
  return scalarFields.some((field) => edit[field] !== provider[field])
    || JSON.stringify(editedModels) !== JSON.stringify(provider.availableModels);
}

function auditActionLabel(action: AIProviderAuditLog["action"]): string {
  switch (action) {
    case "provider.created": return "新增 Provider";
    case "provider.updated": return "更新 Provider";
    case "provider.api_key.updated": return "更新 API Key";
    case "provider.deleted": return "删除 Provider";
    case "provider.connection_tested": return "测试连接";
    default: return action;
  }
}

function CapabilityEditor({ value, onChange }: { value: Partial<AIProvider>; onChange: (patch: Partial<AIProvider>) => void }) {
  return (
    <div className="flex flex-wrap gap-3">
      {CAPS.map((c) => (
        <label key={c.key as string} className="flex items-center gap-1.5 text-xs text-muted">
          <input type="checkbox" checked={!!value[c.key]} onChange={(e) => onChange({ [c.key]: e.target.checked } as Partial<AIProvider>)} /> {c.label}
        </label>
      ))}
    </div>
  );
}
