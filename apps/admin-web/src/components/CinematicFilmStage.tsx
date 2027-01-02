import { useEffect, useRef, useState } from 'react';
import { ChevronDown } from 'lucide-react';
import {
  BRAND_LOCKUP_SRC,
  FILM_CHAPTERS,
  MEDIA_SLOT,
  type FilmChapter,
} from '@/config/launchHub';
import { ChalkAtmosphereCanvas } from '@/components/ChalkAtmosphereCanvas';
import {
  usePrefersReducedMotion,
  useScrollProgress,
} from '@/hooks/useCinematicScroll';

function smoothstep(edge0: number, edge1: number, x: number): number {
  const t = Math.max(0, Math.min(1, (x - edge0) / Math.max(0.0001, edge1 - edge0)));
  return t * t * (3 - 2 * t);
}

function chapterOpacity(chapter: FilmChapter, progress: number): number {
  const fade = 0.056;
  if (chapter.start === 0) {
    if (progress <= chapter.end - fade) return 1;
    return 1 - smoothstep(chapter.end - fade, chapter.end + 0.015, progress);
  }
  if (chapter.end >= 1) {
    if (progress >= chapter.start + fade) return 1;
    return smoothstep(chapter.start - 0.015, chapter.start + fade, progress);
  }
  const fadeIn = smoothstep(chapter.start - 0.015, chapter.start + fade, progress);
  const fadeOut = 1 - smoothstep(chapter.end - fade, chapter.end + 0.015, progress);
  return fadeIn * fadeOut;
}

function localProgress(chapter: FilmChapter, progress: number): number {
  return Math.max(
    0,
    Math.min(1, (progress - chapter.start) / Math.max(0.0001, chapter.end - chapter.start))
  );
}

interface CinematicFilmStageProps {
  soundEnabled: boolean;
}

/**
 * Full-bleed sticky scroll-controlled cinema stage.
 *
 * - Never hijacks or disables native scrolling.
 * - Uses GPU-composited `transform` and `opacity` only.
 * - Falls back to a serene stacked storyboard under `prefers-reduced-motion`.
 * - Includes a clean `<video>` scrub slot ready for Phase C3 B2/R2 delivery.
 */
