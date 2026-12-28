// 媒体事件总线(进程内,SSE 用)。后台 retry/cancel 或 App /media/sync 写库后发事件,
// admin 媒体页经 SSE 近实时收到。简单广播(admin 范围),不做复杂分发/持久化。

export interface SSEWriter {
  write(chunk: string): boolean | void;
}

export type MediaEventType =
  | "media_ai_job.updated"
  | "media_asset.updated"
  | "media_upload.updated"
  | "community.post_stats.updated"
  | "heartbeat";

export interface MediaEvent {
  type: MediaEventType;
  data: unknown;
  at: string;
}

export type MediaEventFilter = (event: MediaEvent) => boolean;

/** 把一个事件序列化成 SSE 帧(event: <type>\ndata: <json>\n\n)。 */
export function formatSSE(event: MediaEvent): string {
  return `event: ${event.type}\ndata: ${JSON.stringify(event)}\n\n`;
}

export function makeEvent(type: MediaEventType, data: unknown = {}): MediaEvent {
  return { type, data, at: new Date().toISOString() };
}

export class MediaEventBus {
  private clients = new Map<SSEWriter, MediaEventFilter | undefined>();

  /** 订阅:返回取消订阅函数。 */
  subscribe(writer: SSEWriter, filter?: MediaEventFilter): () => void {
    this.clients.set(writer, filter);
    return () => { this.clients.delete(writer); };
  }

  get clientCount(): number {
    return this.clients.size;
  }

  /** 广播一个事件给所有订阅者。写失败的客户端自动移除,绝不抛出。 */
  publish(type: MediaEventType, data: unknown = {}): MediaEvent {
    const event = makeEvent(type, data);
    const frame = formatSSE(event);
    for (const [client, filter] of [...this.clients]) {
      try {
        if (filter && !filter(event)) continue;
        client.write(frame);
      } catch {
        this.clients.delete(client);
      }
    }
    return event;
  }
}
