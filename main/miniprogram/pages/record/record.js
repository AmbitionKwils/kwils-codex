const storage = require("../../utils/storage");
const format = require("../../utils/format");

Page({
  data: {
    mode: "camera",
    isRecording: false,
    cameraReady: true,
    devicePosition: "back",
    recordSeconds: 0,
    recordSecondsText: "00:00",
    playbackPath: "",
    selectedRecordId: "",
    courtName: "青岛羽羽中心 · 3号场",
    recordings: [],
    todayCount: 0,
    highlightCount: 0
  },

  onLoad() {
    this.cameraContext = wx.createCameraContext();
  },

  onShow() {
    this.refresh();
    const pendingId = wx.getStorageSync("KWILS_PENDING_PLAY");
    if (pendingId) {
      wx.removeStorageSync("KWILS_PENDING_PLAY");
      this.playById(pendingId);
    }
  },

  onUnload() {
    this.clearTimer();
  },

  refresh() {
    const recordings = storage.getRecordings();
    this.setData({
      recordings,
      todayCount: Math.max(3, recordings.slice(0, 3).length),
      highlightCount: recordings.filter((item) => item.isHighlight).length
    });
  },

  setMode(event) {
    const mode = event.currentTarget.dataset.mode;
    this.setData({
      mode,
      playbackPath: "",
      selectedRecordId: ""
    });
  },

  onCourtInput(event) {
    this.setData({ courtName: event.detail.value });
  },

  toggleRecording() {
    if (this.data.isRecording) {
      this.stopRecord();
      return;
    }
    this.startRecord();
  },

  startRecord() {
    if (this.data.isRecording) return;
    if (this.data.mode !== "camera") {
      this.chooseMedia();
      return;
    }

    this.setData({
      isRecording: true,
      recordSeconds: 0,
      recordSecondsText: "00:00",
      playbackPath: "",
      selectedRecordId: ""
    });
    this.startTimer();

    this.cameraContext.startRecord({
      timeoutCallback: () => this.stopRecord(),
      fail: () => {
        this.clearTimer();
        this.setData({ isRecording: false, cameraReady: false });
        wx.showToast({
          title: "摄像头不可用，可选择视频",
          icon: "none"
        });
      }
    });
  },

  stopRecord() {
    if (!this.data.isRecording) return;
    this.cameraContext.stopRecord({
      success: (res) => {
        this.finishRecording({
          tempVideoPath: res.tempVideoPath,
          tempThumbPath: res.tempThumbPath || "",
          duration: this.data.recordSeconds || 1
        });
      },
      fail: () => {
        this.clearTimer();
        this.setData({ isRecording: false });
        wx.showToast({
          title: "停止失败，请使用选择视频",
          icon: "none"
        });
      }
    });
  },

  chooseMedia() {
    wx.chooseMedia({
      count: 1,
      mediaType: ["video"],
      sourceType: ["album", "camera"],
      camera: "back",
      success: (res) => {
        const file = res.tempFiles[0] || {};
        this.finishRecording({
          tempVideoPath: file.tempFilePath,
          tempThumbPath: file.thumbTempFilePath || "",
          duration: Math.round(file.duration || 0)
        });
      }
    });
  },

  showFeatureToast(event) {
    const title = event.currentTarget.dataset.title || "功能";
    wx.showToast({
      title: `${title}即将接入`,
      icon: "none"
    });
  },

  finishRecording(payload) {
    this.clearTimer();
    const index = storage.getRecordings().length + 1;
    const duration = payload.duration || this.data.recordSeconds || 1;
    const record = {
      id: format.makeId("video"),
      title: `Kwils 录像 ${index}`,
      courtName: this.data.courtName || "未命名球场",
      duration,
      createdAt: format.formatDate(new Date()),
      tempVideoPath: payload.tempVideoPath || "",
      tempThumbPath: payload.tempThumbPath || "",
      tags: ["训练", "回放"],
      isHighlight: duration >= 30
    };

    const recordings = storage.addRecording(record);
    this.setData({
      isRecording: false,
      playbackPath: record.tempVideoPath,
      selectedRecordId: record.id,
      recordings,
      highlightCount: recordings.filter((item) => item.isHighlight).length
    });
    wx.showToast({
      title: "录像已保存",
      icon: "success"
    });
  },

  startTimer() {
    this.clearTimer();
    this.timer = setInterval(() => {
      const next = this.data.recordSeconds + 1;
      this.setData({
        recordSeconds: next,
        recordSecondsText: format.durationText(next)
      });
    }, 1000);
  },

  clearTimer() {
    if (this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
  },

  resetPreview() {
    this.setData({
      playbackPath: "",
      selectedRecordId: "",
      isRecording: false,
      recordSeconds: 0,
      recordSecondsText: "00:00"
    });
  },

  onCameraError() {
    this.setData({ cameraReady: false });
    wx.showToast({
      title: "摄像头权限未开启",
      icon: "none"
    });
  },

  playRecord(event) {
    this.playById(event.detail.id);
  },

  playById(id) {
    const target = storage.getRecordings().find((item) => item.id === id);
    if (!target) return;
    if (!target.tempVideoPath) {
      wx.showToast({
        title: "示例录像无本地文件，请录制新视频",
        icon: "none"
      });
      return;
    }
    this.setData({
      playbackPath: target.tempVideoPath,
      selectedRecordId: target.id,
      mode: "camera"
    });
  },

  deleteRecord(event) {
    const id = event.detail.id;
    wx.showModal({
      title: "删除录像",
      content: "删除后将从本地缓存中移除这条录像记录。",
      confirmText: "删除",
      confirmColor: "#FF6B6B",
      success: (res) => {
        if (!res.confirm) return;
        const recordings = storage.getRecordings().filter((item) => item.id !== id);
        storage.saveRecordings(recordings);
        this.setData({
          recordings,
          playbackPath: this.data.selectedRecordId === id ? "" : this.data.playbackPath,
          selectedRecordId: this.data.selectedRecordId === id ? "" : this.data.selectedRecordId,
          highlightCount: recordings.filter((item) => item.isHighlight).length
        });
      }
    });
  }
});
