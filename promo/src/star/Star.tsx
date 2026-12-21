// Sitedeki Three.js yıldızı, kare kare: website/star.js'in renderAt yolu kullanılır.
import React, { useLayoutEffect, useRef, useState } from "react";
import { continueRender, delayRender, useCurrentFrame } from "remotion";
// @ts-ignore
import { createStar } from "../../../website/star.js";

type RGB = [number, number, number];
export type Tone = { Deep: RGB; Mid: RGB; Hot: RGB; Rim: RGB };
export type StarView = {
  x: number; y: number; r: number; x2: number; y2: number; r2: number;
  belt: number; shell: number; tail: number; tx: number; ty: number; glow: number; dust: number; a: Tone; b: Tone;
};

export const StarCanvas: React.FC<{ view: StarView; time: number; flare: number; waves: number[] }> = ({ view, time, flare, waves }) => {
  const ref = useRef<HTMLCanvasElement>(null);
  const star = useRef<any>(null);
  const frame = useCurrentFrame();
  const [boot] = useState(() => delayRender("yıldız"));
  useLayoutEffect(() => {
    const hold = delayRender(`yıldız ${frame}`);
    if (!star.current) {
      star.current = createStar(ref.current, { preserveDrawingBuffer: true, distance: 4200, relief: 0.42 });
      star.current.resize(1920, 1080, 1);
      continueRender(boot);
    }
    star.current.renderAt(view, time, flare, waves);
    requestAnimationFrame(() => continueRender(hold));
  }, [frame]);
  return <canvas ref={ref} width={1920} height={1080} style={{ position: "absolute", inset: 0, width: 1920, height: 1080, zIndex: 2 }} />;
};
