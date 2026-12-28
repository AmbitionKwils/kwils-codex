export type ReleaseCheckOverall = "blocked" | "warn" | "ready";

export interface ReleaseCheckGateLike {
  status?: string;
  acceptedCount?: number;
  detail?: string;
  label?: string;
}

export interface ReleaseCheckSummary {
  overall: ReleaseCheckOverall;
  label: string;
  canRelease: boolean;
  gateBlocked: boolean;
  blockers: string[];
  warnings: string[];
  acceptedCount: number;
  counts: { rowBlocked: number; rowWarn: number; rowPass: number; total: number };
}

export function buildReleaseCheckSummary(input?: {
  gate?: ReleaseCheckGateLike;
  rows?: ReadonlyArray<Record<string, unknown>>;
}): ReleaseCheckSummary;
