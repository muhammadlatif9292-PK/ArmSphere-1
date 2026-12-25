import { FormEvent, useEffect, useState } from 'react';
import {
  Check,
  CheckCircle2,
  ChevronDown,
  Copy,
  Download,
  ExternalLink,
  ShieldCheck,
} from 'lucide-react';
import { BRAND_EMBLEM_SRC, type LaunchHubMode } from '@/config/launchHub';
import {
  RAW_RELEASE_METADATA,
  formatFileSize,
  formatMinAndroidVersion,
  formatReleaseDateUtc,
  validateReleaseMetadata,
  type ValidatedReleaseMetadata,
} from '@/config/releaseMetadata';
import {
  fetchInterestCount,
  submitInterestEmail,
  type InterestCountData,
  type InterestSubmitResult,
} from '@/services/waitlistApi';

interface InvitationPanelProps {
  mode: LaunchHubMode;
  onOpenPrivacy: () => void;
  /** Optional static release metadata override (used strictly for testing). */
  release?: unknown;
}

const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/**
 * Final Forged Mythic pre-launch invitation section (`#join`).
 *
 * Phase C2 invariants:
 * - Zero fake capacity numbers, zero countdown timer, zero fake success state.
 * - While `mode === 'coming_soon'`, the form stays honestly disabled until
 *   Resend live email verification and the backend campaign are enabled.
 * - When `mode === 'open'`, submits to `POST /api/v1/waitlist` and fails closed
 *   on every non-202 response (`WAITLIST_DISABLED`, email unavailable, 429, error).
 * - Structured so D1 can swap this panel's primary CTA to the approved signed
 *   Android APK release without rewriting the cinematic sequence.
 */
