import { createHash } from "node:crypto";
import { XMLParser } from "fast-xml-parser";
import type { AIProvider } from "../ai/deepseek.provider.js";
import { AppError } from "../errors/app-error.js";
import { logger } from "../utils/logger.js";

type RSSItem = {
  title?: string;
  link?: string;
  guid?: string | { "#text"?: string };
  pubDate?: string;
  description?: string;
  "content:encoded"?: string;
};

type RSSDocument = {
  rss?: {
    channel?: {
      title?: string;
      item?: RSSItem | RSSItem[];
    };
  };
};

export type BadmintonNewsItem = {
  id: string;
  title: string;
  localizedTitle: string;
  source: string;
  url: string;
  publishedAt: string;
  summary: string;
  localizedSummary: string;
  articleBody: string;
  imageURL?: string;
  aiOrganized: boolean;
};

export interface BadmintonNewsProviding {
  list(): Promise<BadmintonNewsItem[]>;
}

export interface BadmintonNewsLocalizing {
  localize(items: BadmintonNewsItem[]): Promise<BadmintonNewsItem[]>;
}

type LocalizedNewsPayload = {
  items?: Array<{
    id?: string;
    localizedTitle?: string;
    localizedSummary?: string;
    articleBody?: string;
  }>;
};

export class DeepSeekBadmintonNewsLocalizer implements BadmintonNewsLocalizing {
  constructor(private readonly provider: AIProvider) {}

  async localize(items: BadmintonNewsItem[]): Promise<BadmintonNewsItem[]> {
    if (items.length === 0) {
      return items;
    }

    const result = await this.provider.generateJSON({
      systemPrompt: [
        "你是 Kwils 羽毛球社区的中文资讯编辑。",
        "把英文羽毛球新闻标题和摘要翻译成自然简体中文，并整理成 App 内短文章。",
        "不要虚构新闻事实，不要补充比分、人名、地点或原文没有的信息。",
        "articleBody 必须是中文，2 到 3 段，适合 App 内阅读；不要输出外部链接或 markdown。",
        "只输出 json。",
        'JSON 示例：{"items":[{"id":"...","localizedTitle":"...","localizedSummary":"...","articleBody":"..."}]}'
      ].join("\n"),
      userPrompt: JSON.stringify({
        items: items.slice(0, 20).map((item) => ({
          id: item.id,
          source: item.source,
          title: item.title,
          summary: item.summary
        }))
      }),
      maxTokens: 2_400
    }) as LocalizedNewsPayload;

    const byID = new Map(
      (Array.isArray(result.items) ? result.items : [])
        .filter((item) => item.id)
        .map((item) => [item.id!, item])
    );

    return items.map((item) => {
      const localized = byID.get(item.id);
      const localizedTitle = cleanText(localized?.localizedTitle) || item.localizedTitle;
      const localizedSummary = cleanText(localized?.localizedSummary) || item.localizedSummary;
      const articleBody = cleanText(localized?.articleBody)
        ? localized!.articleBody!.replace(/\n{3,}/g, "\n\n").trim()
        : buildArticleBody(item.source, localizedTitle, localizedSummary, item.title);
      return {
        ...item,
        localizedTitle,
        localizedSummary,
        articleBody,
        aiOrganized: Boolean(localized)
      };
    });
  }
}

export class BadmintonNewsService implements BadmintonNewsProviding {
  private readonly parser = new XMLParser({ ignoreAttributes: false });
  private cached?: { expiresAt: number; items: BadmintonNewsItem[] };
  private refreshTimer?: ReturnType<typeof setInterval>;
  private inflight?: Promise<BadmintonNewsItem[]>;

  constructor(
    private readonly feedURL: string,
    private readonly timeoutMs: number,
    private readonly cacheTtlMs: number,
    private readonly fetcher: typeof fetch = fetch,
    private readonly localizer?: BadmintonNewsLocalizing,
    // 提供后:把封面图改写成 `${imageProxyBase}/community/news/image?src=...`,让国内 App 走 api.kwils.cn 取图。
    private readonly imageProxyBase?: string
  ) {}

