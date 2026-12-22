"use client";

import { LazyMotion, domAnimation, MotionConfig, useReducedMotion, useScroll } from "motion/react";
import * as m from "motion/react-m";
import type { ReactNode } from "react";

function ScrollProgress() {
  const reduceMotion = useReducedMotion();
  const { scrollYProgress } = useScroll();
  return reduceMotion ? null : <m.div className="site-progress" style={{ scaleX: scrollYProgress }} aria-hidden="true" />;
}

export function SiteMotion({ children }: { children: ReactNode }) {
  return (
    <MotionConfig reducedMotion="user">
      <LazyMotion features={domAnimation} strict>
        <ScrollProgress />
        {children}
      </LazyMotion>
    </MotionConfig>
  );
}

export function Reveal({ children, className }: { children: ReactNode; className?: string }) {
  const reduceMotion = useReducedMotion();
  return (
    <m.div
      className={className}
      initial={reduceMotion ? false : { y: 22 }}
      whileInView={{ y: 0 }}
      viewport={{ once: true, amount: 0.2 }}
      transition={{ duration: .55, ease: "easeOut" }}
    >
      {children}
    </m.div>
  );
}
