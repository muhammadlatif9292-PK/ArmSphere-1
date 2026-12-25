import { useEffect, useState } from 'react';
import { Volume2, VolumeX } from 'lucide-react';
import { BRAND_EMBLEM_SRC } from '@/config/launchHub';

interface CinematicHeaderProps {
  audioAvailable: boolean;
  soundEnabled: boolean;
  isLaunched?: boolean;
  onToggleSound: () => void;
  onJumpToJoin: () => void;
}

export function CinematicHeader({
  audioAvailable,
  soundEnabled,
  isLaunched = false,
  onToggleSound,
  onJumpToJoin,
}: CinematicHeaderProps) {
  const [showAudioNote, setShowAudioNote] = useState(false);

  useEffect(() => {
    if (!showAudioNote) return;
    const timer = window.setTimeout(() => setShowAudioNote(false), 2600);
    return () => window.clearTimeout(timer);
  }, [showAudioNote]);

  const handleSoundClick = () => {
    if (!audioAvailable) {
      setShowAudioNote(true);
      return;
    }
    onToggleSound();
  };

  return (
    <header
      className="pointer-events-none fixed inset-x-0 top-0 z-40 flex items-center justify-between gap-2 px-3 pb-6 pt-3 sm:px-8 sm:pb-7 sm:pt-5"
      style={{
        background:
          'linear-gradient(180deg, #090705 0%, rgba(9, 7, 5, 0.97) 70%, rgba(9, 7, 5, 0) 100%)',
      }}
      role="banner"
    >
      <a
        href="#top"
        aria-label="ArmSphere — back to opening"
        className="pointer-events-auto group inline-flex min-h-[44px] shrink-0 items-center gap-2 rounded-full pr-1 transition-opacity hover:opacity-90 sm:gap-2.5 sm:pr-2"
      >
        <img
          src={BRAND_EMBLEM_SRC}
          alt=""
          width={32}
          height={32}
          className="h-7 w-7 shrink-0 rounded-full object-cover ring-1 ring-[#D4AF5A]/40 transition-transform duration-300 group-hover:scale-105 sm:h-8 sm:w-8"
        />
        <span className="whitespace-nowrap font-display text-[11px] font-bold uppercase tracking-[0.14em] text-[#F7F2EA] sm:text-[15px] sm:tracking-[0.2em]">
          ArmSphere
        </span>
      </a>

      <nav
        aria-label="Page controls"
        className="pointer-events-auto relative flex shrink-0 items-center gap-1.5 sm:gap-3"
      >
        <button
          type="button"
          onClick={handleSoundClick}
          aria-pressed={audioAvailable ? soundEnabled : false}
          aria-label={
            audioAvailable
              ? soundEnabled
                ? 'Mute referee audio cue'
                : 'Enable referee audio cue'
              : 'Sound muted — referee audio arrives with the final film'
          }
          title={
            audioAvailable
              ? soundEnabled
                ? 'Mute sound'
                : 'Enable sound'
              : 'Sound arrives with the final film'
          }
          className="inline-flex min-h-[44px] min-w-[44px] shrink-0 items-center justify-center gap-2 rounded-full border border-[#D4AF5A]/25 bg-[#090705]/75 px-2.5 text-xs font-medium tracking-[0.08em] text-[#D0C5B6] backdrop-blur-md transition-colors hover:border-[#F2CE7E]/55 hover:text-[#F7F2EA] sm:px-3"
        >
          {soundEnabled && audioAvailable ? (
            <Volume2 className="h-4 w-4 text-[#F2CE7E]" aria-hidden="true" />
          ) : (
            <VolumeX className="h-4 w-4 text-[#A99D8E]" aria-hidden="true" />
          )}
          <span className="hidden uppercase sm:inline">
            {soundEnabled && audioAvailable ? 'Sound On' : 'Muted'}
          </span>
        </button>

        {showAudioNote ? (
          <span
            role="status"
            aria-live="polite"
            className="absolute right-0 top-[52px] whitespace-nowrap rounded-lg border border-[#D4AF5A]/30 bg-[#140E0A]/95 px-3 py-1.5 text-[11px] text-[#D0C5B6] shadow-lg backdrop-blur-md"
          >
            Audio arrives with the final film
          </span>
        ) : null}

        <button
          type="button"
          onClick={onJumpToJoin}
          className="inline-flex min-h-[44px] shrink-0 items-center whitespace-nowrap rounded-full border border-[#D4AF5A]/55 bg-[#140E0A]/85 px-3.5 text-[11px] font-semibold uppercase tracking-[0.12em] text-[#F2CE7E] backdrop-blur-md transition-colors hover:border-[#F2CE7E] hover:bg-[#2A180D]/90 hover:text-[#FFF4CF] sm:px-4 sm:text-xs sm:tracking-[0.14em]"
        >
          {isLaunched ? (
            <span>Download</span>
          ) : (
            <>
              <span className="sm:hidden">Join List</span>
              <span className="hidden sm:inline">Interest List</span>
            </>
          )}
        </button>
      </nav>
    </header>
  );
}
