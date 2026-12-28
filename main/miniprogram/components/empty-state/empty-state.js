Component({
  properties: {
    title: {
      type: String,
      value: "这里还没有内容"
    },
    text: {
      type: String,
      value: "开始使用 Kwils 后，内容会自动沉淀在这里。"
    },
    actionText: {
      type: String,
      value: ""
    }
  },
  methods: {
    onAction() {
      this.triggerEvent("action");
    }
  }
});
