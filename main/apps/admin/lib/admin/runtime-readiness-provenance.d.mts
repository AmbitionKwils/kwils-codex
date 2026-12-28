import type { ReleaseEvidenceArchiveRow, ReleaseReviewDecision } from "../media/remote";

export type RuntimeReadinessProvenanceStatus =
  | "unconfigured"
  | "missing"
  | "archived"
  | "accepted"
  | "rejected"
  | "needs_changes";

export interface RuntimeReadinessProvenance {
  status: RuntimeReadinessProvenanceStatus;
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
  reviewDecision: ReleaseReviewDecision | null;
  reviewedAt: string | null;
  reviewNote: string | null;
}

export function buildRuntimeReadinessProvenance(input?: {
  live?: boolean;
  rows?: ReleaseEvidenceArchiveRow[];
}): RuntimeReadinessProvenance;
