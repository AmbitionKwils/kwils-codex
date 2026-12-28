export const FIELD_QA_ENVIRONMENT: "device-field-qa";

export type FieldQARequiredItem = {
  id: string;
  label: string;
  file: string;
  capture: string;
  acceptance: string;
};

export const FIELD_QA_REQUIRED_ITEMS: FieldQARequiredItem[];

export type ParsedFieldQAEvidence = {
  recognized: boolean;
  presentIds: string[];
  missingIds: string[];
  unknownIds: string[];
};

export function parseFieldQAEvidenceItems(text: string): ParsedFieldQAEvidence;

export function evaluateFieldQAConclusion(options?: {
  parsed?: ParsedFieldQAEvidence | null;
  conclusion?: string;
}): { allowed: boolean; reason: string };

export type FieldQAItemStatus = "missing" | "manual_pending_review" | "accepted" | "rejected" | "blocked";

export type FieldQAItemStatusRow = FieldQARequiredItem & {
  status: FieldQAItemStatus;
  detail: string;
};

export function buildFieldQAItemStatuses(options?: {
  live?: boolean;
  archives?: Array<{
    id?: string;
    environment?: string;
    archived_at?: string;
    review_decision?: string;
    evidence_text?: string;
  }>;
}): {
  source: "unconfigured" | "none" | "archive";
  archiveId: string | null;
  reviewDecision: string | null;
  items: FieldQAItemStatusRow[];
};

export function cockpitOverallLabel(overall?: string): {
  code: "READY" | "READY_WITH_WARNINGS" | "NOT_READY";
  label: string;
  tone: "ok" | "warn" | "danger";
};

export function buildProductionSmokeReadiness(options?: {
  hasBaseUrl?: boolean;
  hasEmail?: boolean;
  hasPassword?: boolean;
  baseUrlIsHttps?: boolean | null;
}): { status: "blocked" | "ready_to_run"; detail: string; nextAction: string };

export function interpretSourceControl(options?: {
  repoDetected?: boolean;
  hasCommits?: boolean | null;
}): { status: "unknown" | "warning" | "ok"; detail: string };
