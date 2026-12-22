import type { Metadata } from "next";
import type { ReactNode } from "react";
import { brandMarkUrl } from "./brand-mark";
import "./globals.css";

export const metadata: Metadata = {
  icons: { icon: brandMarkUrl },
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return <html lang="en" data-scroll-behavior="smooth"><body>{children}</body></html>;
}
