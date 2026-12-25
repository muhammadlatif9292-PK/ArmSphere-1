import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import App from '@/App';
import { InvitationPanel } from '@/components/InvitationPanel';
import {
  APPROVED_RELEASE_VALIDATION,
  RAW_RELEASE_METADATA,
  validateReleaseMetadata,
  type ProductionReleaseMetadata,
} from '@/config/releaseMetadata';
import { CURRENT_LAUNCH_MODE, resolveLaunchHubMode } from '@/config/launchHub';

const VALID_SHA256 =
  '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

function makeValidRelease(
  overrides: Partial<ProductionReleaseMetadata> = {}
): ProductionReleaseMetadata {
  return {
    available: true,
    channel: 'production',
    tag: 'v1.0.0',
    versionName: '1.0.0',
    versionCode: 2,
    publishedAtUtc: '2026-12-25T12:00:00Z',
    fileSizeBytes: 102_797_419,
    downloadUrl:
      'https://github.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.0.apk',
    checksumUrl:
      'https://github.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.0.apk.sha256',
    sha256: VALID_SHA256,
    releaseNotes: 'Initial public Android release.\nVerified production build.',
    minAndroidApi: 23,
    ...overrides,
  };
}

function mockReducedMotion(matches: boolean) {
  Object.defineProperty(window, 'matchMedia', {
    writable: true,
    value: vi.fn().mockImplementation((query: string) => ({
      matches: query.includes('prefers-reduced-motion') ? matches : false,
      media: query,
      onchange: null,
      addListener: vi.fn(),
      removeListener: vi.fn(),
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      dispatchEvent: vi.fn(),
    })),
  });
}

describe('Phase D1.1 — Static Release Metadata Validation', () => {
  it('keeps live release.json either strictly unavailable or fully valid production metadata', () => {
    const raw = RAW_RELEASE_METADATA as Record<string, unknown>;
    if (raw.available === true) {
      expect(APPROVED_RELEASE_VALIDATION.valid).toBe(true);
      expect(CURRENT_LAUNCH_MODE).toBe('launched');
    } else {
      expect(RAW_RELEASE_METADATA).toEqual({
        available: false,
        channel: 'production',
      });
      expect(APPROVED_RELEASE_VALIDATION.valid).toBe(false);
      expect(CURRENT_LAUNCH_MODE).toBe('coming_soon');
    }
  });

  it('rejects missing, null, non-object, and unavailable metadata', () => {
    expect(validateReleaseMetadata(undefined).valid).toBe(false);
    expect(validateReleaseMetadata(null).valid).toBe(false);
    expect(validateReleaseMetadata('invalid').valid).toBe(false);
    expect(validateReleaseMetadata([]).valid).toBe(false);
    expect(
      validateReleaseMetadata({ available: false, channel: 'production' }).valid
    ).toBe(false);
  });

  it('accepts valid official production release metadata and normalizes checksum case', () => {
    const result = validateReleaseMetadata(
      makeValidRelease({ sha256: VALID_SHA256.toUpperCase() })
    );
    expect(result.valid).toBe(true);
    if (result.valid) {
      expect(result.release.sha256).toBe(VALID_SHA256);
      expect(result.release.apkFilename).toBe('armsphere-v1.0.0.apk');
      expect(result.release.checksumFilename).toBe('armsphere-v1.0.0.apk.sha256');
    }
  });

  it('rejects wrong GitHub host, subdomain spoofing, query params, and userinfo', () => {
    expect(
      validateReleaseMetadata(
        makeValidRelease({
          downloadUrl:
            'https://evil.github.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.0.apk',
        })
      ).valid
    ).toBe(false);
    expect(
      validateReleaseMetadata(
        makeValidRelease({
          downloadUrl:
            'https://example.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.0.apk',
        })
      ).valid
    ).toBe(false);
    expect(
      validateReleaseMetadata(
        makeValidRelease({
          downloadUrl:
            'https://user:pass@github.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.0.apk',
        })
      ).valid
    ).toBe(false);
    expect(
      validateReleaseMetadata(
        makeValidRelease({
          downloadUrl:
            'https://github.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.0.apk?token=123',
        })
      ).valid
    ).toBe(false);
  });

  it('rejects wrong repository and non-HTTPS URLs', () => {
    expect(
      validateReleaseMetadata(
        makeValidRelease({
          downloadUrl:
            'https://github.com/other-owner/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.0.apk',
        })
      ).valid
    ).toBe(false);
    expect(
      validateReleaseMetadata(
        makeValidRelease({
          downloadUrl:
            'http://github.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.0.apk',
        })
      ).valid
    ).toBe(false);
  });

  it('rejects mismatched tag, versionName, and APK filename version', () => {
    expect(
      validateReleaseMetadata(makeValidRelease({ tag: 'v1.0.1' })).valid
    ).toBe(false);
    expect(
      validateReleaseMetadata(
        makeValidRelease({
          downloadUrl:
            'https://github.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.0/armsphere-v1.0.1.apk',
        })
      ).valid
    ).toBe(false);
    expect(
      validateReleaseMetadata(
        makeValidRelease({
          checksumUrl:
            'https://github.com/muhammadlatif9292-PK/ArmSphere-1/releases/download/v1.0.1/armsphere-v1.0.1.apk.sha256',
        })
      ).valid
    ).toBe(false);
  });

  it('rejects malformed checksum, invalid file size, versionCode, and impossible dates', () => {
    expect(validateReleaseMetadata(makeValidRelease({ sha256: 'abc123' })).valid).toBe(false);
    expect(
      validateReleaseMetadata(makeValidRelease({ sha256: 'z'.repeat(64) })).valid
    ).toBe(false);
    expect(validateReleaseMetadata(makeValidRelease({ fileSizeBytes: 0 })).valid).toBe(false);
    expect(validateReleaseMetadata(makeValidRelease({ fileSizeBytes: -10 })).valid).toBe(false);
    expect(validateReleaseMetadata(makeValidRelease({ fileSizeBytes: 12.5 })).valid).toBe(false);
    expect(validateReleaseMetadata(makeValidRelease({ versionCode: 0 })).valid).toBe(false);
    expect(validateReleaseMetadata(makeValidRelease({ versionCode: 1.5 })).valid).toBe(false);
    expect(
      validateReleaseMetadata(makeValidRelease({ publishedAtUtc: 'not-a-date' })).valid
    ).toBe(false);
    expect(
      validateReleaseMetadata(
        makeValidRelease({ publishedAtUtc: '2026-02-31T00:00:00Z' })
      ).valid
    ).toBe(false);
  });

  it('never enables launched mode when release validation fails', () => {
    expect(
      resolveLaunchHubMode('coming_soon', { valid: false, reason: 'unavailable' })
    ).toBe('coming_soon');
    expect(
      resolveLaunchHubMode('open', { valid: false, reason: 'unavailable' })
    ).toBe('open');
    const valid = validateReleaseMetadata(makeValidRelease());
    expect(resolveLaunchHubMode('coming_soon', valid)).toBe('launched');
  });
});

