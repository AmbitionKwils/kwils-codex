import { redirect } from "next/navigation";

// 后台根路径 → 仪表盘(未登录会被中间件转到 /admin/login)
export default function Home() {
  redirect("/admin/dashboard");
}
