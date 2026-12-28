const storage = require("../../utils/storage");

Page({
  data: {
    user: {},
    recordings: [],
    myPosts: [],
    myGear: [],
    favoritePosts: [],
    favoriteGear: [],
    statCards: []
  },

  onShow() {
    this.refresh();
  },

  refresh() {
    const user = storage.getUser();
    const recordings = storage.getRecordings();
    const posts = storage.getPosts();
    const gear = storage.getGear();
    const myPosts = posts.filter((item) => item.author === "Kwils Player").slice(0, 3);
    const myGear = gear.filter((item) => item.seller === "Kwils Player").slice(0, 3);
    const favoritePosts = posts.filter((item) => item.favorited);
    const favoriteGear = gear.filter((item) => item.favorited);
    const highlights = recordings.filter((item) => item.isHighlight);
    const cloudUsed = user.cloudUsed || 72;
    const cloudTotal = user.cloudTotal || 128;

    this.setData({
      user,
      avatarLetter: (user.nickname || "K").slice(0, 1),
      cloudPercent: Math.min(100, Math.round((cloudUsed / cloudTotal) * 100)),
      cloudLabel: `${cloudUsed}GB / ${cloudTotal}GB`,
      recordings: recordings.slice(0, 3),
      myPosts,
      myGear,
      favoritePosts,
      favoriteGear,
      statCards: [
        { label: "累计比赛", value: user.matches || 128 },
        { label: "累计录像", value: recordings.length },
        { label: "累计高光", value: Math.max(user.highlights || 56, highlights.length) },
        { label: "我的收藏", value: favoritePosts.length + favoriteGear.length }
      ]
    });
  },

  goRecord() {
    wx.switchTab({ url: "/pages/record/record" });
  },

  goCommunity() {
    wx.switchTab({ url: "/pages/community/community" });
  },

  goGear() {
    wx.switchTab({ url: "/pages/gear/gear" });
  },

  playRecord(event) {
    wx.setStorageSync("KWILS_PENDING_PLAY", event.detail.id);
    wx.switchTab({ url: "/pages/record/record" });
  },

  removeRecord(event) {
    const id = event.detail.id;
    const recordings = storage.getRecordings().filter((item) => item.id !== id);
    storage.saveRecordings(recordings);
    this.refresh();
  },

  likePost(event) {
    const posts = storage.getPosts().map((item) => {
      if (item.id !== event.detail.id) return item;
      const liked = !item.liked;
      return Object.assign({}, item, {
        liked,
        likes: Math.max(0, item.likes + (liked ? 1 : -1))
      });
    });
    storage.savePosts(posts);
    this.refresh();
  },

  favoritePost(event) {
    const posts = storage.getPosts().map((item) => {
      if (item.id !== event.detail.id) return item;
      const favorited = !item.favorited;
      return Object.assign({}, item, {
        favorited,
        favorites: Math.max(0, item.favorites + (favorited ? 1 : -1))
      });
    });
    storage.savePosts(posts);
    this.refresh();
  },

  commentPost(event) {
    const posts = storage.getPosts().map((item) => {
      if (item.id !== event.detail.id) return item;
      return Object.assign({}, item, { comments: item.comments + 1 });
    });
    storage.savePosts(posts);
    this.refresh();
  },

  favoriteGear(event) {
    const id = event.detail.id;
    const gear = storage.getGear().map((item) => {
      if (item.id !== id) return item;
      const favorited = !item.favorited;
      return Object.assign({}, item, {
        favorited,
        likes: Math.max(0, item.likes + (favorited ? 1 : -1))
      });
    });
    storage.saveGear(gear);
    this.refresh();
  }
});