  async list(): Promise<BadmintonNewsItem[]> {
    if (this.cached && this.cached.expiresAt > Date.now()) {
      return this.cached.items;
    }
    try {
      return await this.refresh();
    } catch {
      if (this.cached) {
        return this.cached.items;
      }
      throw new AppError(503, "NEWS_UNAVAILABLE", "羽毛球热点暂时不可用，请稍后重试。");
    }
  }

  /// 真正回源拉取+翻译+写缓存。并发去重:同一时刻只跑一次,其余等待同一个 Promise。
  private async refresh(): Promise<BadmintonNewsItem[]> {
    if (this.inflight) {
      return this.inflight;
    }
    this.inflight = (async () => {
      const response = await this.fetcher(this.feedURL, {
        headers: { accept: "application/rss+xml, application/xml;q=0.9" },
        signal: AbortSignal.timeout(this.timeoutMs)
      });
      if (!response.ok) {
        throw new Error(`RSS responded with ${response.status}`);
      }
      const items = await this.localize(this.parse(await response.text()));
      if (items.length === 0) {
        throw new Error("RSS returned no news items");
      }
      this.cached = { expiresAt: Date.now() + this.cacheTtlMs, items };
      return items;
    })();
    try {
      return await this.inflight;
    } finally {
      this.inflight = undefined;
    }
  }

  /// 后台预热:强制刷新一次,吞掉错误(失败时保留旧缓存,绝不影响请求)。
  async prime(): Promise<void> {
    try {
      await this.refresh();
      logger.info("badminton_news_primed", { count: this.cached?.items.length ?? 0 });
    } catch (error) {
      logger.warn("badminton_news_prime_failed", {
        message: error instanceof Error ? error.message : "unknown"
      });
    }
  }

  /// 启动定时预热,让缓存常热——用户请求永远命中缓存秒回。默认间隔为 TTL 的 80%。
  startAutoRefresh(intervalMs?: number): void {
    if (this.refreshTimer) {
      return;
    }
    const ms = intervalMs ?? Math.max(60_000, Math.floor(this.cacheTtlMs * 0.8));
    void this.prime();
    this.refreshTimer = setInterval(() => {
      void this.prime();
    }, ms);
    this.refreshTimer.unref?.();
  }

  stopAutoRefresh(): void {
    if (this.refreshTimer) {
      clearInterval(this.refreshTimer);
      this.refreshTimer = undefined;
    }
  }

  private async localize(items: BadmintonNewsItem[]): Promise<BadmintonNewsItem[]> {
    if (!this.localizer) {
      return items;
    }
    try {
      return await this.localizer.localize(items);
    } catch (error) {
      logger.warn("badminton_news_localization_failed", {
        message: error instanceof Error ? error.message : "unknown"
      });
      return items;
    }
  }

  private parse(xml: string): BadmintonNewsItem[] {
    const channel = (this.parser.parse(xml) as RSSDocument).rss?.channel;
    const rawItems = channel?.item ? array(channel.item) : [];
    const source = cleanText(channel?.title) || "Badminton News";
    return rawItems.map((item): BadmintonNewsItem | undefined => {
      const title = cleanText(item.title);
      const url = safeHTTPSURL(item.link);
      const publishedAt = safeDate(item.pubDate);
      if (!title || !url || !publishedAt) {
        return undefined;
      }
      const content = item["content:encoded"] || item.description || "";
      const summary = cleanSummary(item.description);
      const localizedTitle = localizeBadmintonText(title);
      const localizedSummary = localizeBadmintonText(summary);
      return {
        id: hashedID(guidText(item.guid) || url),
        title,
        localizedTitle,
        source,
        url,
        publishedAt,
        summary,
        localizedSummary,
        articleBody: buildArticleBody(source, localizedTitle, localizedSummary, title),
        imageURL: this.proxiedImageURL(firstImageURL(content)),
        aiOrganized: false
      };
    }).filter((item): item is BadmintonNewsItem => Boolean(item)).slice(0, 20);
  }

  /// 把境外封面图改写成自家代理 URL(国内可达)。未配置 proxyBase 时原样返回。
  private proxiedImageURL(raw: string | undefined): string | undefined {
    if (!raw || !this.imageProxyBase) {
      return raw;
    }
    return `${this.imageProxyBase.replace(/\/+$/, "")}/community/news/image?src=${encodeURIComponent(raw)}`;
  }
}

