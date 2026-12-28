# Kwils 官网最终交付版

Kwils 官网是面向羽毛球玩家、球馆、赛事组织者、社群和合作伙伴的品牌展示网站。网站负责讲清楚 Kwils 的产品定位、AI 智能录像能力、AI 高光生成流程、小程序使用边界、智能硬件愿景、社区内容和合作/内测转化。

小程序负责真实使用：录像、导入视频、AI 剪辑、云空间、录像库、会员和社区。官网不是小程序网页版，也不承载真实录像处理。

## 技术栈

- Next.js App Router
- React
- TypeScript
- Tailwind CSS
- Framer Motion
- lucide-react

## 安装依赖

```bash
npm install
```

## 本地运行

```bash
npm run dev
```

默认访问：

```text
http://localhost:3000
```

如果 3000 端口被占用，Next.js 会提示使用其他端口。

## 内测门禁

官网根路径使用受保护的内测门禁：

1. 原有开场动画先播放。
2. 动画结束后显示内测门禁页。
3. 服务器校验授权后跳转到 `/preview`。
4. 未授权 `/preview`、分享页和 `/api/` 请求由服务器拒绝。

门禁密码不写入前端、静态 HTML、日志或文档。生产服务器只保存带随机盐的密码哈希和私有签名密钥。详细规则见 [docs/beta-access-gate.md](/Users/kwils/Documents/New project/docs/beta-access-gate.md)。

## 页面结构

- 顶部导航 Navbar
- Hero 首屏真实视频大片位
- 真实球场场景展示区
- 品牌短片 / 真实影像位
- 产品一句话区
- Before / After 痛点对比区
- 核心能力区真实素材封面
- 小程序真实使用场景区
- AI 高光流程与剪辑时间轴
- 智能硬件愿景区真实场景位
- 年轻运动社区内容流
- 适用人群真实场景区
- 商业合作场景区
- 内测申请表单
- FAQ
- Footer

## 组件结构

```text
app/
  layout.tsx
  page.tsx
  globals.css

components/
  Navbar.tsx
  Hero.tsx
  HeroVideoBackdrop.tsx
  BrandFilm.tsx
  RealScenesSection.tsx
  SceneCard.tsx
  ProductStatement.tsx
  BeforeAfterProblemSection.tsx
  FeatureSection.tsx
  MiniProgramShowcase.tsx
  AIWorkflow.tsx
  AIEditingTimeline.tsx
  HardwareVision.tsx
  CommunitySection.tsx
  VideoCommunityCard.tsx
  AudienceSection.tsx
  PartnershipSection.tsx
  BetaForm.tsx
  FAQ.tsx
  Footer.tsx
  PhoneMockup.tsx
  VideoCard.tsx
  MediaImage.tsx
  MediaVideo.tsx
  SectionTitle.tsx
  IntroAnimation.tsx

lib/
  constants.ts
  media.ts
```

`IntroAnimation.tsx` 保留服务器原有 Kwils 开场动画的视觉、视频源、文案、时序和跳过按钮。该模块属于受保护内容，除非明确要求，不要修改，也不要在部署时覆盖服务器的 `/assets/kwils-opening.mp4` 等开场资产。

`BrandFilm.tsx` 和 `Hero.tsx` 读取 `lib/media.ts` 中的媒体路径。当前前台素材策略以世界级羽毛球赛事氛围、职业训练感和球员文化为主，具体审核标准见 `docs/media-guide.md`、`docs/athlete-media-policy.md` 和 `docs/media-audit.md`。

## 媒体资源目录

真实图片和视频统一放在：

```text
public/media/
  hero/
  scenes/
  features/
  hardware/
  community/
  audience/
  partnership/
  star-culture/
```

所有路径集中在 [lib/media.ts](/Users/kwils/Documents/New project/lib/media.ts)。组件不要散落写死媒体路径。

## 如何替换 Hero 媒体

1. 在 `lib/media.ts` 更新 `heroPoster` 或后续视频字段。
2. Hero 素材应体现专业球馆灯光、高水平对抗、速度感和比赛回放气质。
3. 具体素材等级、评分和审核规则见 [docs/media-guide.md](/Users/kwils/Documents/New project/docs/media-guide.md)。

## 小程序界面

官网默认使用 `PhoneMockup.tsx` 绘制品牌一致的小程序界面，不展示早期测试截图。正式小程序视觉完成后，可以接入真实截图，但必须检查没有个人隐私、真实手机号、订单信息或未授权头像。

## 如何替换真实图片

按 [docs/media-guide.md](/Users/kwils/Documents/New project/docs/media-guide.md) 准备并更新到 [lib/media.ts](/Users/kwils/Documents/New project/lib/media.ts)。已授权球员和赛事素材统一放在 `public/media/star-culture/`；复盘、云端、社区、装备、社团和硬件愿景等场景由 `ProductVisual.tsx` 绘制。

真人照片必须来自已确认授权的外部源或正式拍摄素材，并镜像到同源目录稳定发布。每张真人照片只出现一次；没有语义匹配照片时，使用 `ProductVisual.tsx` 的产品视觉。

