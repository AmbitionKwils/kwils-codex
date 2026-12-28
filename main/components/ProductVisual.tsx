import {
  Camera,
  Cloud,
  Focus,
  GraduationCap,
  MessageCircle,
  Package,
  Play,
  ScanLine,
  Sparkles,
  Users
} from "lucide-react";

export type ProductVisualVariant =
  | "match"
  | "recording"
  | "replay"
  | "cloud"
  | "community"
  | "campus"
  | "gear"
  | "hardware"
  | "app"
  | "partner";

type ProductVisualProps = {
  variant?: ProductVisualVariant;
  title?: string;
  subtitle?: string;
  showCopy?: boolean;
};

const visualMeta = {
  match: { icon: Play, label: "Rally Signal", note: "Court rhythm in frame" },
  recording: { icon: Camera, label: "Smart Capture", note: "Court framing locked" },
  replay: { icon: ScanLine, label: "Rally Review", note: "Key moments detected" },
  cloud: { icon: Cloud, label: "Cloud Library", note: "Match clips organized" },
  community: { icon: MessageCircle, label: "Kwils Discover", note: "Players share the rally" },
  campus: { icon: GraduationCap, label: "Campus Club", note: "Training night together" },
  gear: { icon: Package, label: "Gear Talk", note: "Racket, grip and shoes" },
  hardware: { icon: Focus, label: "Court Vision", note: "Future recording device" },
  app: { icon: Sparkles, label: "Mini Program", note: "Replay starts on court" },
  partner: { icon: Users, label: "Partner Program", note: "Build the next court scene" }
} satisfies Record<ProductVisualVariant, { icon: typeof Play; label: string; note: string }>;

export default function ProductVisual({
  variant = "match",
  title,
  subtitle,
  showCopy = true
}: ProductVisualProps) {
  const meta = visualMeta[variant];
  const Icon = meta.icon;

  return (
    <div className="relative h-full min-h-[240px] overflow-hidden bg-night text-white">
      <div className="absolute inset-0 bg-[radial-gradient(circle_at_20%_18%,rgba(32,227,178,.18),transparent_30%),linear-gradient(135deg,rgba(22,119,255,.12),transparent_52%)]" />
      <div className="mock-court absolute inset-0 opacity-80" aria-hidden="true" />
      <div className="absolute inset-5 rounded-[24px] border border-mint/28" aria-hidden="true" />

      {variant === "replay" ? <ReplayDetails /> : null}
      {variant === "cloud" ? <CloudDetails /> : null}
      {variant === "community" ? <CommunityDetails /> : null}
      {variant === "campus" ? <CampusDetails /> : null}
      {variant === "gear" ? <GearDetails /> : null}
      {variant === "hardware" ? <HardwareDetails /> : null}
      {variant === "app" ? <AppDetails /> : null}
      {variant === "recording" ? <RecordingDetails /> : null}
      {variant === "partner" ? <PartnerDetails /> : null}

      {showCopy ? (
        <div className="relative z-10 flex h-full min-h-[240px] flex-col justify-between p-5 md:p-6">
          <div className="inline-flex w-fit items-center gap-2 rounded-full border border-white/12 bg-night/46 px-3 py-1.5 text-xs font-semibold text-white/74 backdrop-blur-xl">
            <Icon className="size-3.5 text-mint" />
            {title || meta.label}
          </div>
          <div>
            <p className="text-sm font-semibold uppercase tracking-[0.18em] text-mint">{meta.label}</p>
            <p className="mt-2 max-w-xs text-balance text-2xl font-semibold leading-tight text-white">
              {subtitle || meta.note}
            </p>
          </div>
        </div>
      ) : null}
    </div>
  );
}

function RecordingDetails() {
  return (
    <>
      <span className="absolute right-8 top-8 z-10 rounded-full bg-highlight px-3 py-1 text-xs font-semibold text-white">
        REC
      </span>
      <span className="absolute left-[24%] top-[30%] h-[34%] w-[52%] rounded-[18px] border border-mint/70 shadow-[0_0_38px_rgba(32,227,178,.16)]" />
    </>
  );
}

