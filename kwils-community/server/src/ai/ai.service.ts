import { z } from "zod";
import { AppError } from "../errors/app-error.js";
import type { AIProvider } from "./deepseek.provider.js";

export const reviewSummaryRequestSchema = z.object({
  text: z.string().trim().min(1, "训练描述不能为空。").max(2_000, "训练描述不能超过 2000 字。")
});

export const videoTitleRequestSchema = z.object({
  type: z.string().trim().min(1, "视频类型不能为空。").max(40, "视频类型不能超过 40 字。"),
  tags: z.array(z.string().trim().min(1).max(30)).max(12, "标签不能超过 12 个。"),
  note: z.string().trim().min(1, "视频说明不能为空。").max(600, "视频说明不能超过 600 字。")
});

export const communityCaptionRequestSchema = z.object({
  title: z.string().trim().min(1, "标题不能为空。").max(120, "标题不能超过 120 字。"),
  tags: z.array(z.string().trim().min(1).max(30)).max(12, "标签不能超过 12 个。"),
  style: z.string().trim().min(1, "文案风格不能为空。").max(40, "文案风格不能超过 40 字。")
});

export const trainingTextAssistantRequestSchema = z.object({
  trainingText: z.string().trim().min(1, "训练描述不能为空。").max(2_000, "训练描述不能超过 2000 字。"),
  videoType: z.string().trim().min(1, "视频类型不能为空。").max(40, "视频类型不能超过 40 字。"),
  tags: z.array(z.string().trim().min(1).max(30)).max(12, "标签不能超过 12 个。").default([]),
  style: z.string().trim().min(1, "文案风格不能为空。").max(40, "文案风格不能超过 40 字。").default("小红书式真实球场笔记")
});

export const reviewSummaryResponseSchema = z.object({
  summary: z.string().trim().min(1),
  problems: z.array(z.string().trim().min(1)).min(1).max(6),
  suggestions: z.array(z.string().trim().min(1)).min(1).max(6),
  nextTrainingFocus: z.string().trim().min(1)
});

export const videoTitleResponseSchema = z.object({
  title: z.string().trim().min(1).max(120)
});

export const communityCaptionResponseSchema = z.object({
  caption: z.string().trim().min(1).max(600),
  hashtags: z.array(z.string().trim().min(1).max(30)).max(8)
});

export const trainingTextAssistantResponseSchema = z.object({
  review: reviewSummaryResponseSchema,
  title: z.string().trim().min(1).max(120),
  caption: z.string().trim().min(1).max(600),
  hashtags: z.array(z.string().trim().min(1).max(30)).min(1).max(8),
  trainingAdvice: z.array(z.string().trim().min(1)).min(1).max(6)
});

export const communityHotFeedResponseSchema = z.object({
  items: z.array(z.object({
    id: z.string().trim().min(1),
    summary: z.string().trim().min(1).max(90),
    tags: z.array(z.string().trim().min(1).max(20)).max(4),
    reason: z.string().trim().min(1).max(50)
  })).max(20)
});

export type CommunityHotFeedCandidate = {
  id: string;
  title: string;
  content: string;
  category: string;
  likes: number;
  comments: number;
  favorites: number;
};

export type ReviewSummaryRequest = z.infer<typeof reviewSummaryRequestSchema>;
export type VideoTitleRequest = z.infer<typeof videoTitleRequestSchema>;
export type CommunityCaptionRequest = z.infer<typeof communityCaptionRequestSchema>;
export type TrainingTextAssistantRequest = {
  trainingText: string;
  videoType: string;
  tags?: string[];
  style?: string;
};

export class AIService {
  constructor(private readonly provider: AIProvider) {}

  async generateReviewSummary(input: ReviewSummaryRequest) {
    const result = await this.provider.generateJSON({
      systemPrompt: [
        "你是 Kwils 羽毛球训练复盘助手。",
        "请基于用户描述给出克制、可执行的中文建议，不要虚构视频识别结果。",
        "只输出 json，不要输出 markdown。",
        'JSON 示例：{"summary":"...","problems":["..."],"suggestions":["..."],"nextTrainingFocus":"..."}'
      ].join("\n"),
      userPrompt: `训练或比赛描述：${input.text}`,
      maxTokens: 800
    });
    return parseAIResult(reviewSummaryResponseSchema, result);
  }