function array<T>(value: T | T[]): T[] {
  return Array.isArray(value) ? value : [value];
}

function cleanText(value: unknown): string {
  return typeof value === "string"
    ? decodeEntities(value).replace(/\s+/g, " ").trim()
    : "";
}

function cleanSummary(value: unknown): string {
  const plainText = cleanText(value).replace(/<[^>]+>/g, "").trim();
  return plainText.length > 180 ? `${plainText.slice(0, 177)}...` : plainText;
}

function localizeBadmintonText(value: string): string {
  if (!value) {
    return "";
  }
  if (/[\u3400-\u9fff]/.test(value)) {
    return value;
  }
  const dictionary: Array<[RegExp, string]> = [
    [/\bThomas Cup\b/gi, "汤姆斯杯"],
    [/\bUber Cup\b/gi, "尤伯杯"],
    [/\bSudirman Cup\b/gi, "苏迪曼杯"],
    [/\bBadminton Asia\b/gi, "亚洲羽毛球"],
    [/\bWorld Championships\b/gi, "世锦赛"],
    [/\bAsian Championships\b/gi, "亚锦赛"],
    [/\bChampionships\b/gi, "锦标赛"],
    [/\bOpen\b/gi, "公开赛"],
    [/\bFinals\b/gi, "总决赛"],
    [/\bsemi-finals?\b/gi, "半决赛"],
    [/\bfinals?\b/gi, "决赛"],
    [/\bhighlights?\b/gi, "精彩看点"],
    [/\btournament\b/gi, "赛事"],
    [/\bmatch\b/gi, "比赛"],
    [/\bmatches\b/gi, "比赛"],
    [/\bplayers?\b/gi, "球员"],
    [/\bchampions?\b/gi, "冠军"],
    [/\bresults?\b/gi, "赛果"],
    [/\bupdate\b/gi, "更新"],
    [/\bofficial\b/gi, "官方"],
    [/\bteam\b/gi, "队伍"],
    [/\btraining\b/gi, "训练"],
    [/\bcourt\b/gi, "球场"],
    [/\bnews\b/gi, "资讯"],
    [/\band\b/gi, "与"],
    [/&/g, "与"]
  ];
  const translated = dictionary.reduce((text, [pattern, replacement]) => (
    text.replace(pattern, replacement)
  ), value).replace(/\s+/g, " ").trim();
  return /[\u3400-\u9fff]/.test(translated) ? translated : `羽球热点：${translated}`;
}

function buildArticleBody(source: string, localizedTitle: string, localizedSummary: string, originalTitle: string): string {
  const summary = localizedSummary || `这条资讯来自 ${source}，原始标题为「${originalTitle}」。`;
  return [
    summary,
    "Kwils 已将这条实时羽毛球资讯整理为 App 内文章卡片，用户可以在社区内阅读、点赞和讨论，不会跳转到外部浏览器。",
    "完整版权正文仍归原始新闻源所有；这里保留摘要和球场讨论入口，方便训练者把赛事热点转化为自己的复盘和话题。"
  ].join("\n\n");
}

function guidText(value: RSSItem["guid"]): string {
  return typeof value === "string" ? value : value?.["#text"] || "";
}

function firstImageURL(html: string): string | undefined {
  const match = html.match(/<img[^>]+src=["']([^"']+)["']/i);
  return safeHTTPSURL(decodeEntities(match?.[1]));
}

function safeHTTPSURL(value: unknown): string | undefined {
  if (typeof value !== "string") {
    return undefined;
  }
  try {
    const url = new URL(value);
    return url.protocol === "https:" ? url.toString() : undefined;
  } catch {
    return undefined;
  }
}

function safeDate(value: unknown): string | undefined {
  if (typeof value !== "string") {
    return undefined;
  }
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? undefined : date.toISOString();
}

function hashedID(value: string): string {
  return createHash("sha256").update(value).digest("hex").slice(0, 24);
}

function decodeEntities(value: string | undefined): string {
  return (value || "")
    .replace(/&#(\d+);/g, (_, code: string) => String.fromCodePoint(Number(code)))
    .replace(/&#x([0-9a-f]+);/gi, (_, code: string) => String.fromCodePoint(Number.parseInt(code, 16)))
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, "\"")
    .replace(/&#039;|&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">");
}
