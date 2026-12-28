const storage = require("./utils/storage");

App({
  onLaunch() {
    if (wx.cloud) {
      try {
        wx.cloud.init({
          traceUser: true
        });
      } catch (error) {
        // 第一版先跑本地缓存；未开通云开发时不影响小程序启动。
      }
    }

    storage.ensureInitialData();
  },
  globalData: {
    brand: "Kwils",
    accentColor: "#B9FF4A"
  }
});
