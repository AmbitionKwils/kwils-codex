import type { RuntimeReadinessReport, RuntimeReadinessCheck, RuntimeReadinessOverall } from "./runtime-readiness.d.mts";

export interface RuntimeReadinessEvidenceSnapshot {
  kind: "kwils-runtime-readiness-evidence";
  version: 1;
  source: string;
  generatedAt: string;
  conclusion: RuntimeReadinessOverall;
  label: string;
  counts: { blockers: number; warnings: number; unknowns: number };
  checks: RuntimeReadinessCheck[];
  blockers: RuntimeReadinessCheck[];
  warnings: RuntimeReadinessCheck[];
  unknowns: RuntimeReadinessCheck[];
  nextSteps: string[];
  envTemplate: string;
  disclaimer: string;
}

export interface RuntimeReadinessEvidence {
  conclusion: RuntimeReadinessOverall;
  generatedAt: string;
  source: string;
  blockers: RuntimeReadinessCheck[];
  warnings: RuntimeReadinessCheck[];
  unknowns: RuntimeReadinessCheck[];
  nextSteps: string[];
  envTemplate: string;
  snapshot: RuntimeReadinessEvidenceSnapshot;
  json: string;
  markdown: string;
}

export interface RuntimeReadinessArchivePayload {
  environment: string;
  operator: string;
  conclusion: "READY" | "READY_WITH_WARNINGS" | "BLOCKED";
  ready: boolean;
  blockers: string[];
  warnings: string[];
  evidenceText: string;
}

export function redactEvidenceSecrets(value: unknown): string;

export function buildRuntimeReadinessArchivePayload(
  evidence?: RuntimeReadinessEvidence,
  options?: { operator?: string }
): RuntimeReadinessArchivePayload;

export function buildRuntimeReadinessEvidence(
  report?: RuntimeReadinessReport,
  options?: { generatedAt?: string }
): RuntimeReadinessEvidence;
