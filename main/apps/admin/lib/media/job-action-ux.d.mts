export type JobAction = "retry" | "cancel";
export type BusyJobAction = JobAction | null;

export function actionLabel(action: JobAction): string;
export function actionPendingLabel(action: JobAction): string;
export function actionSuccessMessage(action: JobAction): string;
export function cancelConfirmationCopy(target: string): {
  title: string;
  body: string;
  confirmLabel: string;
  cancelLabel: string;
  target: string;
};
export function isActionDisabled(busyAction: BusyJobAction): boolean;
export function userFacingError(errorCode: string | undefined, status: number): string;
