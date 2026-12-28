const user = {
  id: "u_kwils_001",
  nickname: "Kwils Player",
  avatar: "",
  level: "LV.8 城市双打选手",
  badge: "PRO MATCH",
  membership: "Kwils Pro",
  membershipUntil: "2026.12",
  cloudUsed: 72,
  cloudTotal: 128,
  aiStatus: "AI 正在分析 2 段回合",
  formScore: 91,
  matches: 128,
  highlights: 56,
  videos: 3,
  homeVenue: "青岛羽羽中心",
  partner: "阿伟",
  bestMoment: "连续得分 8 分",
  weeklyHours: 7.5
};

const recordings = [
  {
    id: "video_seed_1",
    title: "周三双打训练回放",
    courtName: "青岛羽羽中心 · 3号场",
    duration: 426,
    createdAt: "2026-05-10 20:18",
    tempVideoPath: "",
    tempThumbPath: "",
    tags: ["双打", "训练", "多拍"],
    isHighlight: true,
    intensity: "HIGH",
    scoreline: "21-17",
    aiStatus: "AI 已生成 9 个高光",
    coverTone: "lime",
    metrics: [
      { label: "回合", value: "46" },
      { label: "最长拍", value: "38" }
    ]
  },
  {
    id: "video_seed_2",
    title: "反手接杀专项",
    courtName: "市北运动公园 · 2号场",
    duration: 318,
    createdAt: "2026-05-09 19:42",
    tempVideoPath: "",
    tempThumbPath: "",
    tags: ["反手", "步法"],
    isHighlight: false,
    intensity: "FOOTWORK",
    scoreline: "专项",
    aiStatus: "姿态识别完成",
    coverTone: "blue",
    metrics: [
      { label: "启动", value: "31" },
      { label: "失位", value: "6" }
    ]
  },
  {
    id: "video_seed_3",
    title: "队内积分赛第二局",
    courtName: "青岛羽羽中心 · 1号场",
    duration: 612,
    createdAt: "2026-05-08 21:05",
    tempVideoPath: "",
    tempThumbPath: "",
    tags: ["比赛", "复盘"],
    isHighlight: true,
    intensity: "MATCH",
    scoreline: "19-21",
    aiStatus: "AI 复盘待确认",
    coverTone: "orange",
    metrics: [
      { label: "杀球", value: "18" },
      { label: "连得", value: "8" }
    ]
  }
];

const posts = [
  {
    id: "post_seed_1",
    title: "这次防守反击终于打出来了",
    content: "昨晚回看 Kwils 录像，发现自己第三拍开始回位更快，连续两个回合都抢到了反击点。",
    category: "高光分享",
    author: "林川",
    avatar: "",
    likes: 42,
    comments: 8,
    favorites: 11,
    liked: false,
    favorited: false,
    createdAt: "2026-05-10 12:30",
    image: "",
    video: "",
    badge: "高光创作者",
    sportTag: "DEFENSE TO ATTACK",
    aiStatus: "AI 标记关键转折",
    heat: "4.8K"
  },
  {
    id: "post_seed_2",
    title: "双打后场被压制时，前场应该怎么站？",
    content: "看了几段自己的比赛，发现对面连续平抽时我和搭档站位有点重叠，想听听大家建议。",
    category: "技术交流",
    author: "阿伟",
    avatar: "",
    likes: 18,
    comments: 15,
    favorites: 6,
    liked: false,
    favorited: false,
    createdAt: "2026-05-09 22:16",
    image: "",
    video: "",
    badge: "战术提问",
    sportTag: "DOUBLES ROTATION",
    aiStatus: "等待球友批注",
    heat: "1.2K"
  },
  {
    id: "post_seed_3",
    title: "青岛羽羽中心周五晚约一组混双",
    content: "水平 4.0 左右，想找稳定搭档一起练轮转，有录像复盘更好。",
    category: "约球组队",
    author: "Mia",
    avatar: "",
    likes: 9,
    comments: 5,
    favorites: 3,
    liked: false,
    favorited: false,
    createdAt: "2026-05-09 10:04",
    image: "",
    video: "",
    badge: "约球认证",
    sportTag: "MIXED DOUBLES",
    aiStatus: "场馆档期可用",
    heat: "680"
  }
];

const gear = [
  {
    id: "gear_seed_1",
    name: "YONEX ASTROX 77 PRO",
    category: "球拍",
    price: 980,
    condition: "95新",
    seller: "林川",
    description: "适合连续进攻，拍框稳定，已换 27 磅 BG80。",
    image: "",
    likes: 28,
    favorited: false,
    createdAt: "2026-05-10 09:20"
  },
  {
    id: "gear_seed_2",
    name: "VICTOR P9200II 球鞋",
    category: "球鞋",
    price: 520,
    condition: "9成新",
    seller: "阿伟",
    description: "保护性强，适合体重大、启动多的双打选手。",
    image: "",
    likes: 14,
    favorited: false,
    createdAt: "2026-05-08 18:11"
  },
  {
    id: "gear_seed_3",
    name: "Kawasaki KSB-65TI 羽线",
    category: "球线",
    price: 42,
    condition: "全新",
    seller: "羽羽中心前台",
    description: "弹性清脆，适合追求控球和声音反馈的球友。",
    image: "",
    likes: 21,
    favorited: false,
    createdAt: "2026-05-07 16:45"
  }
];

const venues = [
  {
    id: "venue_1",
    name: "青岛羽羽中心",
    distance: "1.8km",
    feature: "已预留多机位部署位",
    courts: 12,
    activity: "周末双打积分赛"
  },
  {
    id: "venue_2",
    name: "市北运动公园羽毛球馆",
    distance: "3.4km",
    feature: "适合训练复盘",
    courts: 8,
    activity: "教练公开课"
  }
];

module.exports = {
  user,
  recordings,
  posts,
  gear,
  venues
};
