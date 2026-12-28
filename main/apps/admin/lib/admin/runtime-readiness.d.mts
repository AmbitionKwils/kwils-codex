export type RuntimeReadinessStatus = "pass" | "warn" | "fail" | "unknown";
export type RuntimeReadinessOverall = "READY" | "WARN" | "BLOCKED";

export interface RuntimeReadinessCheck {
  id: string;
  label: string;
  status: RuntimeReadinessStatus;
  detail: string;
  fix: string;
}

export interface RuntimeReadinessReport {
  overall: RuntimeReadinessOverall;
  label: string;
  checks: RuntimeReadinessCheck[];
  nextSteps: string[];
  envTemplate: string;
}

export function buildRuntimeReadiness(input?: {
  baseConfigured?: boolean;
  baseHost?: string;
  tokenConfigured?: boolean;
  nodeReachable?: boolean;
  releaseItemsLive?: boolean;
  historyReadable?: boolean | null;
  evidenceAccepted?: boolean;
  acceptedCount?: number;
  sseConfigured?: boolean;
  ossConfigured?: boolean | null;
  storageQuotaBytes?: number | null;
  liveRelay?: {
    live?: boolean;
    rtmpHostConfiguredExplicitly?: boolean;
    overall?: "READY" | "WARN" | "BLOCKED";
    publicRtmpHostDisplay?: string;
    usesDefaultRtmpHost?: boolean;
    ingestRouteAvailable?: boolean;
    restreamRouteAvailable?: boolean;
    dvrHookRouteAvailable?: boolean;
    storageConfigured?: boolean;
    blockers?: string[];
    warnings?: string[];
    nextSteps?: string[];
  } | null;
}): RuntimeReadinessReport;
