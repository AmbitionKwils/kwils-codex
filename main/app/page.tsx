import BetaAccessGate from "@/components/BetaAccessGate";
import IntroAnimation from "@/components/IntroAnimation";

export default function Home() {
  return (
    <div className="page-shell">
      <IntroAnimation />
      <BetaAccessGate />
    </div>
  );
}