function DownloadCentreContent({
  release,
  onOpenPrivacy,
}: {
  release: ValidatedReleaseMetadata;
  onOpenPrivacy: () => void;
}) {
  const [copyState, setCopyState] = useState<'idle' | 'copied' | 'failed'>('idle');

  const handleCopyChecksum = async () => {
    try {
      if (
        typeof navigator === 'undefined' ||
        !navigator.clipboard ||
        typeof navigator.clipboard.writeText !== 'function'
      ) {
        setCopyState('failed');
        return;
      }
      await navigator.clipboard.writeText(release.sha256);
      setCopyState('copied');
      window.setTimeout(() => setCopyState('idle'), 2400);
    } catch {
      setCopyState('failed');
    }
  };

  return (
    <>
      <p className="mb-3 font-display text-[11px] font-medium uppercase tracking-[0.38em] text-[#D4AF5A]">
        Official Release · Android
      </p>

      <h2
        id="invitation-heading"
        tabIndex={-1}
        className="text-forged-gold font-display text-4xl font-bold uppercase tracking-[0.06em] outline-none sm:text-6xl"
      >
        The Arena Is Open.
      </h2>

      <p className="mx-auto mt-4 max-w-lg text-base leading-relaxed text-[#D0C5B6] sm:text-lg">
        Install the verified ArmSphere Android release directly from GitHub
        Releases. Sign in or create your account inside the app.
      </p>

      {/* Primary Download CTA */}
      <div className="mx-auto mt-9 max-w-md space-y-3" data-testid="download-centre">
        <a
          href={release.downloadUrl}
          rel="noopener noreferrer"
          className="btn-forged-gold inline-flex min-h-[52px] w-full items-center justify-center gap-2.5 rounded-xl px-6 font-display text-xs font-bold uppercase tracking-[0.16em] transition-all sm:text-sm"
        >
          <Download className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>Download ArmSphere for Android</span>
        </a>
        <p className="text-xs text-[#A99D8E]">
          {release.apkFilename} · {formatFileSize(release.fileSizeBytes)} ·{' '}
          {formatMinAndroidVersion(release.minAndroidApi)}
        </p>
      </div>

      {/* Editorial release ledger */}
      <div
        aria-label="Release details"
        className="mx-auto mt-10 max-w-xl border-y border-[#D4AF5A]/22 text-left"
      >
        <dl className="divide-y divide-[#D4AF5A]/15 text-sm">
          <div className="grid gap-1 py-3.5 sm:grid-cols-[150px_1fr] sm:gap-6">
            <dt className="font-display text-xs font-bold uppercase tracking-[0.14em] text-[#D4AF5A]">
              Version
            </dt>
            <dd className="text-[#F7F2EA]">
              {release.tag} ({release.versionName}, build {release.versionCode})
            </dd>
          </div>

          <div className="grid gap-1 py-3.5 sm:grid-cols-[150px_1fr] sm:gap-6">
            <dt className="font-display text-xs font-bold uppercase tracking-[0.14em] text-[#D4AF5A]">
              Published
            </dt>
            <dd className="text-[#F7F2EA]">
              {formatReleaseDateUtc(release.publishedAtUtc)}
            </dd>
          </div>

          <div className="grid gap-1 py-3.5 sm:grid-cols-[150px_1fr] sm:gap-6">
            <dt className="font-display text-xs font-bold uppercase tracking-[0.14em] text-[#D4AF5A]">
              File Size
            </dt>
            <dd className="text-[#F7F2EA]">
              {formatFileSize(release.fileSizeBytes)} ({release.fileSizeBytes.toLocaleString('en-US')} bytes)
            </dd>
          </div>

          <div className="grid gap-1 py-3.5 sm:grid-cols-[150px_1fr] sm:gap-6">
            <dt className="font-display text-xs font-bold uppercase tracking-[0.14em] text-[#D4AF5A]">
              Minimum Android
            </dt>
            <dd className="text-[#F7F2EA]">
              {formatMinAndroidVersion(release.minAndroidApi)}
            </dd>
          </div>

          <div className="grid gap-1 py-3.5 sm:grid-cols-[150px_1fr] sm:gap-6">
            <dt className="font-display text-xs font-bold uppercase tracking-[0.14em] text-[#D4AF5A]">
              Release Notes
            </dt>
            <dd className="whitespace-pre-line text-sm leading-relaxed text-[#D0C5B6]">
              {release.releaseNotes}
            </dd>
          </div>

          <div className="grid gap-2 py-4 sm:grid-cols-[150px_1fr] sm:gap-6">
            <dt className="font-display text-xs font-bold uppercase tracking-[0.14em] text-[#D4AF5A]">
              SHA-256
            </dt>
            <dd className="space-y-2.5">
              <code
                data-testid="release-sha256"
                className="block break-all rounded-lg border border-[#D4AF5A]/22 bg-[#090705] px-3 py-2 font-mono text-[11px] leading-relaxed text-[#F2CE7E]"
              >
                {release.sha256}
              </code>
              <div className="flex flex-wrap items-center gap-3">
                <button
                  type="button"
                  onClick={handleCopyChecksum}
                  className="inline-flex min-h-[40px] items-center gap-1.5 rounded-lg border border-[#D4AF5A]/40 bg-[#140E0A] px-3 text-xs font-medium text-[#F2CE7E] transition-colors hover:border-[#F2CE7E] hover:text-[#FFF4CF]"
                >
                  {copyState === 'copied' ? (
                    <>
                      <Check className="h-3.5 w-3.5" aria-hidden="true" />
                      <span>Copied</span>
                    </>
                  ) : (
                    <>
                      <Copy className="h-3.5 w-3.5" aria-hidden="true" />
                      <span>Copy Checksum</span>
                    </>
                  )}
                </button>
                <a
                  href={release.checksumUrl}
                  rel="noopener noreferrer"
                  className="inline-flex min-h-[40px] items-center gap-1 text-xs text-[#D0C5B6] underline decoration-[#D4AF5A]/45 underline-offset-4 transition-colors hover:text-[#F2CE7E]"
                >
                  <span>Download .sha256</span>
                  <ExternalLink className="h-3 w-3" aria-hidden="true" />
                </a>
                <span
                  role="status"
                  aria-live="polite"
                  className="text-[11px] text-[#A99D8E]"
                >
                  {copyState === 'copied'
                    ? 'Checksum copied to clipboard.'
                    : copyState === 'failed'
                      ? 'Copy unavailable — select the checksum manually.'
                      : ''}
                </span>
              </div>
            </dd>
          </div>
        </dl>
      </div>

      {/* Expandable verification & installation guidance */}
      <div className="mx-auto mt-6 max-w-xl space-y-3 text-left">
        <details className="group rounded-xl border border-[#D4AF5A]/20 bg-[#140E0A]/75 px-4 py-3">
          <summary className="flex min-h-[36px] cursor-pointer list-none items-center justify-between gap-3 font-display text-xs font-bold uppercase tracking-[0.12em] text-[#F7F2EA]">
            <span>Verify SHA-256 Checksum</span>
            <ChevronDown
              className="h-4 w-4 shrink-0 text-[#D4AF5A] transition-transform group-open:rotate-180"
              aria-hidden="true"
            />
          </summary>
          <div className="mt-3 space-y-3 border-t border-[#D4AF5A]/15 pt-3 text-xs leading-relaxed text-[#D0C5B6]">
            <div>
              <p className="mb-1 font-medium text-[#F7F2EA]">Windows PowerShell</p>
              <code className="block overflow-x-auto rounded-lg bg-[#090705] px-3 py-2 font-mono text-[11px] text-[#F2CE7E]">
                {`Get-FileHash -Algorithm SHA256 .\\${release.apkFilename}`}
              </code>
            </div>
            <div>
              <p className="mb-1 font-medium text-[#F7F2EA]">Linux / macOS</p>
              <code className="block overflow-x-auto rounded-lg bg-[#090705] px-3 py-2 font-mono text-[11px] text-[#F2CE7E]">
                {`sha256sum ${release.apkFilename}`}
              </code>
              <code className="mt-1.5 block overflow-x-auto rounded-lg bg-[#090705] px-3 py-2 font-mono text-[11px] text-[#D0C5B6]">
                {`shasum -a 256 ${release.apkFilename}`}
              </code>
            </div>
            <p className="text-[#A99D8E]">
              Compare the output verbatim against the SHA-256 checksum above. Do
              not install the file if the hash does not match.
            </p>
          </div>
        </details>

        <details className="group rounded-xl border border-[#D4AF5A]/20 bg-[#140E0A]/75 px-4 py-3">
          <summary className="flex min-h-[36px] cursor-pointer list-none items-center justify-between gap-3 font-display text-xs font-bold uppercase tracking-[0.12em] text-[#F7F2EA]">
            <span>Android Installation Guidance</span>
            <ChevronDown
              className="h-4 w-4 shrink-0 text-[#D4AF5A] transition-transform group-open:rotate-180"
              aria-hidden="true"
            />
          </summary>
          <div className="mt-3 space-y-2.5 border-t border-[#D4AF5A]/15 pt-3 text-xs leading-relaxed text-[#D0C5B6]">
            <ol className="list-decimal space-y-1.5 pl-4">
              <li>Download the APK directly from this page (GitHub Releases).</li>
              <li>Open the downloaded file from your browser or Files app.</li>
              <li>
                When Android prompts you, allow &ldquo;Install unknown apps&rdquo;
                for your browser or file manager, then complete installation.
              </li>
              <li>
                After installing, you can turn off &ldquo;Install unknown apps&rdquo;
                again in Android Settings.
              </li>
            </ol>
            <p className="text-[#A99D8E]">
              <strong className="font-medium text-[#D0C5B6]">
                About Google Play Protect:
              </strong>{' '}
              Because this build is distributed outside Google Play as a signed
              direct APK, Play Protect may show a standard sideload check or
              warning. Only proceed if you downloaded the file from this official
              GitHub Release and confirmed the SHA-256 checksum matches.
            </p>
            <p className="text-[#A99D8E]">
              <a
                href="https://developer.android.com/distribute/marketing-tools/alternative-distribution"
                rel="noopener noreferrer"
                className="underline decoration-[#D4AF5A]/45 underline-offset-4 transition-colors hover:text-[#F2CE7E]"
              >
                Android sideloading overview
              </a>
            </p>
          </div>
        </details>
      </div>

      {/* Early launch reward summary — no cap, no Founder numbers */}
      <div
        aria-label="Early launch benefit"
        className="mx-auto mt-10 max-w-xl border-y border-[#D4AF5A]/22 py-5 text-left"
      >
        <div className="grid gap-1 sm:grid-cols-[120px_1fr] sm:items-baseline sm:gap-6">
          <span className="font-display text-sm font-bold uppercase tracking-[0.16em] text-[#D4AF5A]">
            Early Launch
          </span>
          <div>
            <h3 className="font-display text-sm font-bold uppercase tracking-[0.08em] text-[#F7F2EA]">
              Permanent Forged Mythic
            </h3>
            <p className="mt-1 text-xs leading-relaxed text-[#A99D8E]">
              Everyone who joins ArmSphere during the early launch period
              receives permanent access to the{' '}
              <strong className="font-medium text-[#D0C5B6]">
                Forged Mythic
              </strong>{' '}
              theme. No cap and no waitlist claim required.
            </p>
          </div>
        </div>
      </div>

      <p className="mt-4 text-xs text-[#A99D8E]">
        Classic Arena (Original Titanium Luxe) remains available to every member.{' '}
        <button
          type="button"
          onClick={onOpenPrivacy}
          className="underline decoration-[#D4AF5A]/50 underline-offset-4 transition-colors hover:text-[#F2CE7E]"
        >
          Privacy notice
        </button>
      </p>
    </>
  );
}

