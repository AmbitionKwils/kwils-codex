export const FIELD_QA_ENVIRONMENT: "device-field-qa";

export type FieldQAArchivePayload = {
  operator: string;
  environment: "device-field-qa";
  conclusion: "READY" | "READY_WITH_WARNINGS" | "BLOCKED";
  ready: boolean;
  blockers: string[];
  warnings: string[];
  evidenceText: string;
};

export type FieldQAArchiveResult =
  | { ok: true; payload: FieldQAArchivePayload }
  | { ok: false; error: string };

export function buildFieldQAArchivePayload(options?: {
  operator?: string;
  conclusion?: string;
  summaryText?: string;
}): FieldQAArchiveResult;
