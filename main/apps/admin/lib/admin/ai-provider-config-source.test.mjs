import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

const here = path.dirname(fileURLToPath(import.meta.url));
const adminRoot = path.resolve(here, "..", "..");
const providerSource = path.join(adminRoot, "lib", "ai-providers.ts");
const providerRemoteSource = path.join(adminRoot, "lib", "ai-providers-remote.ts");
const providerPage = path.join(adminRoot, "app", "admin", "(panel)", "settings", "ai-providers", "AIProvidersClient.tsx");
const providerRoute = path.join(adminRoot, "app", "api", "admin", "ai-providers", "route.ts");
const providerByIdRoute = path.join(adminRoot, "app", "api", "admin", "ai-providers", "[id]", "route.ts");
const providerTestRoute = path.join(adminRoot, "app", "api", "admin", "ai-providers", "test", "route.ts");
const providerAuditRoute = path.join(adminRoot, "app", "api", "admin", "ai-providers", "audit", "route.ts");
const gatewayRoute = path.join(adminRoot, "app", "api", "admin", "ai-gateway", "chat-completions", "route.ts");

function read(file) {
  return fs.readFileSync(file, "utf8");
}

function seedLine(source, providerId) {
  return source.split("\n").find((line) => line.includes(`providerId: "${providerId}"`)) ?? "";
}

function functionBody(source, functionName) {
  const start = source.indexOf(`function ${functionName}`);
  if (start === -1) return "";
  const open = source.indexOf("{", start);
  if (open === -1) return "";
  let depth = 0;
  for (let i = open; i < source.length; i += 1) {
    if (source[i] === "{") depth += 1;
    if (source[i] === "}") depth -= 1;
    if (depth === 0) return source.slice(start, i + 1);
  }
  return source.slice(start);
}

test("内置云端 AI providers 不预置演示 API key", () => {
  const source = read(providerSource);
  assert.ok(!source.includes("DEMO_"), "源码不得 seed DEMO_* API key");
  assert.ok(!source.includes("demoKey("), "源码不得用 demoKey 生成假 key");

  for (const providerId of ["deepseek", "qwen", "hunyuan", "siliconflow", "openai"]) {
    const line = seedLine(source, providerId);
    assert.ok(line, `缺少 provider seed: ${providerId}`);
    assert.match(line, /apiKey:\s*""/, `${providerId} 必须默认未配置 key`);
  }
});

test("AI Provider 页面必须明确 mock 存储边界并显示未配置 Key", () => {
  const page = read(providerPage);
  assert.ok(page.includes("未配置 Key"), "没有 key 的 provider 必须显示未配置 Key");
  assert.ok(page.includes("生产需接数据库/KMS"), "页面文案必须说明当前不是生产级密钥存储");
  assert.ok(!page.includes("AI Provider 安全配置"), "mock 阶段不要把页面标题包装成已完成的安全配置");
});

test("AI Provider 敏感操作必须写入元数据审计日志且不记录 key 值", () => {
  const source = read(providerSource);
  assert.ok(source.includes("export interface AIProviderAuditLog"), "应定义 Provider 审计日志类型");
  assert.ok(source.includes("recordProviderAudit"), "应提供审计写入函数");
  assert.ok(source.includes("listProviderAuditLogs"), "应提供审计读取函数");
  assert.ok(!source.includes("apiKeyValue"), "审计结构不得出现 apiKeyValue 这类明文字段");

  for (const file of [providerRoute, providerByIdRoute, providerTestRoute]) {
    assert.ok(read(file).includes("recordProviderAudit"), `${path.relative(adminRoot, file)} 应写 Provider 操作日志`);
  }

  assert.ok(fs.existsSync(providerAuditRoute), "应存在 Provider 操作日志只读 API");
  const auditRoute = read(providerAuditRoute);
  assert.ok(auditRoute.includes("listProviderAuditLogs"), "日志 API 应读取 Provider 审计日志");
  assert.ok(auditRoute.includes("super_admin"), "日志 API 应限制 super_admin");
});

test("AI Provider 页面显示最近操作日志但不展示完整 key", () => {
  const page = read(providerPage);
  assert.ok(page.includes("/api/admin/ai-providers/audit"), "页面应读取 Provider 操作日志");
  assert.ok(page.includes("Provider 操作日志"), "页面应显示操作日志卡片");
  assert.ok(page.includes("API Key 值不会进入日志"), "页面应说明 key 值不会进入日志");
  assert.ok(!page.includes("decryptApiKey"), "客户端不应解密或展示完整 API Key");
});