export function InvitationPanel({
  mode,
  onOpenPrivacy,
  release = RAW_RELEASE_METADATA,
}: InvitationPanelProps) {
  const [email, setEmail] = useState('');
  const [website, setWebsite] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [result, setResult] = useState<InterestSubmitResult | null>(null);
  const [interestCount, setInterestCount] = useState<InterestCountData | null>(null);
  const [countStatus, setCountStatus] = useState<'loading' | 'ready' | 'unavailable'>('loading');

  const releaseValidation = validateReleaseMetadata(release);
  const showDownloadCentre = mode === 'launched' && releaseValidation.valid;
  const releaseUnavailableFallback = mode === 'launched' && !releaseValidation.valid;
  const isComingSoon = mode === 'coming_soon' || releaseUnavailableFallback;
  const isRecorded = result?.kind === 'recorded';
  const isErrorResult = result !== null && result.kind !== 'recorded';

  useEffect(() => {
    if (showDownloadCentre || isComingSoon) {
      setInterestCount(null);
      setCountStatus('unavailable');
      return;
    }
    let cancelled = false;
    setCountStatus('loading');
    fetchInterestCount().then((value) => {
      if (cancelled) return;
      if (value === null) {
        setInterestCount(null);
        setCountStatus('unavailable');
      } else {
        setInterestCount(value);
        setCountStatus('ready');
      }
    });
    return () => {
      cancelled = true;
    };
  }, [showDownloadCentre, isComingSoon]);

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (isComingSoon || isSubmitting) return;

    const trimmed = email.trim();
    if (!trimmed || !EMAIL_PATTERN.test(trimmed)) {
      setResult({
        kind: 'validation_error',
        message: 'Please enter a valid email address.',
      });
      return;
    }

    setIsSubmitting(true);
    setResult(null);
    const outcome = await submitInterestEmail({
      email: trimmed,
      website,
    });
    setResult(outcome);
    setIsSubmitting(false);

    if (outcome.kind === 'recorded') {
      const updated = await fetchInterestCount();
      if (updated !== null) {
        setInterestCount(updated);
        setCountStatus('ready');
      }
    }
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

        {showDownloadCentre ? (
          <DownloadCentreContent
            release={releaseValidation.release}
            onOpenPrivacy={onOpenPrivacy}
          />
        ) : (
        <>
        <p className="mb-3 font-display text-[11px] font-medium uppercase tracking-[0.38em] text-[#D4AF5A]">
          Coming Soon · Android
        </p>

        <h2
          id="invitation-heading"
          tabIndex={-1}
          className="text-forged-gold font-display text-4xl font-bold uppercase tracking-[0.06em] outline-none sm:text-6xl"
        >
          ArmSphere is coming.
        </h2>

        <p className="mx-auto mt-4 max-w-lg text-base leading-relaxed text-[#D0C5B6] sm:text-lg">
          A new home for armwrestling is on its way. Be among the people looking
          forward to it.
        </p>

        <p className="mx-auto mt-6 max-w-lg text-sm leading-relaxed text-[#D0C5B6]">
          Everyone who joins ArmSphere during the early launch period receives
          permanent access to the{' '}
          <strong className="font-medium text-[#F2CE7E]">Forged Mythic</strong>{' '}
          theme.
        </p>

        <p className="mt-2 text-xs text-[#A99D8E]">
          Classic Arena remains available to everyone. Joining this list does
          not create an account or grant the theme.
        </p>

        {/* Simple one-field pre-launch interest form */}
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
              {isComingSoon
                ? 'Paused Temporarily'
                : isRecorded
                  ? 'Interest Recorded'
                  : 'Join the Interest List'}
            </span>
          </div>

          {isRecorded ? (
            <div className="space-y-3 text-center" role="status" aria-live="polite">
              <CheckCircle2
                className="mx-auto h-8 w-8 text-[#7CD4AE]"
                aria-hidden="true"
              />
              <p className="font-display text-sm font-bold uppercase tracking-[0.06em] text-[#F7F2EA]">
                You&apos;re on the ArmSphere interest list.
              </p>
              <p className="text-sm leading-relaxed text-[#D0C5B6]">
                We&apos;ll let you know when the app is ready.
              </p>
              <button
                type="button"
                onClick={() => {
                  setResult(null);
                  setEmail('');
                }}
                className="min-h-[44px] text-xs font-medium text-[#D0C5B6] underline decoration-[#D4AF5A]/45 underline-offset-4 transition-colors hover:text-[#F2CE7E]"
              >
                Use a different email
              </button>
            </div>
          ) : (
            <form
              onSubmit={handleSubmit}
              noValidate
              aria-busy={isSubmitting}
              className="space-y-3"
            >
              <label htmlFor="interest-email" className="sr-only">
                Your email address
              </label>
              <input
                id="interest-email"
                type="email"
                inputMode="email"
                autoComplete="email"
                placeholder="Your email address"
                value={email}
                disabled={isComingSoon || isSubmitting}
                onChange={(event) => {
                  setEmail(event.target.value);
                  if (result) setResult(null);
                }}
                aria-invalid={result?.kind === 'validation_error'}
                aria-describedby="interest-status-note"
                className="min-h-[48px] w-full rounded-xl border border-[#D4AF5A]/25 bg-[#090705] px-4 text-sm text-[#F7F2EA] placeholder:text-[#A99D8E]/70 transition-colors focus:border-[#F2CE7E] disabled:cursor-not-allowed disabled:opacity-60"
              />

              {/* Honeypot anti-spam field (hidden from users and assistive tech) */}
              <div
                aria-hidden="true"
                className="pointer-events-none absolute -left-[9999px] h-0 w-0 overflow-hidden"
              >
                <label htmlFor="interest-website">Leave this field empty</label>
                <input
                  id="interest-website"
                  name="website"
                  type="text"
                  tabIndex={-1}
                  autoComplete="off"
                  value={website}
                  onChange={(event) => setWebsite(event.target.value)}
                />
              </div>

              <button
                type="submit"
                disabled={isComingSoon || isSubmitting}
                className="btn-forged-gold min-h-[48px] w-full rounded-xl px-6 font-display text-xs font-bold uppercase tracking-[0.14em] transition-all disabled:cursor-not-allowed disabled:opacity-65 sm:text-sm"
              >
                {isSubmitting ? 'Saving…' : 'Notify me when ArmSphere launches'}
              </button>
            </form>
          )}

          {!isRecorded ? (
            <p
              id="interest-status-note"
              role={isErrorResult ? 'alert' : 'status'}
              aria-live="polite"
              className={`mt-4 flex items-start justify-center gap-2 text-xs leading-relaxed ${
                isErrorResult ? 'text-[#F87171]' : 'text-[#A99D8E]'
              }`}
            >
              <ShieldCheck
                className={`mt-0.5 h-3.5 w-3.5 shrink-0 ${
                  isErrorResult ? 'text-[#DC2626]' : 'text-[#D4AF5A]'
                }`}
                aria-hidden="true"
              />
              <span>
                {result?.message ??
                  (releaseUnavailableFallback
                    ? 'Android release coming soon. No official APK is published yet.'
                    : isComingSoon
                      ? 'Interest submissions are temporarily paused. Please check back soon.'
                      : "No account creation. No password. We'll use your email for the launch availability announcement you requested.")}
              </span>
            </p>
          ) : null}

          <p className="mt-3 text-[11px] text-[#A99D8E]">
            <button
              type="button"
              onClick={onOpenPrivacy}
              className="underline decoration-[#D4AF5A]/50 underline-offset-4 transition-colors hover:text-[#F2CE7E]"
            >
              Privacy notice
            </button>
          </p>
        </div>

        {/* Privacy-preserving approximate interest counter — hidden gracefully if unavailable */}
        {countStatus === 'ready' && interestCount !== null ? (
          <div
            className="mx-auto mt-8 max-w-sm border-t border-[#D4AF5A]/15 pt-6 text-center"
            data-testid="interest-counter"
            aria-live="polite"
          >
            <p className="font-display text-[11px] font-medium uppercase tracking-[0.26em] text-[#D4AF5A]">
              Interest so far
            </p>
            <p className="mt-1.5 font-display text-3xl font-bold tabular-nums text-[#F7F2EA] sm:text-4xl">
              {interestCount.count >= interestCount.threshold
                ? `${interestCount.count.toLocaleString('en-US')}+`
                : `< ${interestCount.threshold}`}
            </p>
            <p className="mt-1 text-xs text-[#A99D8E]">
              {interestCount.count >= interestCount.threshold
                ? 'expressions of interest'
                : 'expressions of interest so far'}
            </p>
          </div>
        ) : null}
        </>
        )}
      </div>
    </section>
  );
}
