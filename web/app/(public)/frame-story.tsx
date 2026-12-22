"use client";

import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { useReducedMotion, useScroll, useTransform } from "motion/react";
import * as m from "motion/react-m";
import scenes from "./story-scenes.json";
import "./story.css";

type Scene = (typeof scenes)[number];

function StoryScene({ scene, index, ready }: { scene: Scene; index: number; ready: boolean }) {
  const target = useRef<HTMLElement>(null);
  const reduceMotion = useReducedMotion();
  const { scrollYProgress } = useScroll({ target, offset: ["start end", "end start"] });
  const opacity = useTransform(scrollYProgress, [0, .27, .65, .88], [0, 1, 1, 0]);
  const scale = useTransform(scrollYProgress, [0, .45, .65, .88], [.82, 1, 1, .93]);
  const x = useTransform(scrollYProgress, [0, .38, .65, .88], [index % 2 ? 44 : -44, 0, 0, index % 2 ? 16 : -16]);
  const animate = ready && !reduceMotion;
  return (
    <article ref={target} className="story-scene" data-scene={index} aria-labelledby={scene.id}>
      <m.figure className="story-frame" style={animate ? { opacity, scale, x } : undefined}>
        <Image src={`/guftugu/${scene.id}.webp`} alt={scene.alt} width={720} height={960} unoptimized />
      </m.figure>
      <m.div className="story-copy" style={animate ? { opacity } : undefined}>
        <h3 id={scene.id}>{scene.title}</h3>
        <p>{scene.copy}</p>
      </m.div>
    </article>
  );
}

export default function FrameStory() {
  const [ready, setReady] = useState(false);

  useEffect(() => {
    setReady(true);
  }, []);

  return (
    <section id="story" className="connecto-story" aria-labelledby="story-heading">
      <div className="site-width">
        <div className="story-header">
          <h2 id="story-heading" className="site-section-title">From a long day<br />to a <em>good talk.</em></h2>
        </div>
        <div className="story-chapters">
          {scenes.map((scene, index) => <StoryScene key={scene.id} scene={scene} index={index} ready={ready} />)}
        </div>
      </div>
    </section>
  );
}