test("AI Provider API routes must prefer the Node persistence bridge before mock fallback", () => {
  assert.ok(fs.existsSync(providerRemoteSource), "应存在 AI Provider Node bridge");
  const remote = read(providerRemoteSource);
  assert.ok(remote.includes("KWILS_API_BASE_URL"), "bridge 应支持 KWILS_API_BASE_URL");
  assert.ok(remote.includes("KWILS_NODE_API_BASE"), "bridge 应支持 KWILS_NODE_API_BASE");
  assert.ok(remote.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "bridge 应只在服务端注入内部 token");
  assert.ok(remote.includes("listRemoteAIProviders"), "bridge 应提供 provider 列表方法");
  assert.ok(remote.includes("createRemoteAIProvider"), "bridge 应提供 provider 创建方法");
  assert.ok(remote.includes("patchRemoteAIProvider"), "bridge 应提供 provider 更新方法");
  assert.ok(remote.includes("deleteRemoteAIProvider"), "bridge 应提供 provider 删除方法");
  assert.ok(remote.includes("testRemoteAIProvider"), "bridge 应提供 provider 测试方法");
  assert.ok(remote.includes("listRemoteAIProviderAudit"), "bridge 应提供 provider 审计方法");

  for (const file of [providerRoute, providerByIdRoute, providerTestRoute, providerAuditRoute]) {
    const source = read(file);
    assert.ok(source.includes("ai-providers-remote"), `${path.relative(adminRoot, file)} 应导入 Node bridge`);
    assert.ok(source.includes('source: "node"'), `${path.relative(adminRoot, file)} 应在远程成功时标记 source=node`);
    assert.ok(source.includes('source: "mock-memory"'), `${path.relative(adminRoot, file)} 应在 fallback 时标记 source=mock-memory`);
  }
});

test("AI Provider remote bridge must not expose admin token or plaintext key to client payloads", () => {
  const remote = read(providerRemoteSource);
  assert.ok(!remote.includes("console.log"), "bridge 不应打印请求或 token");
  assert.ok(!remote.includes("apiKeyValue"), "bridge 不应引入明文 key 字段");
  assert.ok(remote.includes('"x-admin-token"'), "bridge 应使用 x-admin-token 只在服务端请求 Node");
  assert.ok(remote.includes("cache: \"no-store\""), "Provider 配置读取必须禁用缓存");
});

test("AI Gateway admin route must proxy chat completions through Node without mock fallback", () => {
  assert.ok(fs.existsSync(gatewayRoute), "应存在 AI Gateway chat completions 同源代理");
  const remote = read(providerRemoteSource);
  assert.ok(remote.includes("sendRemoteAIChatCompletion"), "bridge 应提供 AI Gateway chat completion 方法");
  assert.ok(remote.includes("/admin/ai-gateway/chat-completions"), "bridge 应调用 Node AI Gateway route");

  const route = read(gatewayRoute);
  assert.ok(route.includes("sendRemoteAIChatCompletion"), "同源代理应通过 server-side bridge 调 Node");
  assert.ok(route.includes("super_admin"), "AI Gateway 调用应限制 super_admin");
  assert.ok(route.includes('source: "node"'), "Node 成功或阻断响应应标记 source=node");
  assert.ok(route.includes('status: 503'), "Node 未配置时应明确 503,不能伪造 mock AI 输出");
  assert.ok(!route.includes("mock-memory"), "AI Gateway 不应提供 mock-memory 聊天 fallback");
  assert.ok(!route.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "同源代理 route 不应直接读取或暴露内部 token");
  assert.ok(!route.includes("apiKey"), "同源代理 route 不应处理 Provider API Key 字段");
});

test("AI Provider 页面必须显示 Node/mock 数据源和 KMS 边界", () => {
  const page = read(providerPage);
  assert.ok(page.includes("providerSource"), "页面应保存 Provider 列表数据源");
  assert.ok(page.includes("auditSource"), "页面应保存 Provider 审计数据源");
  assert.ok(page.includes("data.source"), "页面应读取列表 API 返回的 source");
  assert.ok(page.includes("auditData.source"), "页面应读取审计 API 返回的 source");
  assert.ok(page.includes("Node 后端"), "页面应明确显示 Node 后端数据源");
  assert.ok(page.includes("mock-memory"), "页面应明确显示 mock-memory fallback");
  assert.ok(page.includes("KMS 待接入"), "页面应显示密钥仍处于 KMS 待接入状态");
  assert.ok(page.includes("仅元数据持久化"), "页面应说明当前不是完整可调用密钥存储");
});

