import BetaAccessGate from "@/components/BetaAccessGate";
import IntroAnimation from "@/components/IntroAnimation";
import MotionProvider from "@/components/MotionProvider";

export default function Home() {
  return (
    <MotionProvider>
      <div className="page-shell">
        <IntroAnimation />
        <BetaAccessGate />
      </div>
    </MotionProvider>
  );
}
