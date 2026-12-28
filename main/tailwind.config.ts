import type { Config } from "tailwindcss";

const config: Config = {
  content: [
    "./app/**/*.{ts,tsx}",
    "./components/**/*.{ts,tsx}",
    "./lib/**/*.{ts,tsx}"
  ],
  theme: {
    extend: {
      colors: {
        night: "#080A0F",
        carbon: "#111318",
        sport: "#1677FF",
        mint: "#20E3B2",
        pulse: "#7C5CFF",
        highlight: "#FF8A00",
        gold: "#F6C453",
        fog: "#F6F7F9",
        ink: "#111111",
        muted: "#6B7280"
      },
      boxShadow: {
        glass: "0 24px 80px rgba(8, 10, 15, 0.22)",
        lift: "0 28px 70px rgba(17, 19, 24, 0.12)",
        glow: "0 0 42px rgba(32, 227, 178, 0.28)"
      },
      backgroundImage: {
        "court-lines":
          "linear-gradient(90deg, rgba(32,227,178,.16) 1px, transparent 1px), linear-gradient(0deg, rgba(255,255,255,.12) 1px, transparent 1px)",
        "dark-surface":
          "linear-gradient(135deg, #080A0F 0%, #111318 48%, #07080C 100%)"
      }
    }
  },
  plugins: []
};

export default config;
