import Image from "next/image";

export const brandMarkUrl = "/guftugu/logo.webp";

export function BrandMark({ className }: { className: string }) {
  return <Image className={className} src={brandMarkUrl} alt="" width={114} height={97} unoptimized />;
}
