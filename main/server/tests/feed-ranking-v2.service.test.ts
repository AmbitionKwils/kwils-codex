import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { FeedRankingService, FeedRankingV2Service } from "../src/community/feed-ranking.service.js";

describe("FeedRankingV2Service", () => {
  it("keeps V1 available while V2 filters and diversifies 120 candidates", () => {
    const candidates = Array.from({ length: 120 }, (_, index) => ({
      id: `post-${index}`,
      authorId: index < 12 ? "same-author" : `author-${index % 17}`,
      createdAt: new Date(Date.now() - index * 60_000).toISOString(),
      likes: 120 - index,
      comments: index % 8,
      favorites: index % 5,
      category: index % 3 === 0 ? "highlight" : "training",
      followingAuthor: index % 11 === 0,
      location: index % 7 === 0 ? "青岛市南" : null,
      moderationState: index === 118 ? "removed" as const : "visible" as const,
      hidden: index === 119
    }));

    const v1 = new FeedRankingService().rank(candidates);
    const v2 = new FeedRankingV2Service().rank(candidates, { homeCity: "青岛" });

    assert.equal(v1.length, 120);
    assert.equal(v2.length, 118);
    assert.equal(new Set(v2.map((post) => post.id)).size, 118);
    assert.ok(v2.every((post) => post.rankingVersion === "v2"));
    for (let index = 2; index < v2.length; index += 1) {
      const authors = v2.slice(index - 2, index + 1).map((post) => post.authorId);
      assert.equal(authors[0] && authors.every((author) => author === authors[0]), false);
    }
  });

  it("applies the already-seen rule before scoring", () => {
    const post = {
      id: "seen",
      authorId: "author",
      createdAt: new Date().toISOString(),
      likes: 10,
      comments: 1,
      favorites: 1,
      category: "highlight"
    };
    const result = new FeedRankingV2Service().rank([post], { seenPostIds: new Set([post.id]) });
    assert.deepEqual(result, []);
  });
});
