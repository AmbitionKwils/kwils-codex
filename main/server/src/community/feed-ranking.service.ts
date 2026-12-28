export type FeedRankingConfiguration = Readonly<{
  recency: number;
  engagement: number;
  followRelation: number;
  localRelevance: number;
  diversityPenalty: number;
  recencyWindowHours: number;
}>;

export const feedRankingV1Configuration: FeedRankingConfiguration = Object.freeze({
  recency: 36,
  engagement: 4,
  followRelation: 18,
  localRelevance: 10,
  diversityPenalty: 8,
  recencyWindowHours: 96
});

export type RankablePost = {
  id: string;
  authorId?: string;
  createdAt: string;
  likes: number;
  comments: number;
  favorites: number;
  category: string;
  followingAuthor?: boolean;
  location?: string | null;
  moderationState?: "pending" | "visible" | "limited" | "removed";
  blocked?: boolean;
  hidden?: boolean;
  [key: string]: unknown;
};

export type RankedPost<T extends RankablePost> = T & {
  rankScore: number;
  rankReason: string;
};

export class FeedRankingService {
  constructor(private readonly configuration = feedRankingV1Configuration) {}

  rank<T extends RankablePost>(posts: T[], context: { homeCity?: string | null } = {}): RankedPost<T>[] {
    const scored = posts.map((post) => this.score(post, context));
    scored.sort((left, right) => right.rankScore - left.rankScore || right.createdAt.localeCompare(left.createdAt));

    const categoryCounts = new Map<string, number>();
    return scored.map((post) => {
      const seen = categoryCounts.get(post.category) ?? 0;
      categoryCounts.set(post.category, seen + 1);
      if (seen === 0) return post;
      return {
        ...post,
        rankScore: round(post.rankScore - seen * this.configuration.diversityPenalty),
        rankReason: `${post.rankReason} · 内容多样性调整`
      };
    }).sort((left, right) => right.rankScore - left.rankScore || right.createdAt.localeCompare(left.createdAt));
  }

  private score<T extends RankablePost>(post: T, context: { homeCity?: string | null }): RankedPost<T> {
    const ageHours = Math.max(0, (Date.now() - Date.parse(post.createdAt)) / 3_600_000);
    const recency = Math.max(0, 1 - ageHours / this.configuration.recencyWindowHours) * this.configuration.recency;
    const engagementUnits = post.likes + post.comments * 1.5 + post.favorites * 1.25;
    const engagement = Math.log1p(Math.max(0, engagementUnits)) * this.configuration.engagement;
    const following = post.followingAuthor ? this.configuration.followRelation : 0;
    const local = context.homeCity && post.location?.toLowerCase().includes(context.homeCity.toLowerCase())
      ? this.configuration.localRelevance
      : 0;
    const reasons = [
      recency > 12 ? "近期发布" : null,
      engagement > 4 ? "互动上升" : null,
      following > 0 ? "已关注作者" : null,
      local > 0 ? "同城内容" : null
    ].filter((value): value is string => Boolean(value));
    return {
      ...post,
      rankScore: round(recency + engagement + following + local),
      rankReason: reasons.join(" · ") || "社区新内容"
    };
  }
}

export type FeedRankingV2Configuration = Readonly<{
  recency: number;
  engagement: number;
  followRelation: number;
  localRelevance: number;
  popularThreshold: number;
  recencyWindowHours: number;
  maximumConsecutiveAuthorPosts: number;
}>;

export const feedRankingV2Configuration: FeedRankingV2Configuration = Object.freeze({
  recency: 32,
  engagement: 5,
  followRelation: 22,
  localRelevance: 12,
  popularThreshold: 8,
  recencyWindowHours: 120,
  maximumConsecutiveAuthorPosts: 2
});

export type FeedCandidateSource = "following" | "recent" | "popular" | "local";

export type RankedV2Post<T extends RankablePost> = RankedPost<T> & {
  candidateSource: FeedCandidateSource;
  rankingVersion: "v2";
};

