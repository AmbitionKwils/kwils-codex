const format = require("../../utils/format");

Component({
  properties: {
    item: {
      type: Object,
      value: {},
      observer(value) {
        this.setData({
          durationLabel: format.durationText(value.duration || 0),
          coverTone: value.coverTone || "lime",
          aiStatus: value.aiStatus || (value.isHighlight ? "AI 高光已就绪" : "AI 分析中")
        });
      }
    },
    showDelete: {
      type: Boolean,
      value: true
    }
  },
  data: {
    durationLabel: "00:00",
    coverTone: "lime",
    aiStatus: "AI 分析中"
  },
  methods: {
    onPlay() {
      this.triggerEvent("play", { id: this.data.item.id });
    },
    onDelete() {
      this.triggerEvent("delete", { id: this.data.item.id });
    }
  }
});
