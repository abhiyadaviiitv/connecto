import type { Metadata } from "next";
import Image from "next/image";
import type { ReactNode } from "react";
import { BrandMark } from "../brand-mark";
import FrameStory from "./frame-story";
import { Reveal, SiteMotion } from "./site-motion";
import "./site.css";

export const metadata: Metadata = {
  title: "Guftugu | Good talks start here",
  description: "Find a host, see their rates, and connect one-to-one by text, audio, or video.",
};

type IconName = "chat" | "audio" | "video" | "arrow" | "download" | "phone" | "sliders" | "wallet";
const icons: Record<IconName, string> = {
  chat: "M5 4h14a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H9l-5 4v-4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM7 9h10M7 12h6",
  audio: "M5 3h4l2 5-3 2a14 14 0 0 0 6 6l2-3 5 2v4a2 2 0 0 1-2 2A18 18 0 0 1 3 5a2 2 0 0 1 2-2z",
  video: "M3 6h12v12H3zM15 10l6-3v10l-6-3",
  arrow: "M6 18 18 6M8 6h10v10",
  download: "M12 3v12m-5-5 5 5 5-5M4 16v5h16v-5",
  phone: "M7 2h10v20H7zM10 18h4",
  sliders: "M4 6h16M4 12h16M4 18h16M8 4v4m8 2v4m-5 2v4",
  wallet: "M20 8V5H5a2 2 0 0 0-2 2v12h17V8H3m17 3h-6v5h6",
};

function Icon({ name }: { name: IconName }) {
  return <svg aria-hidden="true" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.65" strokeLinecap="round" strokeLinejoin="round"><path d={icons[name]} /></svg>;
}

function Logo() {
  return <a href="#top" className="site-logo" aria-label="Guftugu home"><BrandMark className="site-brand-mark" />Guftugu</a>;
}

function releaseUrl(value: string | undefined) {
  const url = URL.parse(value ?? "");
  return url?.protocol === "https:" && !url.username && !url.password ? url : null;
}

function DownloadCard({ title, detail, href, action, icon }: {
  title: string; detail: string; href: URL | null; action: string; icon: IconName;
}) {
  return (
    <article className="site-platform">
      <span className="site-platform-icon"><Icon name={icon} /></span>
      <h3>{title}</h3>
      <p>{detail}</p>
      {href
        ? <a className="site-platform-action" href={href.href}>{action}<Icon name="arrow" /></a>
        : <p className="site-release-status">Release pending</p>}
    </article>
  );
}

function AppIllustration() {
  return (
    <div className="site-visual" aria-hidden="true">
      <div className="site-orbit site-orbit-outer" />
      <div className="site-orbit site-orbit-inner" />
      <div className="site-phone">
        <div className="site-phone-speaker" />
        <div className="site-phone-top"><span><BrandMark className="site-brand-mark" />Guftugu</span><Icon name="sliders" /></div>
        <div className="site-phone-body">
          <p className="site-phone-title">Discover hosts</p>
          <div className="site-phone-photo">
            <Image src="/connecto/host-portrait.webp" alt="" fill preload sizes="(max-width: 600px) 180px, 250px" />
          </div>
          <div className="site-phone-label"><strong>Find your next conversation</strong><small>Chat, audio, and video</small></div>
          <div className="site-phone-action">View call options <Icon name="arrow" /></div>
        </div>
        <div className="site-phone-bottom"><Icon name="chat" /><Icon name="audio" /><Icon name="wallet" /></div>
      </div>
      <div className="site-float site-float-top"><Icon name="video" /><span>Masked video</span></div>
      <div className="site-float site-float-bottom"><Icon name="audio" /><span>One-to-one audio</span></div>
    </div>
  );
}

const features: { icon: IconName; title: string; copy: string }[] = [
  { icon: "sliders", title: "Find your kind of conversation", copy: "Browse hosts by language, availability and the way you want to talk." },
  { icon: "audio", title: "Talk your way", copy: "Start with text, switch to audio, or choose masked video on supported devices." },
  { icon: "wallet", title: "See the rate up front", copy: "Check a host’s rates before you connect and manage recharges in your wallet." },
];

function SectionHeading({ children, id }: { children: ReactNode; id: string }) {
  return <h2 className="site-section-title" id={id}>{children}</h2>;
}

export default function PublicHome() {
  const android = releaseUrl(process.env.CONNECTO_ANDROID_DOWNLOAD_URL);
  const iosCandidate = releaseUrl(process.env.CONNECTO_IOS_DOWNLOAD_URL);
  const testFlight = iosCandidate?.hostname === "testflight.apple.com" && iosCandidate.pathname.startsWith("/join/");
  const ios = testFlight || iosCandidate?.hostname === "apps.apple.com" ? iosCandidate : null;

  return (
    <SiteMotion>
      <div className="connecto-site" id="top">
        <a className="site-skip" href="#main">Skip to content</a>
        <header className="site-header site-width">
          <Logo />
          <nav aria-label="Main navigation"><a href="#features">Features</a><a className="site-header-download" href="#download">Get the app <Icon name="arrow" /></a></nav>
        </header>
        <main id="main">
          <section className="site-hero site-width" aria-labelledby="hero-heading">
            <div className="site-hero-copy">
              <h1 id="hero-heading">Good talks<br />start <em>here.</em></h1>
              <p>Find someone to talk to. Browse hosts, check their rates and connect one-to-one by text, audio or video.</p>
              <div className="site-hero-actions">
                <a className="site-primary" href="#download">Get Guftugu <Icon name="download" /></a>
                <a className="site-text-link" href="#story">Explore the story <span aria-hidden="true">↓</span></a>
              </div>
            </div>
            <Reveal className="site-visual-frame"><AppIllustration /></Reveal>
          </section>
          <FrameStory />
          <section id="features" className="site-features site-width" aria-labelledby="features-heading">
            <Reveal>
              <SectionHeading id="features-heading">Make time for a <em>good conversation.</em></SectionHeading>
              <div className="site-feature-grid">
                {features.map(({ icon, title, copy }) => (
                  <article key={title}><span className="site-feature-icon"><Icon name={icon} /></span><h3>{title}</h3><p>{copy}</p></article>
                ))}
              </div>
            </Reveal>
          </section>
          <section id="download" className="site-download site-width" aria-labelledby="download-heading">
            <Reveal className="site-download-inner">
              <div>
                <SectionHeading id="download-heading">Get Guftugu</SectionHeading>
                <p>Choose the version for your phone.</p>
              </div>
              <div className="site-platforms">
                <DownloadCard title="Android" detail="Android installation package" href={android} action="Download APK" icon="download" />
                <DownloadCard title="iPhone" detail={testFlight ? "iOS beta via TestFlight" : "iOS via the App Store"} href={ios} action={testFlight ? "Join TestFlight" : "Open App Store"} icon="phone" />
              </div>
            </Reveal>
          </section>
        </main>
        <footer className="site-footer site-width">
          <Logo />
          <div><a href="#download">Download</a><a href="/admin">Staff sign-in</a></div>
        </footer>
      </div>
    </SiteMotion>
  );
}