export function CinematicFilmStage({ soundEnabled }: CinematicFilmStageProps) {
  const trackRef = useRef<HTMLDivElement | null>(null);
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const reducedMotion = usePrefersReducedMotion();
  const progress = useScrollProgress(trackRef, reducedMotion);
  const [videoFailed, setVideoFailed] = useState(false);

  const shouldUseVideo =
    Boolean(MEDIA_SLOT.videoSrc) && !reducedMotion && !videoFailed;

  // Phase C3 seam: scrub approved external video smoothly against native scroll progress.
  useEffect(() => {
    if (!shouldUseVideo) return;
    const video = videoRef.current;
    if (!video || !Number.isFinite(video.duration) || video.duration <= 0) return;
    const target = progress * video.duration;
    if (Math.abs(video.currentTime - target) > 0.03) {
      video.currentTime = target;
    }
  }, [progress, shouldUseVideo]);

  useEffect(() => {
    const video = videoRef.current;
    if (!video) return;
    video.muted = !soundEnabled;
  }, [soundEnabled]);

  const activeChapterIndex = (() => {
    let bestIdx = 0;
    let bestWeight = -1;
    FILM_CHAPTERS.forEach((chapter, idx) => {
      const weight = chapterOpacity(chapter, progress);
      if (weight > bestWeight) {
        bestWeight = weight;
        bestIdx = idx;
      }
    });
    return bestIdx;
  })();

  const crimsonLevel = FILM_CHAPTERS.reduce((acc, chapter) => {
    const w = chapterOpacity(chapter, progress);
    if (chapter.id === 'call') {
      const t = localProgress(chapter, progress);
      // Swell deep-crimson tension sharply right as READY pauses into GO.
      const beatSwell = 0.35 + 0.65 * smoothstep(0.36, 0.72, t);
      return Math.max(acc, w * chapter.crimsonIntensity * beatSwell);
    }
    return Math.max(acc, w * chapter.crimsonIntensity);
  }, 0);

  const scrollToChapter = (chapter: FilmChapter) => {
    const el = trackRef.current;
    if (!el) return;
    const targetProgress = (chapter.start + chapter.end) * 0.5;
    const scrollable = Math.max(0, el.offsetHeight - window.innerHeight);
    const y = el.offsetTop + targetProgress * scrollable;
    window.scrollTo({ top: y, behavior: reducedMotion ? 'auto' : 'smooth' });
  };

  if (reducedMotion) {
    return (
      <section
        id="top"
        aria-label="ArmSphere cinematic story"
        className="bg-[#090705]"
      >
        {FILM_CHAPTERS.map((chapter) => (
          <article
            key={chapter.id}
            data-testid={`chapter-${chapter.id}`}
            className={`relative flex min-h-[78svh] w-full flex-col overflow-hidden border-b border-[#D4AF5A]/12 bg-[#090705] ${
              chapter.textPosition === 'top' ? 'justify-start' : 'justify-end'
            }`}
          >
            <img
              src={chapter.imageSrc}
              alt={chapter.imageAlt}
              className={
                chapter.id === 'table'
                  ? 'absolute left-1/2 top-[42%] h-auto w-[250vw] max-w-none -translate-x-1/2 -translate-y-1/2 opacity-80 [mask-image:linear-gradient(180deg,transparent_0%,black_20%,black_88%,transparent_100%)] [-webkit-mask-image:linear-gradient(180deg,transparent_0%,black_20%,black_88%,transparent_100%)] sm:inset-0 sm:h-full sm:w-full sm:max-w-full sm:translate-x-0 sm:translate-y-0 sm:object-cover sm:[mask-image:none] sm:[-webkit-mask-image:none]'
                  : 'absolute inset-0 h-full w-full object-cover opacity-80'
              }
              style={{ objectPosition: chapter.objectPosition }}
            />
            <div className="cinema-vignette pointer-events-none absolute inset-0" />
            <div
              className={`relative z-10 mx-auto w-full max-w-4xl px-6 text-center ${
                chapter.textPosition === 'top' ? 'pb-16 pt-28' : 'pb-14 pt-28'
              }`}
            >
              {chapter.showEmblemReveal ? (
                <img
                  src={BRAND_LOCKUP_SRC}
                  alt="ArmSphere — International Armwrestling Platform"
                  width={420}
                  height={315}
                  className="mx-auto mb-5 h-auto w-[min(84vw,360px)] object-contain sm:w-[420px]"
                />
              ) : (
                <p className="mb-3 font-display text-[11px] font-medium uppercase tracking-[0.34em] text-[#D4AF5A]">
                  {chapter.label} — {chapter.eyebrow}
                </p>
              )}
              <h2
                className={
                  chapter.id === 'table'
                    ? 'text-forged-gold font-display text-4xl font-bold uppercase tracking-[0.06em] sm:text-6xl'
                    : 'font-display text-3xl font-bold uppercase tracking-[0.06em] text-[#F7F2EA] sm:text-5xl'
                }
              >
                {chapter.headline}
              </h2>
              {chapter.caption ? (
                <p className="mx-auto mt-4 max-w-md text-sm tracking-[0.04em] text-[#D0C5B6]">
                  {chapter.caption}
                </p>
              ) : null}
            </div>
          </article>
        ))}
      </section>
    );
  }

  return (
    <section
      id="top"
      ref={trackRef}
      aria-label="ArmSphere scroll-controlled opening film"
      className="relative h-[600vh] w-full bg-[#090705]"
      data-testid="cinematic-film-track"
    >
      {/* Semantic screen-reader outline of every chapter */}
      <ol className="sr-only">
        {FILM_CHAPTERS.map((chapter) => (
          <li key={chapter.id}>
            {chapter.eyebrow}: {chapter.headline}
          </li>
        ))}
      </ol>

      <div className="sticky top-0 h-[100svh] w-full overflow-hidden bg-[#090705]">
        {/* Optional external video layer (activated only in Phase C3 once rights are cleared) */}
        {shouldUseVideo ? (
          <video
            ref={videoRef}
            src={MEDIA_SLOT.videoSrc}
            poster={MEDIA_SLOT.posterSrc}
            muted={!soundEnabled}
            playsInline
            preload="metadata"
            onError={() => setVideoFailed(true)}
            className="absolute inset-0 h-full w-full object-cover"
          />
        ) : null}

        {/* Placeholder keyframe cross-dissolve film layers (100% original concept stills) */}
        {!shouldUseVideo &&
          FILM_CHAPTERS.map((chapter, idx) => {
            // Avoid rendering stage-05 image twice simultaneously while transitioning 05 -> 06
            if (idx === FILM_CHAPTERS.length - 1 && chapter.showEmblemReveal) {
              return null;
            }
            const isAftermathWithReveal =
              chapter.id === 'aftermath' && progress >= 0.84;
            const opacity = isAftermathWithReveal
              ? Math.max(0.28, chapterOpacity(chapter, progress) + (1 - (progress - 0.84) / 0.16) * 0.25)
              : chapterOpacity(chapter, progress);
            const t = localProgress(chapter, progress);
            const scale =
              chapter.scaleFrom + (chapter.scaleTo - chapter.scaleFrom) * t;
            const shiftY =
              chapter.shiftYFrom + (chapter.shiftYTo - chapter.shiftYFrom) * t;

            return (
              <div
                key={chapter.id}
                aria-hidden="true"
                className="pointer-events-none absolute inset-0 will-change-[opacity,transform]"
                style={{
                  opacity: Number(opacity.toFixed(3)),
                  transform: `translate3d(0, ${shiftY.toFixed(2)}%, 0) scale3d(${scale.toFixed(4)}, ${scale.toFixed(4)}, 1)`,
                }}
              >
                <img
                  src={chapter.imageSrc}
                  alt=""
                  loading={idx === 0 ? 'eager' : 'lazy'}
                  decoding="async"
                  className={
                    chapter.id === 'table'
                      ? 'absolute left-1/2 top-[42%] h-auto w-[250vw] max-w-none -translate-x-1/2 -translate-y-1/2 [mask-image:linear-gradient(180deg,transparent_0%,black_20%,black_88%,transparent_100%)] [-webkit-mask-image:linear-gradient(180deg,transparent_0%,black_20%,black_88%,transparent_100%)] sm:inset-0 sm:h-full sm:w-full sm:max-w-full sm:translate-x-0 sm:translate-y-0 sm:object-cover sm:[mask-image:none] sm:[-webkit-mask-image:none]'
                      : 'h-full w-full object-cover'
                  }
                  style={{ objectPosition: chapter.objectPosition }}
                />
              </div>
            );
          })}

        {/* Restrained warm ember glow anchored overhead with subtle breathing */}
        <div
          aria-hidden="true"
          className="cinema-spotlight-breath pointer-events-none absolute inset-0 will-change-[opacity]"
          style={{
            background:
              'radial-gradient(ellipse 46% 40% at 50% 10%, rgba(242, 206, 126, 0.12) 0%, rgba(42, 24, 13, 0.18) 38%, rgba(9, 7, 5, 0) 76%)',
          }}
        />

        {/* Whisper of deep crimson tension during READY… GO. and battle */}
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-0 transition-opacity duration-300"
          style={{
            opacity: Number((crimsonLevel * 0.55).toFixed(3)),
            background:
              'radial-gradient(ellipse 68% 48% at 50% 60%, rgba(220, 38, 38, 0.22) 0%, rgba(127, 29, 29, 0.08) 46%, rgba(9, 7, 5, 0) 80%)',
          }}
        />

        {/* Suspended chalk atmosphere */}
        <ChalkAtmosphereCanvas enabled={!reducedMotion} />

        {/* Obsidian cinema edge vignette */}
        <div className="cinema-vignette pointer-events-none absolute inset-0" />

        {/* Editorial typography layer — strictly one brief beat at a time */}
        <div className="pointer-events-none relative z-10 flex h-full w-full flex-col justify-end px-6 pb-10 sm:px-12 sm:pb-12 lg:pb-16 [@media(max-height:700px)]:pb-5">
          {FILM_CHAPTERS.map((chapter) => {
            const opacity = chapterOpacity(chapter, progress);
            if (opacity <= 0.01) return null;
            const t = localProgress(chapter, progress);
            const driftY = (0.5 - t) * 14;

            if (chapter.showEmblemReveal) {
              const emblemScale = 0.96 + smoothstep(0.0, 0.45, t) * 0.04;
              return (
                <div
                  key={chapter.id}
                  data-testid={`chapter-${chapter.id}`}
                  aria-hidden={opacity < 0.35}
                  className="absolute inset-0 flex flex-col items-center justify-center px-6 text-center will-change-[opacity,transform]"
                  style={{
                    opacity: Number(opacity.toFixed(3)),
                    transform: `translate3d(0, ${(driftY * 0.5).toFixed(1)}px, 0)`,
                  }}
                >
                  <div
                    className="relative mb-5 flex items-center justify-center sm:mb-6 [@media(max-height:700px)]:mb-3"
                    style={
                      emblemScale < 0.999
                        ? { transform: `scale3d(${emblemScale.toFixed(3)}, ${emblemScale.toFixed(3)}, 1)` }
                        : undefined
                    }
                  >
                    <div
                      aria-hidden="true"
                      className="pointer-events-none absolute inset-[-18%] rounded-full"
                      style={{
                        background:
                          'radial-gradient(ellipse 62% 58% at 50% 44%, rgba(212, 175, 90, 0.24) 0%, rgba(42, 24, 13, 0.14) 44%, rgba(9, 7, 5, 0) 76%)',
                      }}
                    />
                    <img
                      src={BRAND_LOCKUP_SRC}
                      alt="ArmSphere — International Armwrestling Platform"
                      width={440}
                      height={330}
                      decoding="sync"
                      className="relative h-auto w-[min(86vw,360px)] object-contain sm:w-[440px] [@media(max-height:700px)]:w-[300px]"
                    />
                  </div>
                  <h2 className="text-forged-gold max-w-3xl font-display text-2xl font-bold uppercase leading-[1.1] tracking-[0.06em] sm:text-4xl md:text-5xl [@media(max-height:700px)]:text-2xl">
                    {chapter.headline}
                  </h2>
                </div>
              );
            }

            if (chapter.splitBeat) {
              const readyOpacity = smoothstep(0.04, 0.28, t);
              const goOpacity = smoothstep(0.46, 0.68, t);
              const readyScale = 1 - goOpacity * 0.05;
              const goScale = 0.93 + goOpacity * 0.09;

              return (
                <div
                  key={chapter.id}
                  data-testid={`chapter-${chapter.id}`}
                  aria-hidden={opacity < 0.35}
                  className="absolute inset-x-0 top-[11%] flex flex-col items-center px-6 text-center sm:top-[12%] [@media(max-height:700px)]:top-[13.5%] will-change-[opacity]"
                  style={{ opacity: Number(opacity.toFixed(3)) }}
                >
                  <p className="mb-4 font-display text-[11px] font-medium uppercase tracking-[0.36em] text-[#D4AF5A] sm:mb-5">
                    {chapter.label} — {chapter.eyebrow}
                  </p>
                  <div className="flex flex-wrap items-baseline justify-center gap-x-5 gap-y-2">
                    <span
                      className="font-display text-4xl font-bold uppercase tracking-[0.14em] text-[#F7F2EA] sm:text-6xl md:text-7xl will-change-[opacity,transform]"
                      style={{
                        opacity: Number((readyOpacity * (1 - goOpacity * 0.45)).toFixed(3)),
                        transform: `scale3d(${readyScale.toFixed(3)}, ${readyScale.toFixed(3)}, 1)`,
                      }}
                    >
                      {chapter.splitBeat.first}
                    </span>
                    <span
                      className="text-forged-gold font-display text-5xl font-bold uppercase tracking-[0.12em] sm:text-7xl md:text-8xl will-change-[opacity,transform]"
                      style={{
                        opacity: Number(goOpacity.toFixed(3)),
                        transform: `scale3d(${goScale.toFixed(3)}, ${goScale.toFixed(3)}, 1)`,
                      }}
                    >
                      {chapter.splitBeat.second}
                    </span>
                  </div>
                </div>
              );
            }

            const isOpening = chapter.id === 'table';
            const isTopText = chapter.textPosition === 'top';

            return (
              <div
                key={chapter.id}
                data-testid={`chapter-${chapter.id}`}
                aria-hidden={opacity < 0.35}
                className={
                  isTopText
                    ? 'absolute inset-x-0 top-[11%] mx-auto flex w-full max-w-4xl flex-col items-center px-6 text-center sm:top-[12%] [@media(max-height:700px)]:top-[13.5%] will-change-[opacity,transform]'
                    : 'mx-auto flex w-full max-w-4xl flex-col items-center text-center will-change-[opacity,transform]'
                }
                style={{
                  opacity: Number(opacity.toFixed(3)),
                  transform: `translate3d(0, ${driftY.toFixed(1)}px, 0)`,
                }}
              >
                <p className="mb-2.5 font-display text-[11px] font-medium uppercase tracking-[0.36em] text-[#D4AF5A] drop-shadow-[0_2px_10px_rgba(7,5,4,0.95)] sm:mb-3">
                  {chapter.label} — {chapter.eyebrow}
                </p>
                {isOpening ? (
                  <h1 className="text-forged-gold font-display text-4xl font-bold uppercase leading-[1.06] tracking-[0.07em] sm:text-6xl md:text-7xl [@media(max-height:700px)]:text-5xl">
                    {chapter.headline}
                  </h1>
                ) : (
                  <h2 className="font-display text-3xl font-bold uppercase leading-[1.08] tracking-[0.06em] text-[#F7F2EA] drop-shadow-[0_4px_24px_rgba(7,5,4,0.95)] sm:text-5xl [@media(max-height:700px)]:text-4xl">
                    {chapter.headline}
                  </h2>
                )}
                {chapter.caption ? (
                  <p className="mt-3 max-w-md text-xs uppercase tracking-[0.22em] text-[#D0C5B6]/90 sm:mt-4 sm:text-sm">
                    {chapter.caption}
                  </p>
                ) : null}
              </div>
            );
          })}

          {/* Opening scroll invitation cue — fades cleanly as soon as scrolling begins */}
          <div
            aria-hidden={progress > 0.05}
            className="mt-5 flex flex-col items-center gap-1.5 sm:mt-7 [@media(max-height:700px)]:mt-3"
            style={{ opacity: Number(Math.max(0, 1 - progress * 20).toFixed(3)) }}
          >
            <span className="font-display text-[10px] uppercase tracking-[0.32em] text-[#A99D8E]">
              Scroll
            </span>
            <ChevronDown
              className="cinema-scroll-cue h-4 w-4 text-[#D4AF5A]"
              aria-hidden="true"
            />
          </div>
        </div>

        {/* Desktop chapter progress rail (subtle editorial index, clickable jump links) */}
        <nav
          aria-label="Film chapters"
          className="absolute right-6 top-1/2 z-20 hidden -translate-y-1/2 flex-col items-end gap-3 md:flex"
        >
          {FILM_CHAPTERS.map((chapter, idx) => {
            const isActive = idx === activeChapterIndex;
            return (
              <button
                key={chapter.id}
                type="button"
                onClick={() => scrollToChapter(chapter)}
                aria-label={`Jump to chapter ${chapter.label}: ${chapter.eyebrow}`}
                aria-current={isActive ? 'step' : undefined}
                className="group flex min-h-[24px] items-center gap-2.5 px-1"
              >
                <span
                  className={`font-display text-[10px] uppercase tracking-[0.2em] transition-opacity ${
                    isActive
                      ? 'text-[#F2CE7E] opacity-100'
                      : 'text-[#A99D8E] opacity-0 group-hover:opacity-90'
                  }`}
                >
                  {chapter.label}
                </span>
                <span
                  className={`block h-[2px] rounded-full transition-all duration-300 ${
                    isActive
                      ? 'w-7 bg-[#F2CE7E]'
                      : 'w-3 bg-[#A99D8E]/45 group-hover:w-5 group-hover:bg-[#D4AF5A]/80'
                  }`}
                />
              </button>
            );
          })}
        </nav>

        {/* Bottom hairline scroll progress meter */}
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-0 bottom-0 z-20 h-[2px] bg-[#D4AF5A]/12"
        >
          <div
            className="h-full origin-left bg-gradient-to-r from-[#9E7424] via-[#D4AF5A] to-[#F2CE7E]"
            style={{ transform: `scaleX(${progress.toFixed(4)})` }}
          />
        </div>
      </div>
    </section>
  );
}
