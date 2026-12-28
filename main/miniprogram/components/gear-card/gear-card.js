Component({
  properties: {
    item: {
      type: Object,
      value: {}
    }
  },
  methods: {
    onFavorite() {
      this.triggerEvent("favorite", { id: this.data.item.id });
    },
    onDetail() {
      this.triggerEvent("detail", { id: this.data.item.id });
    }
  }
});
