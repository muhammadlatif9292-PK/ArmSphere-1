import { useCallback, useEffect, useState } from 'react';
import {
  INITIAL_LAUNCH_MODE,
  MEDIA_SLOT,
} from '@/config/launchHub';
import { CinematicHeader } from '@/components/CinematicHeader';
import { CinematicFilmStage } from '@/components/CinematicFilmStage';
import { InvitationPanel } from '@/components/InvitationPanel';
import { PrivacyNoticeDialog } from '@/components/PrivacyNoticeDialog';

export default function App() {
  const [soundEnabled, setSoundEnabled] = useState(false);
  const [privacyOpen, setPrivacyOpen] = useState<boolean>(() => {
    if (typeof window === 'undefined') return false;
    return window.location.pathname.replace(/\/+$/, '') === '/privacy';
  });

  const audioAvailable = Boolean(MEDIA_SLOT.audioCueSrc);

  useEffect(() => {
    const onPopState = () => {
      setPrivacyOpen(window.location.pathname.replace(/\/+$/, '') === '/privacy');
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, []);

  const handleOpenPrivacy = useCallback(() => {
    setPrivacyOpen(true);
    if (window.location.pathname.replace(/\/+$/, '') !== '/privacy') {
      window.history.pushState({ privacy: true }, '', '/privacy');
    }
  }, []);

  const handleClosePrivacy = useCallback(() => {
    setPrivacyOpen(false);
    if (window.location.pathname.replace(/\/+$/, '') === '/privacy') {
      if (window.history.state?.privacy === true) {
        window.history.back();
      } else {
        window.history.replaceState({}, '', '/');
      }
    }
  }, []);

  const handleJumpToJoin = useCallback(() => {
    const target = document.getElementById('join');
    const heading = document.getElementById('invitation-heading');
    const reducedMotion =
      typeof window.matchMedia === 'function' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (target) {
      target.scrollIntoView({
        behavior: reducedMotion ? 'auto' : 'smooth',
        block: 'start',
      });
    }
    heading?.focus({ preventScroll: true });
  }, []);

  return (
    <div className="min-h-screen w-full bg-[#090705] text-[#F7F2EA]">
      <a
        href="#join"
        className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-50 focus:rounded-lg focus:bg-[#F2CE7E] focus:px-4 focus:py-2 focus:font-display focus:text-xs focus:font-bold focus:uppercase focus:text-[#090705]"
      >
        Skip to Founding List
      </a>

      <CinematicHeader
        audioAvailable={audioAvailable}
        soundEnabled={soundEnabled}
        onToggleSound={() => setSoundEnabled((prev) => !prev)}
        onJumpToJoin={handleJumpToJoin}
      />

      <main>
        <CinematicFilmStage soundEnabled={soundEnabled} />
        <InvitationPanel
          mode={INITIAL_LAUNCH_MODE}
          onOpenPrivacy={handleOpenPrivacy}
        />
      </main>

      <footer className="border-t border-[#D4AF5A]/15 bg-[#070504] px-6 py-8 sm:px-10">
        <div className="mx-auto flex max-w-5xl flex-col items-center justify-between gap-4 text-center text-xs text-[#A99D8E] sm:flex-row sm:text-left">
          <div className="space-y-1">
            <p className="font-display font-bold uppercase tracking-[0.2em] text-[#D0C5B6]">
              ArmSphere
            </p>
            <p className="text-[11px] text-[#A99D8E]">
              Concept imagery shown — original film in production.
            </p>
          </div>

          <div className="flex flex-wrap items-center justify-center gap-x-6 gap-y-2">
            <span className="text-[11px] text-[#A99D8E]">
              Android app coming soon · No web login
            </span>
            <button
              type="button"
              onClick={handleOpenPrivacy}
              className="min-h-[44px] text-xs font-medium text-[#D0C5B6] underline decoration-[#D4AF5A]/45 underline-offset-4 transition-colors hover:text-[#F2CE7E]"
            >
              Privacy
            </button>
          </div>
        </div>
      </footer>

      <PrivacyNoticeDialog open={privacyOpen} onClose={handleClosePrivacy} />
    </div>
  );
}
