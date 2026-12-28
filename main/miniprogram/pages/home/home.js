const storage = require("../../utils/storage");

Page({
  data: {
    user: {},
    stats: [],
    recentRecordings: [],
    hotPosts: [],
    venues: []
  },

  onShow() {
    this.refresh();
  },

  refresh() {
    const user = storage.getUser();
    const recordings = storage.getRecordings();
    const posts = storage.getPosts();
    const venues = storage.getVenues();
    const highlights = recordings.filter((item) => item.isHighlight);
    const cloudUsed = user.cloudUsed || 72;
    const cloudTotal = user.cloudTotal || 128;

    this.setData({
      user,
      cloudPercent: Math.min(100, Math.round((cloudUsed / cloudTotal) * 100)),
      cloudLabel: `${cloudUsed}GB / ${cloudTotal}GB`,
      aiQueue: user.aiStatus || "AI 正在分析 2 段回合",
      stats: [
        { label: "今日录像", value: "3", unit: "场", tag: "LIVE" },
        { label: "本周高光", value: `${Math.max(12, highlights.length)}`, unit: "个", tag: "AI" },
        { label: "状态评分", value: user.formScore || 91, unit: "/100", tag: "FORM" },
        { label: "云空间", value: `${Math.min(100, Math.round((cloudUsed / cloudTotal) * 100))}`, unit: "%", tag: "PRO" }
      ],
      recentRecordings: recordings.slice(0, 2),
      hotPosts: posts.slice().sort((a, b) => b.likes - a.likes).slice(0, 2),
      venues: venues.slice(0, 2)
    });
  },

  goRecord() {
    wx.switchTab({ url: "/pages/record/record" });
  },

  goCommunity() {
    wx.switchTab({ url: "/pages/community/community" });
  },

  playRecording(event) {
    wx.switchTab({ url: "/pages/record/record" });
    wx.setStorageSync("KWILS_PENDING_PLAY", event.detail.id);
  },

  updatePost(id, updater) {
    const posts = storage.getPosts().map((post) => {
      if (post.id !== id) return post;
      return updater(post);
    });
    storage.savePosts(posts);
    this.refresh();
  },

  likePost(event) {
    this.updatePost(event.detail.id, (post) => ({
      ...post,
      liked: !post.liked,
      likes: post.liked ? Math.max(0, post.likes - 1) : post.likes + 1
    }));
  },

  favoritePost(event) {
    this.updatePost(event.detail.id, (post) => ({
      ...post,
      favorited: !post.favorited,
      favorites: post.favorited ? Math.max(0, post.favorites - 1) : post.favorites + 1
    }));
  },

  commentPost(event) {
    if (!event.detail.text) return;
    this.updatePost(event.detail.id, (post) => ({
      ...post,
      comments: post.comments + 1
    }));
  }
});
