import assert from "node:assert/strict";
import { it } from "node:test";
import {
  BadmintonNewsService,
  DeepSeekBadmintonNewsLocalizer
} from "../src/news/badminton-news.service.js";
import type { AIProvider } from "../src/ai/deepseek.provider.js";

it("parses and caches official badminton RSS items", async () => {
  let calls = 0;
  const service = new BadmintonNewsService(
    "https://badminton.example/feed/",
    1_000,
    60_000,
    async () => {
      calls += 1;
      return new Response(`
        <rss>
          <channel>
            <title>Badminton Asia</title>
            <item>
              <guid>news-1</guid>
              <title>Thomas Cup &amp; Uber Cup</title>
              <link>https://badmintonasia.org/news-1/</link>
              <pubDate>Tue, 02 Jun 2026 07:10:00 GMT</pubDate>
              <description><![CDATA[<p>Official tournament update.</p>]]></description>
              <content:encoded><![CDATA[<img src="https://badmintonasia.org/news-1.jpg" />]]></content:encoded>
            </item>
          </channel>
        </rss>
      `, { status: 200 });
    }
  );

  const first = await service.list();
  const second = await service.list();

  assert.equal(calls, 1);
  assert.equal(first.length, 1);
  assert.equal(first[0]?.title, "Thomas Cup & Uber Cup");
  assert.equal(first[0]?.source, "Badminton Asia");
  assert.equal(first[0]?.imageURL, "https://badmintonasia.org/news-1.jpg");
  assert.equal(first[0]?.aiOrganized, false);
  assert.deepEqual(second, first);
});

it("keeps the last successful badminton news response when the upstream feed is temporarily unavailable", async () => {
  let calls = 0;
  const service = new BadmintonNewsService(
    "https://badminton.example/feed/",
    1_000,
    0,
    async () => {
      calls += 1;
      if (calls > 1) {
        throw new Error("offline");
      }
      return new Response(`
        <rss>
          <channel>
            <title>Badminton Asia</title>
            <item>
              <guid>news-1</guid>
              <title>Official tournament update</title>
              <link>https://badmintonasia.org/news-1/</link>
              <pubDate>Tue, 02 Jun 2026 07:10:00 GMT</pubDate>
            </item>
          </channel>
        </rss>
      `, { status: 200 });
    }
  );

  const first = await service.list();
  const fallback = await service.list();

  assert.equal(calls, 2);
  assert.deepEqual(fallback, first);
});

it("localizes badminton news into Chinese app-native articles through the AI provider", async () => {
  const service = new BadmintonNewsService(
    "https://badminton.example/feed/",
    1_000,
    60_000,
    async () => new Response(newsRSS(), { status: 200 }),
    new DeepSeekBadmintonNewsLocalizer(new EchoingLocalizationProvider())
  );

  const items = await service.list();

  assert.equal(items[0]?.localizedTitle, "汤姆斯杯与尤伯杯最新战报");
  assert.equal(items[0]?.localizedSummary, "官方赛事更新，关注团队赛关键进展。");
  assert.match(items[0]?.articleBody || "", /Kwils 内阅读/);
  assert.equal(items[0]?.aiOrganized, true);
});

it("falls back to deterministic local article text when AI news localization fails", async () => {
  const service = new BadmintonNewsService(
    "https://badminton.example/feed/",
    1_000,
    60_000,
    async () => new Response(newsRSS(), { status: 200 }),
    new DeepSeekBadmintonNewsLocalizer(new ThrowingProvider())
  );

  const items = await service.list();

  assert.equal(items.length, 1);
  assert.equal(items[0]?.localizedTitle, "汤姆斯杯 与 尤伯杯");
  assert.match(items[0]?.articleBody || "", /不会跳转到外部浏览器/);
  assert.equal(items[0]?.aiOrganized, false);
});

it("rewrites cover image URLs to the public proxy when an image proxy base is configured", async () => {
  const service = new BadmintonNewsService(
    "https://badminton.example/feed/",
    1_000,
    60_000,
    async () => new Response(`
      <rss>
        <channel>
          <title>Badminton Asia</title>
          <item>
            <guid>news-1</guid>
            <title>Thomas Cup update</title>
            <link>https://badmintonasia.org/news-1/</link>
            <pubDate>Tue, 02 Jun 2026 07:10:00 GMT</pubDate>
            <content:encoded><![CDATA[<img src="https://i0.wp.com/badmintonasia.org/wp-content/x.jpg?ssl=1" />]]></content:encoded>
          </item>
        </channel>
      </rss>
    `, { status: 200 }),
    undefined,
    "https://api.kwils.cn/"
  );

  const items = await service.list();

  assert.equal(
    items[0]?.imageURL,
    "https://api.kwils.cn/community/news/image?src=" +
      encodeURIComponent("https://i0.wp.com/badmintonasia.org/wp-content/x.jpg?ssl=1")
  );
});

class QueueProvider implements AIProvider {
  constructor(private readonly values: unknown[]) {}

  async generateJSON(): Promise<unknown> {
    return this.values.shift();
  }
}

class EchoingLocalizationProvider implements AIProvider {
  async generateJSON(request: { userPrompt: string }): Promise<unknown> {
    const parsed = JSON.parse(request.userPrompt) as { items: Array<{ id: string }> };
    return {
      items: [{
        id: parsed.items[0]?.id,
        localizedTitle: "汤姆斯杯与尤伯杯最新战报",
        localizedSummary: "官方赛事更新，关注团队赛关键进展。",
        articleBody: "官方赛事更新已经整理成中文资讯。\n\n球友可以在 Kwils 内阅读并讨论。"
      }]
    };
  }
}

class ThrowingProvider implements AIProvider {
  async generateJSON(): Promise<unknown> {
    throw new Error("AI unavailable");
  }
}

function newsRSS(): string {
  return `
    <rss>
      <channel>
        <title>Badminton Asia</title>
        <item>
          <guid>news-1</guid>
          <title>Thomas Cup &amp; Uber Cup</title>
          <link>https://badmintonasia.org/news-1/</link>
          <pubDate>Tue, 02 Jun 2026 07:10:00 GMT</pubDate>
          <description><![CDATA[<p>Official tournament update.</p>]]></description>
          <content:encoded><![CDATA[<img src="https://badmintonasia.org/news-1.jpg" />]]></content:encoded>
        </item>
      </channel>
    </rss>
  `;
}
