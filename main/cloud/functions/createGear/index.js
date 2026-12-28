const cloud = require("wx-server-sdk");

cloud.init({
  env: cloud.DYNAMIC_CURRENT_ENV
});

exports.main = async (event) => {
  return {
    success: false,
    message: "createGear 云函数为预留入口。后续可写入 gear 集合并关联用户 openid。",
    payload: event || {}
  };
};
