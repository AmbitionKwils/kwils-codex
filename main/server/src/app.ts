import express from "express";
import helmet from "helmet";
import { AIService } from "./ai/ai.service.js";
import { CloudCoachService } from "./ai/cloud-coach.service.js";
import { DeepSeekProvider } from "./ai/deepseek.provider.js";
import { LocalVideoAIService } from "./ai/video-ai.service.js";
import { AuthService } from "./auth/auth.service.js";
import { env } from "./config/env.js";
import { KwilsDatabase } from "./db/database.js";
import { errorMiddleware } from "./middleware/error.middleware.js";
import { createAuthRateLimiter } from "./middleware/rate-limit.middleware.js";
import { requestLogger } from "./middleware/request-logger.middleware.js";
import {
  BadmintonNewsService,
  DeepSeekBadmintonNewsLocalizer,
  type BadmintonNewsProviding
} from "./news/badminton-news.service.js";
import { createAdminRouter } from "./routes/admin.routes.js";
import { createAIRouter } from "./routes/ai.routes.js";
import { createLiveRouter } from "./routes/live.routes.js";
import { createMediaSyncRouter } from "./routes/media-sync.routes.js";
import { MediaEventBus } from "./media/media-events.js";
import { createMediaUploadsRouter } from "./routes/media-uploads.routes.js";
import { createProductRouter } from "./routes/product.routes.js";
import { createExperienceRouter } from "./routes/experience.routes.js";
import { createPlatformRouter } from "./routes/platform.routes.js";
import { createStorageRouter } from "./routes/storage.routes.js";
import { createVisionRouter, createReplayRouter } from "./routes/vision.routes.js";
import { AliyunOSS } from "./storage/aliyun-oss.storage.js";
import { LocalVideoStorage } from "./storage/local-video.storage.js";
import { VideoCoverService } from "./video/video-cover.service.js";
import { CommunityHotFeedService } from "./community/community-hot-feed.service.js";
import { LocalMediaWorker } from "./media/local-media-worker.js";

type AppDependencies = {
  aiService?: AIService;
  cloudCoachService?: CloudCoachService;
  database?: KwilsDatabase;
  authService?: AuthService;
  videoStorage?: LocalVideoStorage;
  videoCoverService?: VideoCoverService;
  videoAIService?: LocalVideoAIService;
  newsService?: BadmintonNewsProviding;
  communityFeedAIEnabled?: boolean;
  oss?: AliyunOSS;
  mediaWorker?: LocalMediaWorker;
};

export function createApp(dependencies: AppDependencies | AIService = {}) {
  const normalized = dependencies instanceof AIService ? { aiService: dependencies } : dependencies;
  const aiProvider = new DeepSeekProvider();
  const aiService = normalized.aiService ?? new AIService(aiProvider);
  const communityFeedAIEnabled = normalized.communityFeedAIEnabled
    ?? (normalized.database === undefined && Boolean(env.deepseekApiKey));
  const communityHotFeedService = new CommunityHotFeedService(aiService, communityFeedAIEnabled);
  const database = normalized.database ?? new KwilsDatabase(`${env.dataDir}/kwils.sqlite`);
  const cloudCoachService = normalized.cloudCoachService ?? new CloudCoachService(database);
  const authService = normalized.authService ?? new AuthService(env.jwtSecret, env.jwtExpiresInSeconds);
  const videoStorage = normalized.videoStorage ?? new LocalVideoStorage(env.dataDir);
  const oss = normalized.oss ?? new AliyunOSS();
  const videoCoverService = normalized.videoCoverService ?? new VideoCoverService(videoStorage);
  const videoAIService = normalized.videoAIService ?? new LocalVideoAIService(database, videoStorage, oss);
  const newsService = normalized.newsService ?? new BadmintonNewsService(
    env.badmintonNewsFeedURL,
    env.badmintonNewsTimeoutMs,
    env.badmintonNewsCacheTtlMs,
    fetch,
    // 资讯中文化用独立的长超时 provider(后台预热,不影响用户侧 AI 的 15s 超时)。
    new DeepSeekBadmintonNewsLocalizer(
      new DeepSeekProvider(undefined, undefined, undefined, env.badmintonNewsLocalizeTimeoutMs)
    ),
    env.publicBaseUrl
  );
  const app = express();
  const mediaEventBus = new MediaEventBus();
  const mediaWorker = normalized.mediaWorker ?? new LocalMediaWorker(database, videoStorage, oss);

  app.disable("x-powered-by");
  app.use(helmet());
  app.use(express.json({ limit: "32kb" }));
  app.use(requestLogger);
  app.use("/auth", createAuthRateLimiter());

  app.get("/health", (_req, res) => {
    res.json({
      success: true,
      data: {
        status: "ok",
        environment: env.runtimeEnvironment,
        schemaVersion: database.schemaVersion(),
        aiConfigured: Boolean(env.deepseekApiKey),
        model: env.deepseekModel,
        ossConfigured: oss.configured,
        mediaWorkerEnabled: env.mediaWorkerEnabled,
        mediaWorkerRunning: mediaWorker.isRunning
      },
      requestId: res.locals.requestId
    });
  });

  app.use(createAdminRouter(database));
  app.use("/api/ai", createAIRouter(aiService, authService, database, videoAIService, oss, mediaEventBus, cloudCoachService));
  app.use("/api/vision", createVisionRouter(authService));
  app.use("/api/replay", createReplayRouter(authService));
  app.use(createExperienceRouter());
  app.use(createPlatformRouter(database, authService));
  app.use(createProductRouter(
    database,
    authService,
    videoStorage,
    videoCoverService,
    env.uploadMaxBytes,
    newsService,
    oss,
    communityHotFeedService,
    mediaEventBus
  ));
  app.use(createStorageRouter(database, authService, videoStorage, oss, env.storageQuotaBytes, env.uploadMaxBytes));
  app.use(createLiveRouter(database, authService, videoStorage, videoCoverService));
  app.use(createMediaSyncRouter(database, authService, mediaEventBus));
  app.use(createMediaUploadsRouter(database, authService, videoStorage, videoCoverService, oss, mediaEventBus));
  app.use(errorMiddleware);

  // 暴露给入口 index.ts 用于启动后台预热(测试只调 createApp,不会触发定时器/网络)。
  app.locals.newsService = newsService;
  // 暴露媒体事件总线供测试订阅 + 入口/其他模块发事件。
  app.locals.mediaEventBus = mediaEventBus;
  app.locals.mediaWorker = mediaWorker;

  return app;
}
