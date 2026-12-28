const cloud = require("wx-server-sdk");

cloud.init({
  env: cloud.DYNAMIC_CURRENT_ENV
});

exports.main = async (event) => {
  return {
    success: false,
    message: "uploadVideo 云函数为预留入口。后续可接收 fileID、录像元数据，并写入 videos 集合。",
    payload: event || {}
  };
};
