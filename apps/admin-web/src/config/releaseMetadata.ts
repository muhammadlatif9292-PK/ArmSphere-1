import rawReleaseMetadata from '@/config/release.json';

export const OFFICIAL_GITHUB_REPO = 'muhammadlatif9292-PK/ArmSphere-1';
export const OFFICIAL_RELEASE_CHANNEL = 'production' as const;

const SEMVER_TAG_PATTERN = /^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
const SEMVER_VERSION_PATTERN = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
const SHA256_HEX_PATTERN = /^[0-9a-fA-F]{64}$/;
const STRICT_ISO_UTC_PATTERN =
  /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,3}))?Z$/;

export interface UnavailableReleaseMetadata {
  available: false;
  channel: typeof OFFICIAL_RELEASE_CHANNEL;
}

export interface ProductionReleaseMetadata {
  available: true;
  channel: typeof OFFICIAL_RELEASE_CHANNEL;
  tag: string;
  versionName: string;
  versionCode: number;
  publishedAtUtc: string;
  fileSizeBytes: number;
  downloadUrl: string;
  checksumUrl: string;
  sha256: string;
  releaseNotes: string;
  minAndroidApi: number;
}

export type ReleaseMetadataFile =
  | UnavailableReleaseMetadata
  | ProductionReleaseMetadata;

export type ValidatedReleaseMetadata = Omit<
  ProductionReleaseMetadata,
  'sha256' | 'releaseNotes'
> & {
  sha256: string;
  releaseNotes: string;
  apkFilename: string;
  checksumFilename: string;
};

export type ReleaseValidationResult =
  | { valid: true; release: ValidatedReleaseMetadata }
  | { valid: false; reason: string };

const ANDROID_API_VERSION_MAP: Readonly<Record<number, string>> = {
  21: '5.0',
  22: '5.1',
  23: '6.0',
  24: '7.0',
  25: '7.1',
  26: '8.0',
  27: '8.1',
  28: '9',
  29: '10',
  30: '11',
  31: '12',
  32: '12L',
  33: '13',
  34: '14',
  35: '15',
  36: '16',
};

function isStrictIsoUtcDate(value: string): boolean {
  const match = STRICT_ISO_UTC_PATTERN.exec(value);
  if (!match) return false;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const hour = Number(match[4]);
  const minute = Number(match[5]);
  const second = Number(match[6]);
  const ms = Number((match[7] ?? '0').padEnd(3, '0'));

  const parsed = new Date(Date.UTC(year, month - 1, day, hour, minute, second, ms));
  if (!Number.isFinite(parsed.getTime())) return false;

  // Reject impossible calendar dates (e.g. 2026-02-31) that JS silently rolls over.
  return (
    parsed.getUTCFullYear() === year &&
    parsed.getUTCMonth() === month - 1 &&
    parsed.getUTCDate() === day &&
    parsed.getUTCHours() === hour &&
    parsed.getUTCMinutes() === minute &&
    parsed.getUTCSeconds() === second
  );
}

function parseExactGitHubReleaseAssetUrl(raw: string, expectedPath: string): URL | null {
  let parsed: URL;
  try {
    parsed = new URL(raw);
  } catch {
    return null;
  }

  if (parsed.protocol !== 'https:') return null;
  if (parsed.hostname !== 'github.com') return null;
  if (parsed.username !== '' || parsed.password !== '') return null;
  if (parsed.port !== '') return null;
  if (parsed.search !== '' || parsed.hash !== '') return null;
  if (parsed.pathname !== expectedPath) return null;

  return parsed;
}

/**
 * Strictly validates static production release metadata before any Download CTA
 * can render. Fails closed on missing, unavailable, mismatched, or untrusted fields.
 */
