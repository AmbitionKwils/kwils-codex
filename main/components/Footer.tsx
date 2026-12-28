const footerGroups = [
  {
    title: "产品",
    links: [
      { label: "小程序", href: "#mini-program" },
      { label: "AI 高光", href: "#ai-highlight" },
      { label: "云端录像", href: "#product" },
      { label: "运动社区", href: "#community" }
    ]
  },
  {
    title: "合作",
    links: [
      { label: "球馆合作", href: "#partners" },
      { label: "赛事合作", href: "#partners" },
      { label: "品牌合作", href: "#partners" },
      { label: "内测申请", href: "#beta" }
    ]
  },
  {
    title: "资源",
    links: [
      { label: "产品愿景", href: "#product" },
      { label: "内测说明", href: "#faq" },
      { label: "联系我们", href: "#beta" }
    ]
  }
];

export default function Footer() {
  return (
    <footer className="bg-night text-white">
      <div className="section-container border-t border-white/10 py-12">
        <div className="grid gap-10 md:grid-cols-[1.2fr_1fr] lg:grid-cols-[1.4fr_1.6fr_.9fr]">
          <div>
            <div className="flex items-center gap-3">
              <span className="grid size-10 place-items-center rounded-2xl bg-white text-sm font-black text-night">
                K
              </span>
              <div>
                <strong className="block text-xl">Kwils</strong>
                <span className="text-sm text-white/[0.48]">AI Badminton Recording Platform</span>
              </div>
            </div>
            <p className="mt-6 max-w-sm text-sm leading-6 text-white/[0.48]">
              面向羽毛球玩家、球馆、赛事和社群的 AI 智能录像与高光生成平台。
            </p>
          </div>

          <div className="grid grid-cols-3 gap-5">
            {footerGroups.map((group) => (
              <div key={group.title}>
                <h3 className="text-sm font-semibold text-white">{group.title}</h3>
                <ul className="mt-4 space-y-3 text-sm text-white/[0.48]">
                  {group.links.map((link) => (
                    <li key={link.label}>
                      <a href={link.href} className="transition hover:text-white">
                        {link.label}
                      </a>
                    </li>
                  ))}
                </ul>
              </div>
            ))}
          </div>

          <div className="rounded-3xl border border-white/10 bg-white/[0.06] p-5">
            <h3 className="text-sm font-semibold">联系方式</h3>
            <p className="mt-4 text-sm leading-6 text-white/[0.48]">内测申请：提交页面底部表单</p>
            <p className="mt-2 text-sm leading-6 text-white/[0.48]">合作沟通：球馆、赛事、社团与品牌合作</p>
          </div>
        </div>

        <div className="mt-10 grid gap-3 border-t border-white/10 pt-6 text-xs text-white/[0.36] md:grid-cols-[1fr_auto_1fr] md:items-center">
          <span>© 2026 Kwils. All rights reserved.</span>
          <a
            href="https://beian.miit.gov.cn/"
            target="_blank"
            rel="noreferrer"
            className="transition hover:text-white md:justify-self-center"
          >
            鲁ICP备2026025908号-2
          </a>
          <span className="md:justify-self-end md:text-right">AI 高光、小程序能力与硬件愿景将按内测节奏逐步开放。</span>
        </div>
      </div>
    </footer>
  );
}
