import {
  LayoutDashboard, Users, FileText, Flag, CalendarClock,
  Database, PenTool, Cpu, Boxes, Sparkles,
  Building2, Cctv, LandPlot, ShieldCheck, Gavel,
  Server, SlidersHorizontal, ScrollText, Brain, ListChecks, Wrench,
  Film, Clapperboard, MessageSquare, CreditCard, HardDrive,
  Settings, ClipboardCheck,
} from "lucide-react";

// 共享图标表(无 "use client",server 组件与 client 组件均可导入)
export const ICONS: Record<
  string,
  React.ComponentType<{ size?: number; className?: string }>
> = {
  LayoutDashboard, Users, FileText, Flag, CalendarClock,
  Database, PenTool, Cpu, Boxes, Sparkles,
  Building2, Cctv, LandPlot, ShieldCheck, Gavel,
  Server, SlidersHorizontal, ScrollText, Brain, ListChecks, Wrench,
  Film, Clapperboard, MessageSquare, CreditCard, HardDrive,
  Settings, ClipboardCheck,
};
