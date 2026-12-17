import type { NextConfig } from "next";

const config: NextConfig = process.env.CONNECTO_LOCAL_RELEASE_REHEARSAL === "1" ? {
  distDir: ".next-rehearsal",
  typescript: { tsconfigPath: "tsconfig.rehearsal.json" },
} : {};

export default config;
