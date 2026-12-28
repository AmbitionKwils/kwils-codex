export const PRODUCTION_SMOKE_ENVIRONMENT: "production-browser-smoke";

export type ProductionSmokeConclusion = "READY" | "READY_WITH_WARNINGS" | "BLOCKED";

export type ParsedProductionSmokeEvidence = {
  recognized: boolean;
  mode: string;
  environment: string;
  status: string;
  baseUrlKind: string;
  pageCount: number;
  passCount: number;
  blockedOrFailCount: number;
  reason: string;
};

export function parseProductionSmokeEvidence(text: string): ParsedProductionSmokeEvidence;

export function buildProductionSmokeArchivePayload(input?: {
  operator?: string;
  conclusion?: ProductionSmokeConclusion | string;
  summaryText?: string;
}):
  | { ok: false; error: string }
  | {
      ok: true;
      parsed: ParsedProductionSmokeEvidence;
      payload: {
        operator: string;
        environment: "production-browser-smoke";
        conclusion: ProductionSmokeConclusion;
        ready: boolean;
        blockers: string[];
        warnings: string[];
        evidenceText: string;
      };
    };