test("AI Provider 页面必须提供真实 AI Gateway 试运行入口且不能 mock 回复", () => {
  const page = read(providerPage);
  const remote = read(providerRemoteSource);
  assert.ok(page.includes("Gateway 试运行"), "Provider 设置页应提供 AI Gateway 试运行入口");
  assert.ok(page.includes("runGatewaySmoke"), "页面应有明确的 Gateway 试运行 action");
  assert.ok(page.includes("/api/admin/ai-gateway/chat-completions"), "页面必须通过同源 AI Gateway route 调用模型");
  assert.ok(page.includes("gatewayPrompt"), "页面应允许管理员输入一次性测试 Prompt");
  assert.ok(page.includes("gatewayFallbackMode"), "页面应允许管理员选择 fallback 策略");
  assert.ok(page.includes("自动 fallback"), "页面应说明默认会自动切换可用备用 Provider");
  assert.ok(page.includes("只测当前 Provider"), "页面应支持禁用本次 fallback");
  assert.ok(remote.includes('fallbackMode?: "auto" | "off"'), "bridge input 应显式声明 fallbackMode 策略");
  assert.ok(page.includes("gatewayResult"), "页面应显示模型返回或阻断结果");
  assert.ok(page.includes("gatewayLoading"), "Gateway 试运行必须有 loading 状态");
  assert.ok(page.includes("Node AI Gateway 未配置"), "Node 未配置时应明确提示而不是假装可用");
  assert.ok(page.includes("不提供 mock AI 回复"), "页面应明确说明没有 mock AI 回复兜底");
  assert.ok(!page.includes("mockGateway"), "页面不得引入 mockGateway 这类假调用");
  assert.ok(!functionBody(page, "runGatewaySmoke").includes("apiKey"), "Gateway 试运行 payload 不应包含 API Key 字段");
});

test("AI Provider 配置必须暴露 fallback 优先级,避免 Gateway 只能按名称选择备用", () => {
  const providerLib = read(providerSource);
  const page = read(providerPage);
  const remote = read(providerRemoteSource);
  assert.ok(providerLib.includes("fallbackPriority?: number"), "Provider 类型应包含 fallbackPriority");
  assert.ok(remote.includes("fallbackPriority: row.fallbackPriority"), "Node bridge 应映射 fallbackPriority");
  assert.ok(page.includes("fallbackPriority"), "Provider 设置页应允许编辑 fallbackPriority");
  assert.ok(page.includes("Fallback 优先级"), "Provider 设置页应有 fallback 优先级字段标签");
});

test("AI Provider 页面使用企业级主从工作台,避免同时渲染多套编辑表单", () => {
  const page = read(providerPage);
  assert.ok(page.includes("selectedProviderId"), "页面应维护当前选中的 Provider");
  assert.ok(page.includes("Provider 路由"), "左侧应显示 Provider 路由列表");
  assert.ok(page.includes("路由顺序"), "路由列表应明确展示 fallback 顺序");
  assert.ok(page.includes("aria-pressed={selected}"), "Provider 选择按钮应暴露无障碍状态");
  assert.ok(page.includes("selectedProvider && selectedEdit"), "右侧只应渲染当前 Provider 的完整编辑器");
  assert.ok(page.includes("有未保存更改"), "编辑后应明确提示尚未保存");
});

test("AI Provider 保存、测试和删除必须提供运维反馈与二次确认", () => {
  const page = read(providerPage);
  assert.ok(page.includes("providerNotices"), "保存操作应提供成功或失败反馈");
  assert.ok(page.includes('aria-live="polite"'), "异步操作反馈应可被辅助技术感知");
  assert.ok(page.includes("网络请求未完成"), "连接测试应处理网络失败");
  assert.ok(page.includes("deleteConfirmId"), "删除自定义 Provider 应有独立确认状态");
  assert.ok(page.includes("确认删除"), "删除前应显示二次确认");
  assert.ok(page.includes("删除后不可自动恢复"), "确认区应说明不可回滚风险");
});

test("AI Provider 最近连接健康状态必须从 Node 持久化映射到工作台", () => {
  const providerLib = read(providerSource);
  const remote = read(providerRemoteSource);
  const page = read(providerPage);
  assert.ok(providerLib.includes("lastConnectionTest"), "Admin Provider 类型应包含最近连接测试状态");
  assert.ok(remote.includes("lastConnectionTest: row.lastConnectionTest"), "Node bridge 应映射持久化连接状态");
  assert.ok(page.includes("最近状态"), "当前 Provider 编辑区应显示最近连接状态");
  assert.ok(page.includes("测试时间"), "当前 Provider 编辑区应显示测试时间");
  assert.ok(page.includes("响应耗时"), "当前 Provider 编辑区应显示响应耗时");
  assert.ok(page.includes("模型数量"), "当前 Provider 编辑区应显示模型数量");
  assert.ok(page.includes("先保存再测试"), "未保存配置不能误测旧的持久化配置");
});
