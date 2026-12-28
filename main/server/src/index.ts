import { createApp } from "./app.js";
import { env } from "./config/env.js";
import { BadmintonNewsService } from "./news/badminton-news.service.js";
import { LocalMediaWorker } from "./media/local-media-worker.js";
import { logger } from "./utils/logger.js";

const app = createApp();

// 启动后台预热:让资讯缓存常热(含封面代理改写),用户请求永远命中缓存秒回。
const newsService = app.locals.newsService;
if (newsService instanceof BadmintonNewsService) {
  newsService.startAutoRefresh();
}

const mediaWorker = app.locals.mediaWorker;
if (env.mediaWorkerEnabled && mediaWorker instanceof LocalMediaWorker) {
  mediaWorker.start();
}

const server = app.listen(env.port, env.host, () => {
  logger.info("server_started", {
    host: env.host,
    port: env.port,
    environment: env.nodeEnv,
    aiConfigured: Boolean(env.deepseekApiKey),
    model: env.deepseekModel
  });
});

function shutdown(): void {
  if (mediaWorker instanceof LocalMediaWorker) mediaWorker.stop();
  server.close(() => process.exit(0));
}

process.once("SIGINT", shutdown);
process.once("SIGTERM", shutdown);