describe('Phase D1.1 — Download Centre UI & Routing', () => {
  beforeEach(() => {
    vi.restoreAllMocks();
    window.history.replaceState({}, '', '/');
    mockReducedMotion(false);
  });

  afterEach(() => {
    cleanup();
  });

  it('hides all APK download links when launched mode receives invalid or unavailable metadata', () => {
    render(
      <InvitationPanel
        mode="launched"
        onOpenPrivacy={vi.fn()}
        release={makeValidRelease({ sha256: 'not-a-real-sha256' })}
      />
    );

    expect(
      screen.queryByRole('link', { name: /download armsphere for android/i })
    ).toBeNull();
    expect(screen.getByText(/android release coming soon/i)).toBeTruthy();
    expect(screen.queryByTestId('download-centre')).toBeNull();
  });

  it('renders Download Centre with verified details, plain-text notes, guidance, and copyable SHA-256', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: { writeText },
    });

    const release = makeValidRelease({
      releaseNotes: 'First release <script>alert(1)</script>',
    });
    render(
      <InvitationPanel mode="launched" onOpenPrivacy={vi.fn()} release={release} />
    );

    expect(screen.getByRole('heading', { name: /the arena is open\./i })).toBeTruthy();
    const downloadLink = screen.getByRole('link', {
      name: /download armsphere for android/i,
    }) as HTMLAnchorElement;
    expect(downloadLink.getAttribute('href')).toBe(release.downloadUrl);
    expect(downloadLink.getAttribute('rel')).toContain('noopener');

    // Release metadata rendered cleanly & releaseNotes escaped as text
    expect(screen.getByText(/v1\.0\.0 \(1\.0\.0, build 2\)/i)).toBeTruthy();
    expect(screen.getByText(/25 Dec 2026 \(UTC\)/i)).toBeTruthy();
    expect(screen.getAllByText(/98\.0 MB/i).length).toBeGreaterThanOrEqual(1);
    expect(screen.getAllByText(/Android 6\.0 \(API 23\)/i).length).toBeGreaterThanOrEqual(1);
    expect(screen.getByText(/<script>alert\(1\)<\/script>/)).toBeTruthy();

    // Verification & installation guidance
    expect(screen.getByText(/Get-FileHash -Algorithm SHA256/i)).toBeTruthy();
    expect(screen.getByText(/sha256sum armsphere-v1\.0\.0\.apk/i)).toBeTruthy();
    expect(screen.getAllByText(/Install unknown apps/i).length).toBeGreaterThanOrEqual(1);
    expect(screen.getByText(/Google Play Protect/i)).toBeTruthy();

    // Simplified Early Launch reward rule intact, zero Founder 50, no web login
    expect(screen.getAllByText(/early launch/i).length).toBeGreaterThanOrEqual(1);
    expect(screen.getByText(/permanent forged mythic/i)).toBeTruthy();
    expect(screen.queryByText(/001 — 050/i)).toBeNull();
    expect(screen.queryByRole('button', { name: /sign in|log in/i })).toBeNull();

    // Copy Checksum button writes exact SHA-256
    expect(screen.getByTestId('release-sha256').textContent).toBe(VALID_SHA256);
    fireEvent.click(screen.getByRole('button', { name: /copy checksum/i }));
    await waitFor(() => {
      expect(writeText).toHaveBeenCalledWith(VALID_SHA256);
      expect(screen.getByText(/checksum copied to clipboard/i)).toBeTruthy();
    });
  });

  it('supports direct /download entry scrolling & focusing #invitation-heading without breaking /privacy', () => {
    mockReducedMotion(true);
    const scrollSpy = vi.spyOn(Element.prototype, 'scrollIntoView');
    window.history.replaceState({}, '', '/download');

    render(<App />);

    expect(scrollSpy).toHaveBeenCalledWith({ behavior: 'auto', block: 'start' });
    expect(document.activeElement?.id).toBe('invitation-heading');
    expect(screen.queryByRole('dialog')).toBeNull();
    if (APPROVED_RELEASE_VALIDATION.valid) {
      expect(
        screen.getByRole('link', { name: /download armsphere for android/i })
      ).toBeTruthy();
    } else {
      expect(
        screen.queryByRole('link', { name: /download armsphere for android/i })
      ).toBeNull();
    }
    scrollSpy.mockRestore();
  });
});
