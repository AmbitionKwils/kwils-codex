const cloud = require("wx-server-sdk");

cloud.init({
  env: cloud.DYNAMIC_CURRENT_ENV
});

exports.main = async (event) => {
  return {
    success: false,
    message: "createPost 云函数为预留入口。后续可校验用户身份并写入 posts 集合。",
    payload: event || {}
  };
};
