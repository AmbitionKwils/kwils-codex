import type { AIService, CommunityHotFeedCandidate } from "../ai/ai.service.js";
import { FeedRankingService, FeedRankingV2Service } from "./feed-ranking.service.js";

export type CommunityFeedPost = CommunityHotFeedCandidate & {
    createdAt: string;
    hasVideoCover?: boolean;
    followingAuthor?: boolean;
    feedReason?: string;
    aiSummary?: string | null;
    aiTags?: string[];
    aiOrganized?: boolean;
  [key: string]: unknown;
};

type OrganizedPost = CommunityFeedPost & {
  hotScore: number;
  feedReason: string;
  aiSummary: string | null;
  aiTags: string[];
  aiOrganized: boolean;
};

type CacheEntry = {
  signature: string;
  expiresAt: number;
  posts: OrganizedPost[];
};

type CommunityFeedContext = {
  homeCity?: string | null;
  viewerScope?: string;
};

export class CommunityHotFeedService {
  private cache?: CacheEntry;

  constructor(
    private readonly aiService: AIService,
    private readonly aiEnabled: boolean,
    private readonly cacheTtlMs = 5 * 60_000,
    private readonly ranking = new FeedRankingService(),
    private readonly rankingV2 = new FeedRankingV2Service()
  ) {}

  async organize(
    posts: CommunityFeedPost[],
    context: CommunityFeedContext = {},
    rankingVersion: "v1" | "v2" = "v1"
  ): Promise<OrganizedPost[]> {
    const ranked = (rankingVersion === "v2" ? this.rankingV2.rank(posts, context) : this.ranking.rank(posts, context))
      .map((post) => ({ ...post, hotScore: post.rankScore }));

    const base = ranked.map((post) => ({
      ...post,
      feedReason: post.feedReason ?? post.rankReason ?? "社区新内容",
      aiSummary: post.aiSummary ?? null,
      aiTags: post.aiTags ?? [],
      aiOrganized: post.aiOrganized ?? false
    }));
    if (!this.aiEnabled || base.length === 0) {
      return base;
    }

    const signature = `${rankingVersion}|${context.viewerScope ?? "anonymous"}|${context.homeCity?.trim().toLowerCase() ?? ""}|${ranked
      .map((post) => `${post.id}:${post.likes}:${post.comments}:${post.favorites}:${post.followingAuthor ? 1 : 0}`)
      .join("|")}`;
    if (this.cache?.signature === signature && this.cache.expiresAt > Date.now()) {
      return this.cache.posts;
    }

    try {
      const enrichment = await this.aiService.organizeCommunityHotFeed(ranked.slice(0, 20));
      const byID = new Map(enrichment.map((item) => [item.id, item]));
      const organized = base.map((post) => {
        const item = byID.get(post.id);
        return item ? {
          ...post,
          feedReason: item.reason,
          aiSummary: item.summary,
          aiTags: item.tags,
          aiOrganized: true
        } : post;
      });
      this.cache = { signature, expiresAt: Date.now() + this.cacheTtlMs, posts: organized };
      return organized;
    } catch {
      return base;
    }
  }
}