  async generateVideoTitle(input: VideoTitleRequest) {
    const result = await this.provider.generateJSON({
      systemPrompt: [
        "你是 Kwils 羽毛球视频标题助手。",
        "请生成一个真实、简洁、有运动感的中文标题，不要虚构未提供的比分或人物。",
        "只输出 json，不要输出 markdown。",
        'JSON 示例：{"title":"双打最后一分，防守反击打出高光"}'
      ].join("\n"),
      userPrompt: `视频类型：${input.type}\n标签：${input.tags.join("、")}\n补充说明：${input.note}`,
      maxTokens: 180
    });
    return parseAIResult(videoTitleResponseSchema, result);
  }

  async generateCommunityCaption(input: CommunityCaptionRequest) {
    const result = await this.provider.generateJSON({
      systemPrompt: [
        "你是 Kwils 羽毛球社区文案助手。",
        "请生成自然、年轻、不过度夸张的中文发布文案和话题标签，不要虚构地点、比分或人物。",
        "只输出 json，不要输出 markdown。",
        'JSON 示例：{"caption":"...","hashtags":["双打","羽毛球高光"]}'
      ].join("\n"),
      userPrompt: `标题：${input.title}\n标签：${input.tags.join("、")}\n风格：${input.style}`,
      maxTokens: 320
    });
    return parseAIResult(communityCaptionResponseSchema, result);
  }

  async generateTrainingTextAssistant(input: TrainingTextAssistantRequest) {
    const tags = input.tags ?? [];
    const style = input.style ?? "小红书式真实球场笔记";
    const result = await this.provider.generateJSON({
      systemPrompt: [
        "你是 Kwils 羽毛球 AI 第一阶段助手。",
        "当前阶段只基于用户提交的文字生成结构化中文结果，不能声称已识别视频画面、比分、人物或球路。",
        "结果要适合 iOS App 直接展示：训练复盘、标题、发布文案、标签、训练建议。",
        "只输出 json，不要输出 markdown。",
        'JSON 示例：{"review":{"summary":"...","problems":["..."],"suggestions":["..."],"nextTrainingFocus":"..."},"title":"...","caption":"...","hashtags":["..."],"trainingAdvice":["..."]}'
      ].join("\n"),
      userPrompt: [
        `训练描述：${input.trainingText}`,
        `视频类型：${input.videoType}`,
        `已有标签：${tags.join("、") || "无"}`,
        `文案风格：${style}`
      ].join("\n"),
      maxTokens: 1_000
    });
    return parseAIResult(trainingTextAssistantResponseSchema, result);
  }

  async organizeCommunityHotFeed(posts: CommunityHotFeedCandidate[]) {
    const result = await this.provider.generateJSON({
      systemPrompt: [
        "你是 Kwils 羽毛球社区热点编辑。",
        "只能根据输入的真实帖子生成摘要、标签和推荐理由，不能虚构人物、比分、地点或识别结果。",
        "摘要要适合移动端双列卡片，标签聚焦羽毛球技术、比赛、训练、装备或球友生活。",
        "必须保留输入 id，只输出 json，不要输出 markdown。",
        'JSON 示例：{"items":[{"id":"...","summary":"...","tags":["高光","双打"],"reason":"近期互动上升"}]}'
      ].join("\n"),
      userPrompt: JSON.stringify(posts),
      maxTokens: 1_400
    });
    return parseAIResult(communityHotFeedResponseSchema, result).items;
  }
}

function parseAIResult<T>(schema: z.ZodSchema<T>, value: unknown): T {
  const parsed = schema.safeParse(value);
  if (!parsed.success) {
    throw new AppError(
      502,
      "AI_INVALID_RESPONSE",
      "AI 服务返回内容不完整，请重新生成。"
    );
  }
  return parsed.data;
}
