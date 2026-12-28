/** @type {import('next').NextConfig} */
// 后台是独立的「带服务端」的 Next 应用(支持 proxy / API 路由 / 服务端会话),
// 与营销站(静态导出)分离。默认 server 输出,勿加 output:"export"。
const path = require("path");

const nextConfig = {
  reactStrictMode: true,
  devIndicators: false,
  output: "standalone",
  // 本目录有独立的 package-lock,显式声明工作区根目录,消除多 lockfile 警告
  turbopack: {
    root: path.resolve(__dirname),
  },
};

module.exports = nextConfig;
