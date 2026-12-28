import assert from "node:assert/strict";
import { describe, it } from "node:test";
import type { AIService } from "../src/ai/ai.service.js";
import { CommunityHotFeedService } from "../src/community/community-hot-feed.service.js";

describe("CommunityHotFeedService", () => {
  it("ranks real posts and applies only matching AI enrichment", async () => {
    const aiService = {
      async organizeCommunityHotFeed() {
        return [{ id: "hot", summary: "多拍防守后的快速反击", tags: ["高光", "防守"], reason: "互动快速上升" }];
      }
    } as AIService;
    const service = new CommunityHotFeedService(aiService, true);
    const posts = await service.organize([
      post("new", 0, 0, 0, 0),
      post("hot", 12, 4, 3, 5)
    ]);

    assert.equal(posts[0].id, "hot");
    assert.equal(posts[0].aiOrganized, true);
    assert.equal(posts[0].aiSummary, "多拍防守后的快速反击");
    assert.deepEqual(posts[0].aiTags, ["高光", "防守"]);
    assert.equal(posts[1].aiOrganized, false);
    assert.equal(posts[1].aiSummary, null);
  });

  it("isolates cached viewer state between feed viewers", async () => {
    let calls = 0;
    const aiService = {
      async organizeCommunityHotFeed() {
        calls += 1;
        return [];
      }
    } as unknown as AIService;
    const service = new CommunityHotFeedService(aiService, true);
    const base = {
      id: "post-1", createdAt: new Date().toISOString(), title: "训练", content: "记录",
      likes: 1, comments: 0, favorites: 0, category: "training"
    };

    const first = await service.organize([{ ...base, liked: true }], { viewerScope: "viewer-a" });
    const second = await service.organize([{ ...base, liked: false }], { viewerScope: "viewer-b" });

    assert.equal(first[0]?.liked, true);
    assert.equal(second[0]?.liked, false);
    assert.equal(calls, 2);
  });

  it("keeps a deterministic real-data feed when AI is disabled", async () => {
    const service = new CommunityHotFeedService({} as AIService, false);
    const posts = await service.organize([post("video", 0, 0, 0, 6)]);

    assert.equal(posts[0].feedReason, "近期发布");
    assert.equal(posts[0].aiOrganized, false);
  });

  it("preserves verified news enrichment instead of relabeling it as mock AI output", async () => {
    const service = new CommunityHotFeedService({} as AIService, false);
    const news = {
      ...post("news", 0, 0, 0, 0),
      aiOrganized: true,
      aiSummary: "官方赛事资讯摘要",
      aiTags: ["赛事", "国际羽联"],
      feedReason: "实时体育热点"
    };

    const posts = await service.organize([news]);

    assert.equal(posts[0].aiOrganized, true);
    assert.equal(posts[0].aiSummary, "官方赛事资讯摘要");
    assert.deepEqual(posts[0].aiTags, ["赛事", "国际羽联"]);
    assert.equal(posts[0].feedReason, "实时体育热点");
  });
});

function post(id: string, likes: number, comments: number, favorites: number, cover: number) {
  return {
    id,
    title: `${id} title`,
    content: `${id} content`,
    category: "高光",
    likes,
    comments,
    favorites,
    createdAt: new Date().toISOString(),
    hasVideoCover: Boolean(cover)
  };
}
