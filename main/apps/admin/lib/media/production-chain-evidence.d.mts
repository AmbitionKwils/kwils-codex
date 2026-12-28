export const PRODUCTION_CHAIN_ENVIRONMENT: "production-chain";

export type ProductionChainRequiredItem = {
  id: string;
  label: string;
  file: string;
  capture: string;
  acceptance: string;
};

export const PRODUCTION_CHAIN_REQUIRED_ITEMS: ProductionChainRequiredItem[];

export function parseProductionChainEvidenceText(text: string): {
  recognized: boolean;
  complete: boolean;
  presentItems: Array<ProductionChainRequiredItem & { evidence: string }>;
  missingItems: ProductionChainRequiredItem[];
};

export function evaluateProductionChainEvidence(input?: {
  text?: string;
  conclusion?: string;
}): {
  requestedConclusion: "READY" | "READY_WITH_WARNINGS" | "BLOCKED";
  finalConclusion: "READY" | "READY_WITH_WARNINGS" | "BLOCKED";
  allowed: boolean;
  recognized: boolean;
  complete: boolean;
  presentItems: Array<ProductionChainRequiredItem & { evidence: string }>;
  missingItems: ProductionChainRequiredItem[];
  blockers: string[];
  warnings: string[];
  error: string;
};

export function buildProductionChainArchivePayload(input?: {
  operator?: string;
  conclusion?: string;
  evidenceText?: string;
}): { ok: false; error: string; evaluation?: ReturnType<typeof evaluateProductionChainEvidence> } | {
  ok: true;
  evaluation: ReturnType<typeof evaluateProductionChainEvidence>;
  payload: {
    operator: string;
    environment: typeof PRODUCTION_CHAIN_ENVIRONMENT;
    conclusion: "READY" | "READY_WITH_WARNINGS" | "BLOCKED";
    ready: boolean;
    blockers: string[];
    warnings: string[];
    evidenceText: string;
  };
};

export function buildProductionChainProvenance(input?: { live?: boolean; rows?: unknown[] }): {
  status: "unconfigured" | "missing" | "archived" | "accepted" | "rejected" | "needs_changes";
  label: string;
  tone: "muted" | "warn" | "info" | "ok" | "danger";
  archiveId: string | null;
  archivedAt: string | null;
  operator: string | null;
  conclusion: string | null;
  ready: boolean;
  blockerCount: number;
  warningCount: number;
  reviewer: string | null;
  reviewDecision: string | null;
  reviewedAt: string | null;
  reviewNote: string | null;
  riskNote: string | null;
};