function ReplayDetails() {
  return (
    <div className="absolute inset-x-7 top-[38%] z-10 rounded-2xl border border-white/10 bg-night/66 p-3 backdrop-blur-xl">
      <div className="grid grid-cols-5 gap-1.5">
        {Array.from({ length: 5 }).map((_, index) => (
          <span key={index} className={`h-10 rounded-lg ${index === 2 ? "bg-mint/70" : "bg-white/12"}`} />
        ))}
      </div>
      <div className="relative mt-3 h-1.5 rounded-full bg-white/12">
        <span className="absolute inset-y-0 left-[38%] w-[28%] rounded-full bg-mint" />
      </div>
    </div>
  );
}

function CloudDetails() {
  return (
    <div className="absolute right-7 top-7 z-10 grid w-[46%] gap-2">
      {["Training 04", "Doubles 12", "Highlight 08"].map((label, index) => (
        <span
          key={label}
          className="rounded-xl border border-white/10 bg-night/58 px-3 py-2 text-xs font-semibold text-white/68 backdrop-blur-xl"
          style={{ marginLeft: `${index * 10}px` }}
        >
          {label}
        </span>
      ))}
    </div>
  );
}

function CommunityDetails() {
  return (
    <div className="absolute right-7 top-7 z-10 w-[52%] rounded-2xl border border-white/10 bg-night/62 p-3 backdrop-blur-xl">
      <div className="flex items-center gap-2">
        <span className="size-7 rounded-full bg-mint/70" />
        <span className="h-2 w-16 rounded-full bg-white/34" />
      </div>
      <div className="mt-3 h-2 rounded-full bg-white/16" />
      <div className="mt-2 h-2 w-3/4 rounded-full bg-white/10" />
      <div className="mt-4 flex gap-2">
        <span className="h-5 w-12 rounded-full bg-mint/18" />
        <span className="h-5 w-12 rounded-full bg-white/10" />
      </div>
    </div>
  );
}

function CampusDetails() {
  return (
    <div className="absolute right-7 top-7 z-10 flex gap-2">
      {Array.from({ length: 4 }).map((_, index) => (
        <span
          key={index}
          className="size-10 rounded-full border border-white/16 bg-white/10 backdrop-blur-xl"
          style={{ transform: `translateY(${index % 2 === 0 ? 0 : 12}px)` }}
        />
      ))}
    </div>
  );
}

function GearDetails() {
  return (
    <>
      <span className="absolute right-14 top-10 size-24 rounded-full border-[3px] border-mint/48" />
      <span className="absolute right-[85px] top-[118px] h-24 w-1 rotate-[-34deg] rounded-full bg-mint/48" />
      <span className="absolute right-8 top-8 rounded-full border border-white/12 bg-night/55 px-3 py-1 text-xs font-semibold text-white/66">
        Setup Notes
      </span>
    </>
  );
}

function HardwareDetails() {
  return (
    <>
      <span className="absolute left-1/2 top-[42%] size-20 -translate-x-1/2 -translate-y-1/2 rounded-full border border-mint/72" />
      <Focus className="absolute left-1/2 top-[42%] size-8 -translate-x-1/2 -translate-y-1/2 text-mint" />
    </>
  );
}

function AppDetails() {
  return (
    <div className="absolute right-8 top-8 z-10 h-[58%] w-[34%] rounded-[22px] border border-white/14 bg-night/62 p-2 backdrop-blur-xl">
      <div className="h-full rounded-[15px] border border-mint/24 bg-white/[0.07] p-2">
        <span className="block h-2 w-1/2 rounded-full bg-mint/70" />
        <span className="mt-3 block h-12 rounded-lg bg-white/10" />
        <span className="mt-2 block h-5 rounded-full bg-mint/58" />
      </div>
    </div>
  );
}

function PartnerDetails() {
  return (
    <div className="absolute right-7 top-7 z-10 grid grid-cols-2 gap-2">
      {Array.from({ length: 4 }).map((_, index) => (
        <span key={index} className="size-10 rounded-xl border border-white/10 bg-white/10 backdrop-blur-xl" />
      ))}
    </div>
  );
}
