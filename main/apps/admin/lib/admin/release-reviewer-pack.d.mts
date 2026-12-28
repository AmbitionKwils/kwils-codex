export const PRODUCTION_SMOKE_PLACEHOLDER_COMMAND: string;

export type ReviewerPackConclusion = "NOT_READY" | "READY_WITH_WARNINGS" | "READY";

export interface ReleaseReviewerPack {
  conclusion: ReviewerPackConclusion;
  generatedAt: string;
  markdown: string;
  json: {
    kind: "kwils-release-reviewer-pack";
    generatedAt: string;
    conclusion: ReviewerPackConclusion;
    blockers: string[];
    warnings: string[];
    nextActions: string[];
    goalProgress: { milestones: Array<{ label: string; value: number }>; pillars: Array<{ label: string; value: number }> };
    fieldQA: { allAccepted: boolean; items: Array<{ id: string; label: string; status: string }> };
    runtimeReadiness: { status: string; conclusion: string | null; archiveIdPrefix: string | null };
    productionSmoke: { status: string; conclusion: string | null; archiveIdPrefix: string | null; riskNote: string | null; placeholderCommand: string };
    productionChain: { status: string; conclusion: string | null; archiveIdPrefix: string | null; riskNote: string | null };
    sourceControl: { status: string };
    backendGate: { live: boolean; accepted: boolean; acceptedCount: number };
    disclaimer: string;
  };
  blockers: string[];
  warnings: string[];
  nextActions: string[];
}

export function buildReleaseReviewerPack(input?: {
  generatedAt?: string;
  overall?: string;
  gateBlockers?: string[];
  gateWarnings?: string[];
  goalProgress?: { milestones?: Array<{ label: string; value: number }>; pillars?: Array<{ label: string; value: number }> } | null;
  fieldQA?: unknown;
  runtimeReadiness?: unknown;
  productionSmoke?: unknown;
  productionChain?: unknown;
  sourceControl?: { status?: string; detail?: string } | null;
  backendGate?: { live?: boolean; accepted?: boolean; acceptedCount?: number; detail?: string } | null;
}): ReleaseReviewerPack;
