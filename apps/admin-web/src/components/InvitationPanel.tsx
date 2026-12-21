import { FormEvent, useState } from 'react';
import { ShieldCheck } from 'lucide-react';
import { BRAND_EMBLEM_SRC, type LaunchHubMode } from '@/config/launchHub';

interface InvitationPanelProps {
  mode: LaunchHubMode;
  onOpenPrivacy: () => void;
}

/**
 * Final Forged Mythic pre-launch invitation section (`#join`).
 *
 * C1 invariant:
 * - Zero fake capacity numbers, zero countdown timer, zero fake success state.
 * - While `mode === 'coming_soon'`, the form stays honestly disabled until
 *   Phase C2 wires `/waitlist` and live Resend email verification is configured.
 * - Structured so D1 can swap this panel's primary CTA to the approved signed
 *   Android APK release without rewriting the cinematic sequence.
 */
export function InvitationPanel({ mode, onOpenPrivacy }: InvitationPanelProps) {
  const [email, setEmail] = useState('');
  const [notice, setNotice] = useState<string | null>(null);
  const isComingSoon = mode === 'coming_soon';

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (isComingSoon) {
      setNotice(
        'Registration is not open yet. Live email verification must be active before Founding spots can be claimed.'
      );
      return;
    }
    const trimmed = email.trim();
    if (!trimmed || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(trimmed)) {
      setNotice('Please enter a valid email address.');
      return;
    }
    setNotice('Waitlist API connection is scheduled for Phase C2.');
  };

  return (
    <section
      id="join"
      aria-labelledby="invitation-heading"
      className="relative isolate overflow-hidden bg-[#090705] px-6 py-28 sm:px-10 sm:py-36"
    >
      {/* Subtle warm ember pool beneath the emblem — no harsh borders or neon */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-x-0 top-0 h-[420px]"
        style={{
          background:
            'radial-gradient(ellipse 56% 62% at 50% 0%, rgba(212, 175, 90, 0.14) 0%, rgba(42, 24, 13, 0.18) 40%, rgba(9, 7, 5, 0) 78%)',
        }}
      />

      <div className="relative mx-auto max-w-2xl text-center">
        <img
          src={BRAND_EMBLEM_SRC}
          alt="ArmSphere emblem"
          width={68}
          height={68}
          className="mx-auto mb-8 h-16 w-16 rounded-full ring-1 ring-[#D4AF5A]/45 shadow-[0_0_48px_rgba(212,175,90,0.16)]"
        />

        <p className="mb-3 font-display text-[11px] font-medium uppercase tracking-[0.38em] text-[#D4AF5A]">
          Coming Soon · Android
        </p>

        <h2
          id="invitation-heading"
          tabIndex={-1}
          className="text-forged-gold font-display text-4xl font-bold uppercase tracking-[0.06em] outline-none sm:text-6xl"
        >
          The First 50.
        </h2>

        <p className="mx-auto mt-4 max-w-lg text-base leading-relaxed text-[#D0C5B6] sm:text-lg">
          Be part of the beginning. Reserve your place on the ArmSphere Founding
          List when registration opens.
        </p>

        {/* Quiet editorial hairline reward ledger — intentionally NOT generic SaaS cards */}
        <div
          aria-label="Early member rewards"
          className="mx-auto mt-12 border-y border-[#D4AF5A]/22 text-left"
        >
          <div className="grid gap-1 border-b border-[#D4AF5A]/15 py-5 sm:grid-cols-[120px_1fr] sm:items-baseline sm:gap-6">
            <span className="font-display text-sm font-bold uppercase tracking-[0.16em] text-[#F2CE7E]">
              001 — 050
            </span>
            <div>
              <h3 className="font-display text-base font-bold uppercase tracking-[0.08em] text-[#F7F2EA]">
                Founding Members
              </h3>
              <p className="mt-1 text-sm leading-relaxed text-[#A99D8E]">
                The first 50 unique verified pre-launch emails receive permanent{' '}
                <strong className="font-medium text-[#D0C5B6]">
                  Forged Mythic
                </strong>{' '}
                (Warm Mythic Edition) access and a numbered Founder identity.
              </p>
            </div>
          </div>

          <div className="grid gap-1 py-5 sm:grid-cols-[120px_1fr] sm:items-baseline sm:gap-6">
            <span className="font-display text-sm font-bold uppercase tracking-[0.16em] text-[#D4AF5A]">
              30 Days
            </span>
            <div>
              <h3 className="font-display text-base font-bold uppercase tracking-[0.08em] text-[#F7F2EA]">
                Launch Wave
              </h3>
              <p className="mt-1 text-sm leading-relaxed text-[#A99D8E]">
                Eligible new accounts created within the first 30 days after
                official launch receive permanent{' '}
                <strong className="font-medium text-[#D0C5B6]">
                  Forged Mythic
                </strong>{' '}
                access and a Launch Wave badge. No Founder number is assigned.
              </p>
            </div>
          </div>
        </div>

        <p className="mt-4 text-xs text-[#A99D8E]">
          Classic Arena (Original Titanium Luxe) remains available to every
          member. Launch date will be announced here — no countdown.
        </p>

        {/* Pre-launch waitlist shell — honestly disabled in C1 */}
        <div
          className="mx-auto mt-10 max-w-md rounded-2xl border border-[#D4AF5A]/22 bg-[#140E0A]/85 p-5 sm:p-6"
          data-testid="waitlist-shell"
        >
          <div className="mb-4 inline-flex items-center gap-2 rounded-full border border-[#D4AF5A]/30 bg-[#2A180D]/55 px-3 py-1">
            <span
              className="h-1.5 w-1.5 rounded-full bg-[#D4AF5A]"
              aria-hidden="true"
            />
            <span className="font-display text-[11px] font-medium uppercase tracking-[0.18em] text-[#F2CE7E]">
              {isComingSoon ? 'Opening Soon' : 'Join the Founding List'}
            </span>
          </div>

          <form onSubmit={handleSubmit} noValidate className="space-y-3">
            <label htmlFor="waitlist-email" className="sr-only">
              Email address
            </label>
            <input
              id="waitlist-email"
              type="email"
              inputMode="email"
              autoComplete="email"
              placeholder="you@example.com"
              value={email}
              disabled={isComingSoon}
              onChange={(event) => {
                setEmail(event.target.value);
                if (notice) setNotice(null);
              }}
              aria-describedby="waitlist-status-note"
              className="min-h-[48px] w-full rounded-xl border border-[#D4AF5A]/25 bg-[#090705] px-4 text-sm text-[#F7F2EA] placeholder:text-[#A99D8E]/70 transition-colors focus:border-[#F2CE7E] disabled:cursor-not-allowed disabled:opacity-60"
            />
            <button
              type="submit"
              disabled={isComingSoon}
              className="btn-forged-gold min-h-[48px] w-full rounded-xl px-6 font-display text-xs font-bold uppercase tracking-[0.16em] transition-all disabled:cursor-not-allowed disabled:opacity-65 sm:text-sm"
            >
              Join the Founding List
            </button>
          </form>

          <p
            id="waitlist-status-note"
            role="status"
            aria-live="polite"
            className="mt-4 flex items-start justify-center gap-2 text-xs leading-relaxed text-[#A99D8E]"
          >
            <ShieldCheck
              className="mt-0.5 h-3.5 w-3.5 shrink-0 text-[#D4AF5A]"
              aria-hidden="true"
            />
            <span>
              {notice ??
                (isComingSoon
                  ? 'Waitlist opens once live email verification is enabled. No spots are being recorded yet.'
                  : 'Email verification is required. Spots are never assigned before confirmation.')}
            </span>
          </p>

          <p className="mt-3 text-[11px] text-[#A99D8E]">
            Used strictly for launch access and verification.{' '}
            <button
              type="button"
              onClick={onOpenPrivacy}
              className="underline decoration-[#D4AF5A]/50 underline-offset-4 transition-colors hover:text-[#F2CE7E]"
            >
              Privacy notice
            </button>
          </p>
        </div>
      </div>
    </section>
  );
}
