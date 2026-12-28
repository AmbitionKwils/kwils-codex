export type MediaWorkerJobType = "validate" | "proxy" | "thumbnail" | "community_transcode";

export type MediaWorkerInput = {
  jobId: string;
  userId: string;
  idempotencyKey: string;
  jobType: MediaWorkerJobType;
  sourceVideoId: string;
  sourceStorageFilename: string;
  sourceMimeType: string;
  processorVersion: string;
};

export type MediaWorkerResult = {
  jobId: string;
  status: "completed" | "failed";
  outputVariantId?: string;
  errorCode?: string;
  integrity: {
    sizeBytes: number;
    checksumSHA256: string;
  };
};

// A production worker must claim jobs atomically and report this result. The API does not
// manufacture ready renditions when no worker is configured.
export interface MediaWorkerTransport {
  claim(processorVersion: string): Promise<MediaWorkerInput | undefined>;
  complete(result: MediaWorkerResult): Promise<void>;
}
