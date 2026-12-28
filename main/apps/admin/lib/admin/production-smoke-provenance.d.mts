export type ProductionSmokeProvenanceStatus =
  | "unconfigured"
  | "missing"
  | "archived"
  | "accepted"
  | "rejected"
  | "needs_changes";

export interface ProductionSmokeProvenance {
  status: ProductionSmokeProvenanceStatus;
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
}

export function buildProductionSmokeProvenance(options?: {
  live?: boolean;
  rows?: Array<{
    id?: string;
    environment?: string;
    archived_at?: string;
    operator?: string;
    conclusion?: string;
    ready?: number | boolean;
    blocker_count?: number;
    warning_count?: number;
    reviewer?: string;
    review_decision?: string;
    reviewed_at?: string;
    review_note?: string;
  }>;
}): ProductionSmokeProvenance;