export class FeedRankingV2Service {
  constructor(private readonly configuration = feedRankingV2Configuration) {}

  rank<T extends RankablePost>(
    posts: T[],
    context: { homeCity?: string | null; seenPostIds?: ReadonlySet<string> } = {}
  ): RankedV2Post<T>[] {
    const candidates = this.generateCandidates(posts, context)
      .filter(({ post }) => this.isEligible(post, context))
      .map(({ post, source }) => this.score(post, source, context));
    candidates.sort((left, right) => right.rankScore - left.rankScore || right.createdAt.localeCompare(left.createdAt));
    return this.applyDiversity(candidates);
  }

  private generateCandidates<T extends RankablePost>(
    posts: T[],
    context: { homeCity?: string | null }
  ): Array<{ post: T; source: FeedCandidateSource }> {
    return posts.map((post) => {
      if (post.followingAuthor) return { post, source: "following" };
      if (isLocal(post, context.homeCity)) return { post, source: "local" };
      if (engagementUnits(post) >= this.configuration.popularThreshold) return { post, source: "popular" };
      return { post, source: "recent" };
    });
  }

  private isEligible<T extends RankablePost>(
    post: T,
    context: { seenPostIds?: ReadonlySet<string> }
  ): boolean {
    if (post.blocked || post.hidden || context.seenPostIds?.has(post.id)) return false;
    return (post.moderationState ?? "visible") === "visible";
  }

  private score<T extends RankablePost>(
    post: T,
    source: FeedCandidateSource,
    context: { homeCity?: string | null }
  ): RankedV2Post<T> {
    const ageHours = Math.max(0, (Date.now() - Date.parse(post.createdAt)) / 3_600_000);
    const recency = Math.max(0, 1 - ageHours / this.configuration.recencyWindowHours) * this.configuration.recency;
    const engagement = Math.log1p(Math.max(0, engagementUnits(post))) * this.configuration.engagement;
    const following = post.followingAuthor ? this.configuration.followRelation : 0;
    const local = isLocal(post, context.homeCity) ? this.configuration.localRelevance : 0;
    const sourceReason: Record<FeedCandidateSource, string> = {
      following: "关注作者",
      recent: "近期内容",
      popular: "社区热门",
      local: "同城内容"
    };
    return {
      ...post,
      candidateSource: source,
      rankingVersion: "v2",
      rankScore: round(recency + engagement + following + local),
      rankReason: `${sourceReason[source]} · Ranking V2`
    };
  }

  private applyDiversity<T extends RankablePost>(posts: RankedV2Post<T>[]): RankedV2Post<T>[] {
    const remaining = [...posts];
    const result: RankedV2Post<T>[] = [];
    while (remaining.length > 0) {
      const recentAuthors = result.slice(-this.configuration.maximumConsecutiveAuthorPosts).map((post) => post.authorId);
      const repeatedAuthor = recentAuthors.length === this.configuration.maximumConsecutiveAuthorPosts
        && recentAuthors.every((author) => author && author === recentAuthors[0]);
      const nextIndex = repeatedAuthor
        ? remaining.findIndex((post) => !post.authorId || post.authorId !== recentAuthors[0])
        : 0;
      const selectedIndex = nextIndex >= 0 ? nextIndex : 0;
      const [selected] = remaining.splice(selectedIndex, 1);
      result.push(selectedIndex === 0 ? selected : {
        ...selected,
        rankReason: `${selected.rankReason} · 作者多样性调整`
      });
    }
    return result;
  }
}

function engagementUnits(post: RankablePost): number {
  return post.likes + post.comments * 1.5 + post.favorites * 1.25;
}

function isLocal(post: RankablePost, homeCity?: string | null): boolean {
  return Boolean(homeCity && post.location?.toLowerCase().includes(homeCity.toLowerCase()));
}

function round(value: number) {
  return Math.round(value * 100) / 100;
}
