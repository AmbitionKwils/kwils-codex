export type ReleaseEvidenceStatus = "pass" | "warn" | "fail" | "pending";

export type ReleaseEvidenceManualCheck = {
  id?: string;
  status?: ReleaseEvidenceStatus;
  evidence?: string;
  owner?: string;
};

export type ReleaseEvidenceRequiredCheck = {
  id: string;
  label: string;
  hint: string;
  required: boolean;
};

export type ReleaseEvidencePreflight = {
  ready?: boolean;
  overall?: string;
  checks?: Array<{
    id?: string;
    label: string;
    status: ReleaseEvidenceStatus | string;
    detail?: string;
  }>;
  blockers?: string[];
  warnings?: string[];
};

export type ReleaseEvidence = {
  ready: boolean;
  conclusion: "READY" | "READY_WITH_WARNINGS" | "BLOCKED";
  generatedAt: string;
  operator: string;
  environment: string;
  preflight: ReleaseEvidencePreflight;
  checks: Array<ReleaseEvidenceRequiredCheck & {
    status: ReleaseEvidenceStatus;
    evidence: string;
    owner: string;
  }>;
  blockers: string[];
  warnings: string[];
  copyText: string;
};

export const REQUIRED_RELEASE_EVIDENCE_CHECKS: ReleaseEvidenceRequiredCheck[];

export function redactSecrets(value: unknown): string;

export function buildReleaseEvidence(options?: {
  generatedAt?: string;
  operator?: string;
  environment?: string;
  preflight?: ReleaseEvidencePreflight;
  manualChecks?: ReleaseEvidenceManualCheck[] | Record<string, ReleaseEvidenceManualCheck>;
}): ReleaseEvidence;
