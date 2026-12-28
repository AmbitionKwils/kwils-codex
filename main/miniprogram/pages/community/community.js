const storage = require("../../utils/storage");
const format = require("../../utils/format");

const categories = ["全部", "高光分享", "技术交流", "装备测评", "约球组队", "比赛复盘"];
const postCategories = categories.slice(1);

Page({
  data: {
    categories,
    postCategories,
    activeCategory: "全部",
    posts: [],
    filteredPosts: [],
    showComposer: false,
    newPost: {
      title: "",
      content: "",
      category: "高光分享"
    },
    categoryIndex: 0
  },

  onShow() {
    this.refresh();
  },

  refresh() {
    const posts = storage.getPosts();
    this.setData({ posts }, this.applyFilter);
  },

  selectCategory(event) {
    const category = event.currentTarget.dataset.category;
    this.setData({ activeCategory: category }, this.applyFilter);
  },

  applyFilter() {
    const { posts, activeCategory } = this.data;
    const filteredPosts = activeCategory === "全部"
      ? posts
      : posts.filter((item) => item.category === activeCategory);
    this.setData({ filteredPosts });
  },

  openComposer() {
    this.setData({ showComposer: true });
  },

  closeComposer() {
    this.setData({ showComposer: false });
  },

  onTitleInput(event) {
    this.setData({ "newPost.title": event.detail.value });
  },

  onContentInput(event) {
    this.setData({ "newPost.content": event.detail.value });
  },

  onCategoryChange(event) {
    const categoryIndex = Number(event.detail.value);
    this.setData({
      categoryIndex,
      "newPost.category": this.data.postCategories[categoryIndex]
    });
  },

  submitPost() {
    const post = this.data.newPost;
    if (!post.title.trim() || !post.content.trim()) {
      wx.showToast({
        title: "请填写标题和内容",
        icon: "none"
      });
      return;
    }

    const item = {
      id: format.makeId("post"),
      title: post.title.trim(),
      content: post.content.trim(),
      category: post.category,
      author: "Kwils Player",
      avatar: "",
      likes: 0,
      comments: 0,
      favorites: 0,
      liked: false,
      favorited: false,
      createdAt: format.formatDate(new Date()),
      image: "",
      video: ""
    };

    const posts = storage.addPost(item);
    this.setData({
      posts,
      activeCategory: "全部",
      showComposer: false,
      newPost: {
        title: "",
        content: "",
        category: "高光分享"
      },
      categoryIndex: 0
    }, this.applyFilter);
    wx.showToast({
      title: "帖子已发布",
      icon: "success"
    });
  },

  updatePost(id, updater) {
    const posts = storage.getPosts().map((item) => {
      if (item.id !== id) return item;
      return updater(Object.assign({}, item));
    });
    storage.savePosts(posts);
    this.setData({ posts }, this.applyFilter);
  },

  likePost(event) {
    this.updatePost(event.detail.id, (item) => {
      item.liked = !item.liked;
      item.likes = Math.max(0, item.likes + (item.liked ? 1 : -1));
      return item;
    });
  },

  favoritePost(event) {
    this.updatePost(event.detail.id, (item) => {
      item.favorited = !item.favorited;
      item.favorites = Math.max(0, item.favorites + (item.favorited ? 1 : -1));
      return item;
    });
  },

  commentPost(event) {
    this.updatePost(event.detail.id, (item) => {
      item.comments += 1;
      return item;
    });
    wx.showToast({
      title: "评论已加入复盘",
      icon: "success"
    });
  }
});
