Component({
  properties: {
    item: {
      type: Object,
      value: {},
      observer(value) {
        const author = value.author || "K";
        this.setData({
          avatarLetter: author.slice(0, 1)
        });
      }
    }
  },
  data: {
    commentText: "",
    avatarLetter: "K"
  },
  methods: {
    onLike() {
      this.triggerEvent("like", { id: this.data.item.id });
    },
    onFavorite() {
      this.triggerEvent("favorite", { id: this.data.item.id });
    },
    onCommentInput(event) {
      this.setData({ commentText: event.detail.value });
    },
    onCommentConfirm() {
      const text = this.data.commentText.trim();
      if (!text) return;
      this.triggerEvent("comment", { id: this.data.item.id, text });
      this.setData({ commentText: "" });
    }
  }
});
