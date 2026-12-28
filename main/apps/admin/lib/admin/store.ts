import { RESOURCES, type ResourceRow } from "./data/resources";

// 开发期内存存储:从种子初始化,行操作就地变更(进程内持久,跨 HMR 不丢)。
// 生产替换为 server/(Express)接口即可,API 与前端无需改动。
type Store = Record<string, ResourceRow[]>;

const g = globalThis as unknown as { __kwilsAdminStore?: Store };

if (!g.__kwilsAdminStore) {
  const s: Store = {};
  for (const [slug, cfg] of Object.entries(RESOURCES)) {
    s[slug] = cfg.seed.map((r) => ({ ...r }));
  }
  g.__kwilsAdminStore = s;
}

const store: Store = g.__kwilsAdminStore;

export function listRows(slug: string): ResourceRow[] {
  return store[slug] ?? [];
}

export function patchRow(
  slug: string,
  id: string,
  patch: Record<string, unknown>
): ResourceRow | null {
  const rows = store[slug];
  if (!rows) return null;
  const row = rows.find((r) => r.id === id);
  if (!row) return null;
  Object.assign(row, patch);
  return row;
}

export function addRow(slug: string, row: ResourceRow): ResourceRow | null {
  const rows = store[slug];
  if (!rows) return null;
  rows.unshift(row);
  return row;
}
