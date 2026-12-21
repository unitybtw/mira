import React from "react";
import { Composition } from "remotion";
import { Promo, DURATION, FPS } from "./Promo";
import { Film, FILM_DURATION, FILM_FPS } from "./film/Film";
import { StarFilm, STAR_DURATION, STAR_FPS } from "./star/Film";

// Aynı film iki biçimde: site ve YouTube için yatay, Reels/TikTok için dikey.
export const Root: React.FC = () => (
  <>
    <Composition id="MiraWide" component={Promo} durationInFrames={DURATION} fps={FPS} width={1920} height={1080}
      defaultProps={{ layout: "wide" as const }} />
    <Composition id="MiraTall" component={Promo} durationInFrames={DURATION} fps={FPS} width={1080} height={1920}
      defaultProps={{ layout: "tall" as const }} />
    <Composition id="MiraFilm" component={Film} durationInFrames={FILM_DURATION} fps={FILM_FPS} width={1920} height={1080} />
    <Composition id="MiraStar" component={StarFilm} durationInFrames={STAR_DURATION} fps={STAR_FPS} width={1920} height={1080} />
  </>
);