export function validateReleaseMetadata(input: unknown): ReleaseValidationResult {
  if (!input || typeof input !== 'object' || Array.isArray(input)) {
    return { valid: false, reason: 'Release metadata is missing or malformed.' };
  }

  const record = input as Record<string, unknown>;
  if (record.available !== true) {
    return { valid: false, reason: 'No official release is currently marked available.' };
  }

  if (record.channel !== OFFICIAL_RELEASE_CHANNEL) {
    return { valid: false, reason: 'Release channel must be production.' };
  }

  const tag = typeof record.tag === 'string' ? record.tag.trim() : '';
  const versionName =
    typeof record.versionName === 'string' ? record.versionName.trim() : '';

  if (!SEMVER_TAG_PATTERN.test(tag)) {
    return { valid: false, reason: 'Release tag must match vX.Y.Z format.' };
  }
  if (!SEMVER_VERSION_PATTERN.test(versionName)) {
    return { valid: false, reason: 'Version name must match X.Y.Z format.' };
  }
  if (tag !== `v${versionName}`) {
    return { valid: false, reason: 'Release tag and versionName do not match.' };
  }

  const versionCode = record.versionCode;
  if (
    typeof versionCode !== 'number' ||
    !Number.isInteger(versionCode) ||
    versionCode < 1
  ) {
    return { valid: false, reason: 'versionCode must be a positive integer.' };
  }

  const fileSizeBytes = record.fileSizeBytes;
  if (
    typeof fileSizeBytes !== 'number' ||
    !Number.isInteger(fileSizeBytes) ||
    fileSizeBytes < 1
  ) {
    return { valid: false, reason: 'fileSizeBytes must be a positive integer.' };
  }

  const minAndroidApi = record.minAndroidApi;
  if (
    typeof minAndroidApi !== 'number' ||
    !Number.isInteger(minAndroidApi) ||
    minAndroidApi < 21
  ) {
    return { valid: false, reason: 'minAndroidApi must be an integer >= 21.' };
  }

  const publishedAtUtc =
    typeof record.publishedAtUtc === 'string' ? record.publishedAtUtc.trim() : '';
  if (!isStrictIsoUtcDate(publishedAtUtc)) {
    return {
      valid: false,
      reason: 'publishedAtUtc must be a valid ISO-8601 UTC timestamp.',
    };
  }

  const rawSha256 = typeof record.sha256 === 'string' ? record.sha256.trim() : '';
  if (!SHA256_HEX_PATTERN.test(rawSha256)) {
    return {
      valid: false,
      reason: 'sha256 must contain exactly 64 hexadecimal characters.',
    };
  }

  const apkFilename = `armsphere-${tag}.apk`;
  const checksumFilename = `${apkFilename}.sha256`;
  const expectedApkPath = `/${OFFICIAL_GITHUB_REPO}/releases/download/${tag}/${apkFilename}`;
  const expectedChecksumPath = `/${OFFICIAL_GITHUB_REPO}/releases/download/${tag}/${checksumFilename}`;

  const downloadUrlRaw =
    typeof record.downloadUrl === 'string' ? record.downloadUrl.trim() : '';
  const checksumUrlRaw =
    typeof record.checksumUrl === 'string' ? record.checksumUrl.trim() : '';

  const downloadUrl = parseExactGitHubReleaseAssetUrl(downloadUrlRaw, expectedApkPath);
  if (!downloadUrl) {
    return {
      valid: false,
      reason:
        'downloadUrl must point via HTTPS to the exact official GitHub Release APK asset.',
    };
  }

  const checksumUrl = parseExactGitHubReleaseAssetUrl(
    checksumUrlRaw,
    expectedChecksumPath
  );
  if (!checksumUrl) {
    return {
      valid: false,
      reason:
        'checksumUrl must point via HTTPS to the matching official GitHub Release .sha256 asset.',
    };
  }

  const releaseNotes =
    typeof record.releaseNotes === 'string' ? record.releaseNotes.trim() : '';
  if (!releaseNotes) {
    return { valid: false, reason: 'releaseNotes must be a non-empty string.' };
  }

  return {
    valid: true,
    release: {
      available: true,
      channel: OFFICIAL_RELEASE_CHANNEL,
      tag,
      versionName,
      versionCode,
      publishedAtUtc,
      fileSizeBytes,
      downloadUrl: downloadUrl.toString(),
      checksumUrl: checksumUrl.toString(),
      sha256: rawSha256.toLowerCase(),
      releaseNotes,
      minAndroidApi,
      apkFilename,
      checksumFilename,
    },
  };
}

export function formatFileSize(bytes: number): string {
  const mb = bytes / (1024 * 1024);
  if (mb >= 1) {
    return `${mb.toFixed(1)} MB`;
  }
  const kb = bytes / 1024;
  return `${Math.max(1, Math.round(kb))} KB`;
}

export function formatReleaseDateUtc(isoUtc: string): string {
  const date = new Date(isoUtc);
  if (!Number.isFinite(date.getTime())) return isoUtc;
  return new Intl.DateTimeFormat('en-GB', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    timeZone: 'UTC',
  }).format(date) + ' (UTC)';
}

export function formatMinAndroidVersion(apiLevel: number): string {
  const version = ANDROID_API_VERSION_MAP[apiLevel];
  return version ? `Android ${version} (API ${apiLevel})` : `Android API ${apiLevel}`;
}

export const RAW_RELEASE_METADATA: unknown = rawReleaseMetadata;
export const APPROVED_RELEASE_VALIDATION: ReleaseValidationResult =
  validateReleaseMetadata(rawReleaseMetadata);