## 如何检查前台媒体文案

正式上线前：

1. 打开官网逐屏检查，不应出现素材占位或替换提示类文案。
2. 浏览器 Network 面板检查图片和视频请求均为 200。
3. 执行 [docs/launch-media-checklist.md](/Users/kwils/Documents/New project/docs/launch-media-checklist.md)。

## 如何替换品牌 Logo

当前 Logo 是代码原生的 Kwils 字母标记。后续替换正式 Logo 时：

1. 将 Logo SVG 或 PNG 放入 `public/assets/`。
2. 修改 `components/Navbar.tsx` 和 `components/Footer.tsx` 的品牌区域。
3. 如果是 SVG，优先使用可缩放矢量文件。
4. 保持深色背景和浅色背景下都清晰可读。

## 如何修改内测表单

表单位于：

```text
components/BetaForm.tsx
```

当前字段：

- 姓名
- 身份：球友 / 球馆 / 社团 / 品牌 / 投资合作
- 联系方式
- 所在城市
- 合作或内测想法

当前提交只做本地校验和本地成功反馈，不会发送到服务器。接后端时可以在 `handleSubmit` 中调用 API route、Server Action、CRM、飞书表格、Notion、邮件服务或数据库。

## 如何部署到 Vercel

1. 将项目推送到 GitHub。
2. 在 Vercel 导入仓库。
3. Framework Preset 选择 Next.js。
4. Build Command 使用默认：

```bash
npm run build
```

5. Output Directory 保持默认。
6. 部署前确认真实域名、联系方式、隐私说明和表单后端已配置。

## 如何部署到阿里云服务器

当前项目已配置 `output: "export"`，执行 `npm run build` 后会生成静态目录：

```text
out/
```

如果使用阿里云 ECS + Nginx，推荐流程：

1. 本地构建：

```bash
npm install
npm run build
```

2. 将 `out/` 打包后上传到服务器站点目录。当前 Kwils 服务器部署时必须排除受保护开场动画资产。

3. Nginx 指向该目录：

```nginx
server {
  listen 80;
  server_name your-domain.com;
  root /www/wwwroot/kwils;
  index index.html;

  location / {
    try_files $uri $uri/ /index.html;
  }
}
```

4. 重载 Nginx：

```bash
nginx -t && systemctl reload nginx
```

如果部署到当前 Kwils 阿里云服务器，请使用静态包上传，不要覆盖服务器原开场动画资产。发布包必须排除：

```text
assets/kwils-opening.mp4
assets/kwils-opening-enhanced.mp4
assets/kwils-signature.mp4
assets/kwils-signature-poster.png
```

当前服务器通过 PM2 的 `kwils` 服务读取 `/var/www/kwils/dist/index.html`。发布时需要将压缩包解压到 `/var/www/kwils` 和 `/var/www/kwils/dist`，并在重启前后校验开场动画哈希不变。

```bash
pm2 restart kwils --update-env
```

## 上线内容

以下内容上线前需要按真实进度确认：

- 官网媒体源、球员文化等级和重复图片检查见 `docs/media-audit.md`。
- 小程序 mockup 中的模拟数据。
- 社区卡片中的模拟用户名、点赞和评论数据。
- FAQ 中的内测说明可按真实进度更新。

## 媒体审核文档

媒体审核、球星素材策略和上线前检查集中维护在：

- [docs/media-guide.md](/Users/kwils/Documents/New project/docs/media-guide.md)
- [docs/athlete-media-policy.md](/Users/kwils/Documents/New project/docs/athlete-media-policy.md)
- [docs/media-audit.md](/Users/kwils/Documents/New project/docs/media-audit.md)
- [docs/launch-media-checklist.md](/Users/kwils/Documents/New project/docs/launch-media-checklist.md)

## 后续需要接后端的功能

- 内测/合作申请提交。
- 表单通知或 CRM 入库。
- 真实小程序二维码或跳转能力。
- 真实高光视频、录像库和社区内容接口。
- 用户授权、隐私合规和数据留存策略。
- AI 高光处理进度的真实状态。

## 上线前检查清单

- [ ] 替换真实 Logo。
- [ ] 确认 Hero 素材达到 S/A 级且 9 分以上。
- [ ] 确认真实场景图、功能封面、社区封面、人群图和合作图不重复。
- [ ] 替换真实小程序截图或确认当前 mockup 只用于内测演示。
- [ ] 按 `docs/launch-media-checklist.md` 完成媒体和页面文案检查。
- [ ] 接入内测表单后端。
- [ ] 补齐隐私政策、用户协议和备案信息。
- [ ] 确认 AI 高光和智能硬件文案符合当前真实进度。
- [ ] 运行 `npm install`。
- [ ] 运行 `npm run typecheck`。
- [ ] 运行 `npm run verify:gate`。
- [ ] 运行 `npm run build`。
- [ ] 桌面端检查首页首屏、滚动、CTA、FAQ 和表单。
- [ ] 移动端检查导航折叠菜单、表单、手机 mockup 和无横向滚动。
