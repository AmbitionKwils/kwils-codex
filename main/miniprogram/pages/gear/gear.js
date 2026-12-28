const storage = require("../../utils/storage");
const format = require("../../utils/format");

const categories = ["全部", "球拍", "球鞋", "球包", "球线", "护具", "二手装备"];
const gearCategories = categories.slice(1);
const conditions = ["全新", "99新", "95新", "9成新", "轻度使用", "训练自用"];

Page({
  data: {
    categories,
    gearCategories,
    conditions,
    activeCategory: "全部",
    items: [],
    filteredItems: [],
    showPublisher: false,
    detailItem: null,
    categoryIndex: 0,
    conditionIndex: 2,
    newGear: {
      name: "",
      category: "球拍",
      price: "",
      condition: "95新",
      description: ""
    }
  },

  onShow() {
    this.refresh();
  },

  refresh() {
    const items = storage.getGear();
    this.setData({ items }, this.applyFilter);
  },

  selectCategory(event) {
    this.setData({
      activeCategory: event.currentTarget.dataset.category
    }, this.applyFilter);
  },

  applyFilter() {
    const { items, activeCategory } = this.data;
    const filteredItems = activeCategory === "全部"
      ? items
      : items.filter((item) => item.category === activeCategory);
    this.setData({ filteredItems });
  },

  openPublisher() {
    this.setData({ showPublisher: true });
  },

  closePublisher() {
    this.setData({ showPublisher: false });
  },

  onNameInput(event) {
    this.setData({ "newGear.name": event.detail.value });
  },

  onPriceInput(event) {
    this.setData({ "newGear.price": event.detail.value });
  },

  onDescriptionInput(event) {
    this.setData({ "newGear.description": event.detail.value });
  },

  onCategoryChange(event) {
    const categoryIndex = Number(event.detail.value);
    this.setData({
      categoryIndex,
      "newGear.category": this.data.gearCategories[categoryIndex]
    });
  },

  onConditionChange(event) {
    const conditionIndex = Number(event.detail.value);
    this.setData({
      conditionIndex,
      "newGear.condition": this.data.conditions[conditionIndex]
    });
  },

  publishGear() {
    const gear = this.data.newGear;
    const price = Number(gear.price);
    if (!gear.name.trim() || !price || price <= 0) {
      wx.showToast({
        title: "请填写装备和有效价格",
        icon: "none"
      });
      return;
    }

    const item = {
      id: format.makeId("gear"),
      name: gear.name.trim(),
      category: gear.category,
      price,
      condition: gear.condition,
      seller: "Kwils Player",
      description: gear.description.trim() || "这是一件来自真实球场场景的羽毛球装备。",
      image: "",
      likes: 0,
      favorited: false,
      createdAt: format.formatDate(new Date())
    };

    const items = storage.addGear(item);
    this.setData({
      items,
      activeCategory: "全部",
      showPublisher: false,
      categoryIndex: 0,
      conditionIndex: 2,
      newGear: {
        name: "",
        category: "球拍",
        price: "",
        condition: "95新",
        description: ""
      }
    }, this.applyFilter);
    wx.showToast({
      title: "装备已发布",
      icon: "success"
    });
  },

  toggleFavorite(event) {
    const id = (event.detail && event.detail.id) || event.currentTarget.dataset.id;
    let nextDetailItem = this.data.detailItem;
    const items = storage.getGear().map((item) => {
      if (item.id !== id) return item;
      const favorited = !item.favorited;
      const nextItem = Object.assign({}, item, {
        favorited,
        likes: Math.max(0, item.likes + (favorited ? 1 : -1))
      });
      nextDetailItem = nextItem;
      return nextItem;
    });
    storage.saveGear(items);
    this.setData({
      items,
      detailItem: nextDetailItem
    }, this.applyFilter);
  },

  showDetail(event) {
    const target = storage.getGear().find((item) => item.id === event.detail.id);
    this.setData({ detailItem: target || null });
  },

  closeDetail() {
    this.setData({ detailItem: null });
  }
});
