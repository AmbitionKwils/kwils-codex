type Execution = {
  userId: string;
  controller: AbortController;
};

export class AIExecutionRegistry {
  private readonly executions = new Map<string, Execution>();

  begin(jobId: string, userId: string): AbortSignal {
    const controller = new AbortController();
    this.executions.set(jobId, { userId, controller });
    return controller.signal;
  }

  finish(jobId: string): void {
    this.executions.delete(jobId);
  }

  cancel(jobId: string, userId: string): boolean {
    const execution = this.executions.get(jobId);
    if (!execution || execution.userId !== userId) return false;
    execution.controller.abort();
    return true;
  }
}
