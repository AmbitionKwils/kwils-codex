import AIWorkflow from "@/components/AIWorkflow";
import AudienceSection from "@/components/AudienceSection";
import BeforeAfterProblemSection from "@/components/BeforeAfterProblemSection";
import BetaForm from "@/components/BetaForm";
import BrandFilm from "@/components/BrandFilm";
import CommunitySection from "@/components/CommunitySection";
import FAQ from "@/components/FAQ";
import FeatureSection from "@/components/FeatureSection";
import Footer from "@/components/Footer";
import HardwareVision from "@/components/HardwareVision";
import Hero from "@/components/Hero";
import LaunchStory from "@/components/LaunchStory";
import MiniProgramShowcase from "@/components/MiniProgramShowcase";
import MotionProvider from "@/components/MotionProvider";
import Navbar from "@/components/Navbar";
import PartnershipSection from "@/components/PartnershipSection";
import ProductStatement from "@/components/ProductStatement";
import RealScenesSection from "@/components/RealScenesSection";

export default function PreviewPage() {
  return (
    <MotionProvider>
    <div className="page-shell">
      <Navbar />
      <main>
        <Hero />
        <LaunchStory />
        <ProductStatement />
        <RealScenesSection />
        <BrandFilm />
        <BeforeAfterProblemSection />
        <FeatureSection />
        <MiniProgramShowcase />
        <AIWorkflow />
        <HardwareVision />
        <CommunitySection />
        <AudienceSection />
        <PartnershipSection />
        <BetaForm />
        <FAQ />
      </main>
      <Footer />
    </div>
    </MotionProvider>
  );
}
