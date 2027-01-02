import { useCallback, useEffect, useState } from 'react';
import {
  BRAND_EMBLEM_SRC,
  CURRENT_LAUNCH_MODE,
  MEDIA_SLOT,
} from '@/config/launchHub';
import { CinematicHeader } from '@/components/CinematicHeader';
import { CinematicFilmStage } from '@/components/CinematicFilmStage';
import { InvitationPanel } from '@/components/InvitationPanel';
import { PrivacyNoticeDialog } from '@/components/PrivacyNoticeDialog';

function normalizePath(pathname: string): string {
  return pathname.replace(/\/+$/, '') || '/';
}

export default function App() {
  const [soundEnabled, setSoundEnabled] = useState(false);
  const [privacyOpen, setPrivacyOpen] = useState<boolean>(() => {
    if (typeof window === 'undefined') return false;
    return normalizePath(window.location.pathname) === '/privacy';
  });

  const audioAvailable = Boolean(MEDIA_SLOT.audioCueSrc);
  const isLaunched = CURRENT_LAUNCH_MODE === 'launched';

  const scrollToInvitation = useCallback((behavior?: ScrollBehavior) => {
    const target = document.getElementById('join');
    const heading = document.getElementById('invitation-heading');
    const reducedMotion =
      typeof window.matchMedia === 'function' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (target) {
      target.scrollIntoView({
        behavior: behavior ?? (reducedMotion ? 'auto' : 'smooth'),
        block: 'start',
      });
    }
    heading?.focus({ preventScroll: true });
  }, []);

  useEffect(() => {
    const onPopState = () => {
      const path = normalizePath(window.location.pathname);
      setPrivacyOpen(path === '/privacy');
      if (path === '/download') {
        scrollToInvitation();
      }
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, [scrollToInvitation]);

  useEffect(() => {
    if (typeof window === 'undefined') return;
    if (normalizePath(window.location.pathname) === '/download') {
      scrollToInvitation('auto');
    }
  }, [scrollToInvitation]);

  const handleOpenPrivacy = useCallback(() => {
    setPrivacyOpen(true);
    if (normalizePath(window.location.pathname) !== '/privacy') {
      window.history.pushState({ privacy: true }, '', '/privacy');
    }
  }, []);

  const handleClosePrivacy = useCallback(() => {
    setPrivacyOpen(false);
    if (normalizePath(window.location.pathname) === '/privacy') {
      if (window.history.state?.privacy === true) {
        window.history.back();
      } else {
        window.history.replaceState({}, '', '/');
      }
    }
  }, []);

  const handleJumpToJoin = useCallback(() => {
    scrollToInvitation();
  }, [scrollToInvitation]);

  return (
    <div className="min-h-screen w-full bg-[#090705] text-[#F7F2EA]">
      <a
        href="#join"
        className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-50 focus:rounded-lg focus:bg-[#F2CE7E] focus:px-4 focus:py-2 focus:font-display focus:text-xs focus:font-bold focus:uppercase focus:text-[#090705]"
      >
        {isLaunched ? 'Skip to Android Download' : 'Skip to Interest List'}
      </a>

      <CinematicHeader
        audioAvailable={audioAvailable}
        soundEnabled={soundEnabled}
        isLaunched={isLaunched}
        onToggleSound={() => setSoundEnabled((prev) => !prev)}
        onJumpToJoin={handleJumpToJoin}
      />

      <main>
        <CinematicFilmStage soundEnabled={soundEnabled} />
        <InvitationPanel
          mode={CURRENT_LAUNCH_MODE}
          onOpenPrivacy={handleOpenPrivacy}
        />
      </main>

      <footer className="border-t border-[#D4AF5A]/15 bg-[#070504] px-6 py-8 sm:px-10">
        <div className="mx-auto flex max-w-5xl flex-col items-center justify-between gap-4 text-center text-xs text-[#A99D8E] sm:flex-row sm:text-left">
          <div className="flex items-center gap-2.5">
            <img
              src={BRAND_EMBLEM_SRC}
              alt=""
              width={32}
              height={24}
              className="h-6 w-auto shrink-0 object-contain"
            />
            <p className="font-display font-bold uppercase tracking-[0.2em] text-[#D0C5B6]">
              ArmSphere
            </p>
          </div>

          <div className="flex flex-wrap items-center justify-center gap-x-6 gap-y-2">
            <span className="text-[11px] text-[#A99D8E]">
              {isLaunched
                ? 'Official Android APK'
                : 'Android · Coming soon'}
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
