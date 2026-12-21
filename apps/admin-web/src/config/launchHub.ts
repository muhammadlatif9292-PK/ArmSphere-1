import emblemWebp from '@/assets/media/armsphere-emblem.webp';
import stage01Table from '@/assets/media/stage-01-table.webp';
import stage02Grip from '@/assets/media/stage-02-grip.webp';
import stage03Call from '@/assets/media/stage-03-call.webp';
import stage04Battle from '@/assets/media/stage-04-battle.webp';
import stage05Aftermath from '@/assets/media/stage-05-aftermath.webp';

/**
 * Campaign CTA state.
 *
 * C1 ships strictly in `'coming_soon'` (fail-closed, zero backend calls).
 * C2 wires `'open'` to the existing Phase A `/waitlist` endpoint.
 * D1 enables `'launched'` once a signed APK GitHub Release is approved.
 */
export type LaunchHubMode = 'coming_soon' | 'open';

export interface FilmChapter {
  id: string;
  label: string;
  eyebrow: string;
  headline: string;
  /** Optional split beat rendered at the peak of the `call` chapter. */
  splitBeat?: {
    first: string;
    second: string;
  };
  caption?: string;
  imageSrc: string;
  imageAlt: string;
  /** Normalized scroll range inside the sticky film track [0..1]. */
  start: number;
  end: number;
  /** Gentle Ken Burns motion envelope driven strictly by scroll progress. */
  scaleFrom: number;
  scaleTo: number;
  shiftYFrom: number;
  shiftYTo: number;
  /** Optional restrained deep-crimson rim bloom (0..1) for decisive beats. */
  crimsonIntensity: number;
  /** Shows the ArmSphere emblem reveal overlay on the final film chapter. */
  showEmblemReveal?: boolean;
  /** Aligns focal subject gently for portrait mobile crops. */
  objectPosition: string;
  /** Places editorial headline above hands/grip when subjects fill lower center. */
  textPosition?: 'top' | 'bottom';
}

export interface MediaSlotConfig {
  /** Approved external B2/R2 film URL inserted in Phase C3 (empty in C1). */
  videoSrc?: string;
  /** Optional mobile rendition URL inserted in Phase C3. */
  mobileVideoSrc?: string;
  /** Optional user-enabled referee voice cue URL inserted in Phase C3. */
  audioCueSrc?: string;
  /** Immediate opening poster frame while video metadata loads. */
  posterSrc: string;
}

export const BRAND_EMBLEM_SRC = emblemWebp;

export const MEDIA_SLOT: MediaSlotConfig = {
  posterSrc: stage01Table,
};

/**
 * Defaults strictly to `'coming_soon'` (fail-closed) until production Resend
 * delivery and campaign settings are enabled by the owner.
 */
export const INITIAL_LAUNCH_MODE: LaunchHubMode =
  import.meta.env.VITE_WAITLIST_FORM_ENABLED === 'true' ? 'open' : 'coming_soon';

export const FILM_CHAPTERS: readonly FilmChapter[] = [
  {
    id: 'table',
    label: '01',
    eyebrow: 'Opening',
    headline: 'THE TABLE IS SET.',
    caption: 'A quiet room. One light. One table.',
    imageSrc: stage01Table,
    imageAlt:
      'A matte-black armwrestling table illuminated by a single warm golden overhead beam in darkness',
    start: 0.0,
    end: 0.2,
    scaleFrom: 1.0,
    scaleTo: 1.1,
    shiftYFrom: 0,
    shiftYTo: -1.5,
    crimsonIntensity: 0,
    objectPosition: '50% 52%',
  },
  {
    id: 'grip',
    label: '02',
    eyebrow: 'The Grip',
    headline: 'EVERY MATCH STARTS WITH CONTROL.',
    imageSrc: stage02Grip,
    imageAlt:
      'Two chalked forearms meeting on dark leather elbow pads as a single referee sets the grip from behind the table',
    start: 0.17,
    end: 0.37,
    scaleFrom: 1.02,
    scaleTo: 1.12,
    shiftYFrom: 1.2,
    shiftYTo: -1.0,
    crimsonIntensity: 0,
    objectPosition: '50% 58%',
    textPosition: 'top',
  },
  {
    id: 'call',
    label: '03',
    eyebrow: 'The Call',
    headline: 'READY… GO.',
    splitBeat: {
      first: 'READY…',
      second: 'GO.',
    },
    imageSrc: stage03Call,
    imageAlt:
      'Locked chalk-dusted hands centered over the table while the referee hovers hands back before the start call',
    start: 0.34,
    end: 0.56,
    scaleFrom: 1.02,
    scaleTo: 1.14,
    shiftYFrom: 1.0,
    shiftYTo: -1.8,
    crimsonIntensity: 0.48,
    objectPosition: '50% 62%',
  },
  {
    id: 'battle',
    label: '04',
    eyebrow: 'The Match',
    headline: 'STRENGTH. TECHNIQUE. RESPECT.',
    imageSrc: stage04Battle,
    imageAlt:
      'Locked right hands at peak tension surrounded by a burst of white magnesium chalk under a golden diagonal shaft of light',
    start: 0.53,
    end: 0.74,
    scaleFrom: 1.06,
    scaleTo: 1.0,
    shiftYFrom: -0.8,
    shiftYTo: 1.2,
    crimsonIntensity: 0.28,
    objectPosition: '50% 48%',
  },
  {
    id: 'aftermath',
    label: '05',
    eyebrow: 'The Finish',
    headline: 'EARNED AT THE PAD.',
    imageSrc: stage05Aftermath,
    imageAlt:
      'A chalk-dusted forearm resting beside a dark leather pin pad as chalk dust drifts upward into obsidian darkness',
    start: 0.71,
    end: 0.87,
    scaleFrom: 1.04,
    scaleTo: 1.0,
    shiftYFrom: 1.0,
    shiftYTo: 0,
    crimsonIntensity: 0,
    objectPosition: '42% 68%',
  },
  {
    id: 'reveal',
    label: '06',
    eyebrow: 'ArmSphere',
    headline: 'A SPORT. A COMMUNITY. A NEW HOME.',
    imageSrc: stage05Aftermath,
    imageAlt:
      'ArmSphere forged gold emblem emerging from obsidian darkness above drifting chalk dust',
    start: 0.84,
    end: 1.0,
    scaleFrom: 1.0,
    scaleTo: 1.06,
    shiftYFrom: 0,
    shiftYTo: 3.0,
    crimsonIntensity: 0,
    showEmblemReveal: true,
    objectPosition: '50% 78%',
  },
];
