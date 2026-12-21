import { useEffect, useRef } from 'react';
import { X } from 'lucide-react';

interface PrivacyNoticeDialogProps {
  open: boolean;
  onClose: () => void;
}

/**
 * Minimal, keyboard-accessible Privacy Notice explaining waitlist email use.
 * Supports direct `/privacy` URL entry as well as in-page footer/form triggers.
 */
export function PrivacyNoticeDialog({ open, onClose }: PrivacyNoticeDialogProps) {
  const closeRef = useRef<HTMLButtonElement | null>(null);
  const dialogRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (!open) return;
    const prevFocus = document.activeElement as HTMLElement | null;
    closeRef.current?.focus();

    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault();
        onClose();
        return;
      }
      if (event.key === 'Tab' && dialogRef.current) {
        const focusables = Array.from(
          dialogRef.current.querySelectorAll<HTMLElement>(
            'button:not([disabled]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])'
          )
        );
        if (focusables.length === 0) return;
        const first = focusables[0];
        const last = focusables[focusables.length - 1];
        const active = document.activeElement as HTMLElement | null;
        if (event.shiftKey) {
          if (active === first || !dialogRef.current.contains(active)) {
            event.preventDefault();
            last.focus();
          }
        } else if (active === last || !dialogRef.current.contains(active)) {
          event.preventDefault();
          first.focus();
        }
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => {
      window.removeEventListener('keydown', onKeyDown);
      prevFocus?.focus?.();
    };
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-[#070504]/85 p-4 backdrop-blur-sm"
      role="dialog"
      aria-modal="true"
      aria-labelledby="privacy-dialog-title"
      onClick={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <div
        ref={dialogRef}
        className="relative my-auto max-h-[calc(100svh-2rem)] w-full max-w-lg overflow-y-auto rounded-2xl border border-[#D4AF5A]/30 bg-[#140E0A] p-6 text-left shadow-2xl sm:p-8"
      >
        <button
          ref={closeRef}
          type="button"
          onClick={onClose}
          aria-label="Close privacy notice"
          className="absolute right-4 top-4 inline-flex min-h-[44px] min-w-[44px] items-center justify-center rounded-full text-[#A99D8E] transition-colors hover:bg-[#2A180D] hover:text-[#F7F2EA]"
        >
          <X className="h-5 w-5" aria-hidden="true" />
        </button>

        <p className="font-display text-[11px] font-medium uppercase tracking-[0.28em] text-[#D4AF5A]">
          Privacy
        </p>
        <h2
          id="privacy-dialog-title"
          className="mt-2 font-display text-2xl font-bold uppercase tracking-[0.04em] text-[#F7F2EA]"
        >
          Founding List Privacy Notice
        </h2>

        <div className="mt-5 space-y-3.5 text-sm leading-relaxed text-[#D0C5B6]">
          <p>
            When the ArmSphere Founding List opens, we collect only your email
            address (and optional display details you choose to share during
            verification) to confirm your spot, issue a one-time claim token at
            launch, and prevent duplicate or automated entries.
          </p>
          <p>
            Your email address is never displayed publicly, never sold, and
            never shared with third parties outside transactional email
            delivery. Founder names are never published automatically — any
            public recognition remains strictly opt-in.
          </p>
          <p>
            While the campaign is closed, this page does not record or transmit
            email addresses. Accounts and authentication live exclusively inside
            the ArmSphere Android app.
          </p>
        </div>

        <div className="mt-7 flex justify-end">
          <button
            type="button"
            onClick={onClose}
            className="min-h-[44px] rounded-xl border border-[#D4AF5A]/45 px-5 font-display text-xs font-semibold uppercase tracking-[0.14em] text-[#F2CE7E] transition-colors hover:bg-[#2A180D]"
          >
            Close
          </button>
        </div>
      </div>
    </div>
  );
}
