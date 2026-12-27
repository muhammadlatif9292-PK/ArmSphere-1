import crypto from "crypto";
import { b2Client } from "../config/b2.js";
import {
  PutObjectCommand,
  GetObjectCommand,
  DeleteObjectCommand,
  HeadObjectCommand,
  ListObjectVersionsCommand,
  CopyObjectCommand,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { createPresignedPost } from "@aws-sdk/s3-presigned-post";
import env from "../config/env.js";
import { BadRequestError, CustomError, logger } from "@armsphere/core";

/**
 * In-memory tracker populated ONLY in test runs (NODE_ENV=test / VITEST) so
 * automated suites can verify that sensitive CNIC/selfie objects were genuinely
 * purged from object storage upon final Admin review decisions.
 */
export const testStorageTracker = {
  uploadedObjects: new Map<string, { bucketName: string; fileKey: string; mimeType: string; size: number; sha256Hash: string }>(),
  deletedObjects: [] as Array<{ bucketName: string; fileKey: string; versionId?: string; deletedAt: Date }>,
  failDeleteKeys: new Set<string>(),
  reset() {
    this.uploadedObjects.clear();
    this.deletedObjects.length = 0;
    this.failDeleteKeys.clear();
  },
};

export function matchesImageMagicBytes(buffer: Buffer, mimeType: string): boolean {
  const lower = mimeType.trim().toLowerCase();
  if (lower === "image/jpeg" || lower === "image/jpg") {
    return buffer.length >= 3 && buffer[0] === 0xff && buffer[1] === 0xd8 && buffer[2] === 0xff;
  }
  if (lower === "image/png") {
    return (
      buffer.length >= 8 &&
      buffer[0] === 0x89 &&
      buffer[1] === 0x50 &&
      buffer[2] === 0x4e &&
      buffer[3] === 0x47 &&
      buffer[4] === 0x0d &&
      buffer[5] === 0x0a &&
      buffer[6] === 0x1a &&
      buffer[7] === 0x0a
    );
  }
  if (lower === "image/webp") {
    return (
      buffer.length >= 12 &&
      buffer.toString("ascii", 0, 4) === "RIFF" &&
      buffer.toString("ascii", 8, 12) === "WEBP"
    );
  }
  return false;
}

function safeExtensionForMime(mimeType: string, fallbackFileName: string): string {
  const lower = mimeType.trim().toLowerCase();
  if (lower === "image/jpeg" || lower === "image/jpg") return "jpg";
  if (lower === "image/png") return "png";
  if (lower === "image/webp") return "webp";
  if (lower === "application/pdf") return "pdf";
  const rawExt = (fallbackFileName.split(".").pop() || "bin").toLowerCase().replace(/[^a-z0-9]/g, "");
  return rawExt || "bin";
}

export function stripExif(buffer: Buffer): Buffer {
  // Safe, spec-compliant JPEG EXIF stripper.
  // Stops parsing markers at Start Of Scan (SOS, 0xFF 0xDA) and copies the
  // compressed entropy-coded image stream verbatim so scan bytes containing
  // 0xFF are never misinterpreted as segment headers.
  if (buffer.length < 4 || buffer[0] !== 0xFF || buffer[1] !== 0xD8) {
    return buffer;
  }

  const chunks: Buffer[] = [buffer.subarray(0, 2)];
  let i = 2;

  while (i < buffer.length) {
    // Non-marker byte before SOS: preserve safely and advance.
    if (buffer[i] !== 0xFF) {
      chunks.push(buffer.subarray(i));
      break;
    }

    // Consume fill 0xFF bytes (JPEG spec allows repeated 0xFF prefix bytes).
    const ffStart = i;
    while (i < buffer.length && buffer[i] === 0xFF) {
      i++;
    }
    if (i >= buffer.length) {
      chunks.push(buffer.subarray(ffStart));
      break;
    }

    const marker = buffer[i];
    i++;

    // Byte-stuffed literal 0xFF (0xFF 0x00) — no length field.
    if (marker === 0x00) {
      chunks.push(Buffer.from([0xFF, 0x00]));
      continue;
    }

    // End Of Image (EOI).
    if (marker === 0xD9) {
      chunks.push(Buffer.from([0xFF, 0xD9]));
      break;
    }

    // Standalone markers without payload length: TEM (0x01) and RST0-RST7 (0xD0-0xD7).
    if (marker === 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      chunks.push(Buffer.from([0xFF, marker]));
      continue;
    }

    // Start Of Scan (SOS, 0xDA): copy SOS + entire compressed image stream + EOI verbatim.
    if (marker === 0xDA) {
      chunks.push(buffer.subarray(ffStart));
      break;
    }

    // Remaining markers carry a 2-byte big-endian length (inclusive of the 2 length bytes).
    if (i + 2 > buffer.length) {
      chunks.push(buffer.subarray(ffStart));
      break;
    }
    const length = buffer.readUInt16BE(i);
    if (length < 2 || i + length > buffer.length) {
      // Malformed segment length: copy remainder untouched rather than corrupting the image.
      chunks.push(buffer.subarray(ffStart));
      break;
    }

    const segmentEnd = i + length;
    // Strip APP1 (0xE1), which carries EXIF / XMP camera and GPS metadata.
    if (marker === 0xE1) {
      i = segmentEnd;
      continue;
    }

    chunks.push(buffer.subarray(ffStart, segmentEnd));
    i = segmentEnd;
  }

  return Buffer.concat(chunks);
}

export function stripPngMetadata(buffer: Buffer): Buffer {
  // Safe PNG metadata stripper for tEXt, zTXt, iTXt, and eXIf chunks
  if (buffer.length < 8) {
    return buffer;
  }
  
  const pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  for (let i = 0; i < 8; i++) {
    if (buffer[i] !== pngSignature[i]) {
      return buffer;
    }
  }

  const result: number[] = [...pngSignature];
  let i = 8;
  
  while (i < buffer.length) {
    if (i + 8 > buffer.length) {
      break;
    }
    
    const length = buffer.readUInt32BE(i);
    const chunkType = buffer.toString("ascii", i + 4, i + 8);

    if (i + 12 + length > buffer.length) {
      break;
    }

    const typeLower = chunkType.toLowerCase();
    // Strip metadata chunks: tEXt, zTXt, iTXt, eXIf (and case-insensitive exif for safety)
    if (
      chunkType === "tEXt" ||
      chunkType === "zTXt" ||
      chunkType === "iTXt" ||
      chunkType === "eXIf" ||
      typeLower === "exif"
    ) {
      // Skip this chunk: 4 bytes length + 4 bytes type + length bytes data + 4 bytes CRC
      i += 12 + length;
      continue;
    }

    // Copy the chunk
    for (let j = 0; j < 12 + length; j++) {
      result.push(buffer[i + j]);
    }
    i += 12 + length;
  }

  return Buffer.from(result);
}

export interface StorageProvider {
  putObject(
    bucketName: string,
    fileKey: string,
    buffer: Buffer,
    contentType: string,
    sha256Hash: string
  ): Promise<void>;

  generatePresignedUploadUrl(
    bucketName: string,
    fileKey: string,
    expirySeconds: number
  ): Promise<string>;

  generatePresignedDownloadUrl(
    bucketName: string,
    fileKey: string,
    expirySeconds: number,
    downloadFilename?: string
  ): Promise<string>;

  generatePresignedPostPolicy(
    bucketName: string,
    fileKey: string,
    expirySeconds: number,
    maxSizeBytes: number,
    mimeType: string
  ): Promise<{ postURL: string; formData: Record<string, string> }>;

  generatePresignedPutUrl(
    bucketName: string,
    fileKey: string,
    expirySeconds: number,
    mimeType: string,
    contentLength?: number
  ): Promise<string>;

  headObject(
    bucketName: string,
    fileKey: string
  ): Promise<{ exists: boolean; contentLength: number | null; contentType: string | null }>;

  copyObject(
    bucketName: string,
    sourceKey: string,
    destinationKey: string
  ): Promise<void>;

  deleteObject(bucketName: string, fileKey: string): Promise<void>;

  deleteObjectAllVersions(
    bucketName: string,
    fileKey: string
  ): Promise<{ deletedCount: number }>;
}

export class B2Provider implements StorageProvider {
  async putObject(
    bucketName: string,
    fileKey: string,
    buffer: Buffer,
    contentType: string,
    sha256Hash: string
  ): Promise<void> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      testStorageTracker.uploadedObjects.set(`${bucketName}/${fileKey}`, {
        bucketName,
        fileKey,
        mimeType: contentType,
        size: buffer.length,
        sha256Hash,
      });
      return;
    }
    const command = new PutObjectCommand({
      Bucket: bucketName,
      Key: fileKey,
      Body: buffer,
      ContentType: contentType,
      ServerSideEncryption: "AES256",
      Metadata: {
        sha256: sha256Hash,
      },
    });
    await b2Client.send(command);
  }

  async deleteObject(bucketName: string, fileKey: string): Promise<void> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      testStorageTracker.uploadedObjects.delete(`${bucketName}/${fileKey}`);
      testStorageTracker.deletedObjects.push({
        bucketName,
        fileKey,
        deletedAt: new Date(),
      });
      return;
    }
    const command = new DeleteObjectCommand({
      Bucket: bucketName,
      Key: fileKey,
    });
    await b2Client.send(command);
  }

  async generatePresignedUploadUrl(
    bucketName: string,
    fileKey: string,
    expirySeconds: number
  ): Promise<string> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      return "http://localhost:9000/mock-presigned-put-url";
    }
    const command = new PutObjectCommand({
      Bucket: bucketName,
      Key: fileKey,
    });
    return await getSignedUrl(b2Client, command, { expiresIn: expirySeconds });
  }

  async generatePresignedDownloadUrl(
    bucketName: string,
    fileKey: string,
    expirySeconds: number,
    downloadFilename?: string
  ): Promise<string> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      const qs = downloadFilename ? `?filename=${encodeURIComponent(downloadFilename)}` : "";
      return `http://localhost:9000/mock-download-url/${bucketName}/${fileKey}${qs}`;
    }
    const safeFilename = downloadFilename
      ? downloadFilename.replace(/[^a-zA-Z0-9._-]/g, "_")
      : undefined;
    const command = new GetObjectCommand({
      Bucket: bucketName,
      Key: fileKey,
      ...(safeFilename
        ? { ResponseContentDisposition: `attachment; filename="${safeFilename}"` }
        : {}),
    });
    return await getSignedUrl(b2Client, command, { expiresIn: expirySeconds });
  }

  async generatePresignedPutUrl(
    bucketName: string,
    fileKey: string,
    expirySeconds: number,
    mimeType: string,
    contentLength?: number
  ): Promise<string> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      return `http://localhost:9000/mock-presigned-put/${bucketName}/${fileKey}`;
    }
    const command = new PutObjectCommand({
      Bucket: bucketName,
      Key: fileKey,
      ContentType: mimeType,
      ...(contentLength && contentLength > 0 ? { ContentLength: contentLength } : {}),
    });
    return await getSignedUrl(b2Client, command, { expiresIn: expirySeconds });
  }

  async headObject(
    bucketName: string,
    fileKey: string
  ): Promise<{ exists: boolean; contentLength: number | null; contentType: string | null }> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      const obj = testStorageTracker.uploadedObjects.get(`${bucketName}/${fileKey}`);
      if (!obj) return { exists: false, contentLength: null, contentType: null };
      return { exists: true, contentLength: obj.size, contentType: obj.mimeType };
    }
    try {
      const res = await b2Client.send(
        new HeadObjectCommand({ Bucket: bucketName, Key: fileKey })
      );
      return {
        exists: true,
        contentLength: typeof res.ContentLength === "number" ? res.ContentLength : null,
        contentType: res.ContentType ?? null,
      };
    } catch (err: any) {
      const code = err?.$metadata?.httpStatusCode;
      if (code === 404 || err?.name === "NotFound" || err?.name === "NoSuchKey") {
        return { exists: false, contentLength: null, contentType: null };
      }
      throw err;
    }
  }

  async copyObject(
    bucketName: string,
    sourceKey: string,
    destinationKey: string
  ): Promise<void> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      const existing = testStorageTracker.uploadedObjects.get(`${bucketName}/${sourceKey}`);
      if (!existing) {
        throw new Error(`Mock source object missing: ${sourceKey}`);
      }
      testStorageTracker.uploadedObjects.set(`${bucketName}/${destinationKey}`, {
        ...existing,
        fileKey: destinationKey,
      });
      return;
    }
    const copySource = `${bucketName}/${sourceKey.split("/").map(encodeURIComponent).join("/")}`;
    await b2Client.send(
      new CopyObjectCommand({
        Bucket: bucketName,
        CopySource: copySource,
        Key: destinationKey,
      })
    );
  }

  async deleteObjectAllVersions(
    bucketName: string,
    fileKey: string
  ): Promise<{ deletedCount: number }> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      if (testStorageTracker.failDeleteKeys.has(fileKey)) {
        throw new Error(`Simulated B2 delete failure for ${fileKey}`);
      }
      testStorageTracker.uploadedObjects.delete(`${bucketName}/${fileKey}`);
      testStorageTracker.deletedObjects.push({
        bucketName,
        fileKey,
        versionId: "mock-version-1",
        deletedAt: new Date(),
      });
      return { deletedCount: 1 };
    }

    // Backblaze B2 S3 DeleteObject without VersionId only adds a delete marker.
    // Enumerate exact key versions + delete markers and permanently delete each.
    let keyMarker: string | undefined;
    let versionIdMarker: string | undefined;
    let deletedCount = 0;

    do {
      const listRes = await b2Client.send(
        new ListObjectVersionsCommand({
          Bucket: bucketName,
          Prefix: fileKey,
          ...(keyMarker ? { KeyMarker: keyMarker } : {}),
          ...(versionIdMarker ? { VersionIdMarker: versionIdMarker } : {}),
        })
      );

      const targets: Array<{ versionId?: string }> = [];
      for (const v of listRes.Versions ?? []) {
        if (v.Key === fileKey) targets.push({ versionId: v.VersionId });
      }
      for (const m of listRes.DeleteMarkers ?? []) {
        if (m.Key === fileKey) targets.push({ versionId: m.VersionId });
      }

      for (const t of targets) {
        await b2Client.send(
          new DeleteObjectCommand({
            Bucket: bucketName,
            Key: fileKey,
            ...(t.versionId ? { VersionId: t.versionId } : {}),
          })
        );
        deletedCount += 1;
      }

      keyMarker = listRes.IsTruncated ? listRes.NextKeyMarker : undefined;
      versionIdMarker = listRes.IsTruncated ? listRes.NextVersionIdMarker : undefined;
    } while (keyMarker);

    // If bucket versioning is disabled or no versions were returned, still perform a plain delete.
    if (deletedCount === 0) {
      await b2Client.send(
        new DeleteObjectCommand({
          Bucket: bucketName,
          Key: fileKey,
        })
      );
      deletedCount = 1;
    }

    return { deletedCount };
  }

  async generatePresignedPostPolicy(
    bucketName: string,
    fileKey: string,
    expirySeconds: number,
    maxSizeBytes: number,
    mimeType: string
  ): Promise<{ postURL: string; formData: Record<string, string> }> {
    if (env.NODE_ENV === "test" || process.env.VITEST === "true") {
      return {
        postURL: "http://localhost:9000/mock-presigned-post-url",
        formData: {
          key: fileKey,
          bucket: bucketName,
          "Content-Type": mimeType,
          policy: "mock-b2-policy-base64",
          "x-amz-signature": "mock-signature",
          conditions: JSON.stringify([
            ["content-length-range", 0, maxSizeBytes],
            ["eq", "$Content-Type", mimeType],
          ]),
        },
      };
    }

    const { url, fields } = await createPresignedPost(b2Client, {
      Bucket: bucketName,
      Key: fileKey,
      Conditions: [
        ["content-length-range", 0, maxSizeBytes],
        ["eq", "$Content-Type", mimeType],
      ],
      Expires: expirySeconds,
      Fields: {
        "Content-Type": mimeType,
      },
    });

    return {
      postURL: url,
      formData: fields,
    };
  }
}

export class StorageService {
  /**
   * Allowed file types and sizing rules (Strictly AVATAR and DOCUMENT only. Video is URL-reference only).
   */
  private static readonly RULES: Record<"AVATAR" | "DOCUMENT", { maxSize: number; allowedMime: string[]; bucket: string }> = {
    AVATAR: {
      maxSize: 2 * 1024 * 1024, // 2MB
      allowedMime: ["image/jpeg", "image/jpg", "image/png", "image/webp"],
      get bucket() {
        return env.B2_BUCKET_ATHLETE_AVATARS;
      },
    },
    DOCUMENT: {
      maxSize: 10 * 1024 * 1024, // 10MB
      allowedMime: ["image/jpeg", "image/jpg", "image/png", "application/pdf"],
      get bucket() {
        return env.B2_BUCKET_COMPLIANCE_DOCS;
      },
    },
  };

  /**
   * Resolves active storage provider based on environment setting
   */
  private static getProvider(): StorageProvider {
    return new B2Provider();
  }

  /**
   * Process direct file uploads: Strips JPEG EXIF/PNG metadata, computes SHA-256 integrity hash, validates MIME and size limits
   */
  static async processAndUploadDirect(
    fileType: "AVATAR" | "DOCUMENT",
    fileName: string,
    mimeType: string,
    rawBuffer: Buffer,
    options?: { validateMagicBytes?: boolean }
  ) {
    const normalizedMime = mimeType.trim().toLowerCase();
    if (normalizedMime.startsWith("video/")) {
      throw new BadRequestError("ArmSphere does not host video files. Video must be provided via URL reference.");
    }

    const rules = this.RULES[fileType];
    if (!rules) {
      throw new BadRequestError("Unsupported upload categorization.");
    }

    // 0. Non-empty check
    if (!rawBuffer || rawBuffer.length === 0) {
      throw new BadRequestError("Uploaded file payload is empty.", {
        code: "EMPTY_UPLOAD_PAYLOAD",
      });
    }

    // 1. Size Validation
    if (rawBuffer.length > rules.maxSize) {
      throw new BadRequestError(`File exceeds maximum size threshold of ${rules.maxSize / (1024 * 1024)}MB.`, {
        code: "UPLOAD_TOO_LARGE",
      });
    }

    // 2. MIME Type Verification
    if (!rules.allowedMime.includes(normalizedMime)) {
      throw new BadRequestError(
        `MIME type '${mimeType}' is restricted. Allowed options: ${rules.allowedMime.join(", ")}`,
        { code: "UNSUPPORTED_UPLOAD_MIME" }
      );
    }

    // 2b. Optional magic-byte verification for real HTTP image uploads
    if (options?.validateMagicBytes && normalizedMime.startsWith("image/")) {
      if (!matchesImageMagicBytes(rawBuffer, normalizedMime)) {
        throw new BadRequestError(
          "Uploaded image content does not match its declared JPEG, PNG, or WebP format.",
          { code: "INVALID_IMAGE_SIGNATURE" }
        );
      }
    }

    // 3. EXIF Stripping / Image Sanitization
    let processedBuffer = rawBuffer;
    if (normalizedMime === "image/jpeg" || normalizedMime === "image/jpg") {
      logger.info({ fileName }, "Sanitizing image and stripping GPS/Camera EXIF metadata");
      processedBuffer = stripExif(rawBuffer);
    } else if (normalizedMime === "image/png") {
      logger.info({ fileName }, "Sanitizing PNG image and stripping embedded metadata chunks (tEXt/iTXt/zTXt/eXIf)");
      processedBuffer = stripPngMetadata(rawBuffer);
    }

    // 4. Compute SHA-256 Integrity Hash
    const sha256Hash = crypto.createHash("sha256").update(processedBuffer).digest("hex");

    // 5. Build unique path-safe file key using normalized allowlisted extension
    const extension = safeExtensionForMime(normalizedMime, fileName);
    const fileKey = `${fileType.toLowerCase()}s/${crypto.randomUUID()}.${extension}`;

    // 6. Upload directly via B2 provider with structured error mapping & cleanup
    const provider = this.getProvider();
    try {
      await provider.putObject(rules.bucket, fileKey, processedBuffer, normalizedMime, sha256Hash);
    } catch (err: any) {
      // Best-effort cleanup in case provider partially committed before throwing
      try {
        await provider.deleteObject(rules.bucket, fileKey);
      } catch (_) {}

      if (err instanceof CustomError) {
        throw err;
      }

      logger.error(
        {
          bucket: rules.bucket,
          fileType,
          errorName: err?.name,
          errorCode: err?.Code || err?.code || err?.$metadata?.httpStatusCode,
          provider: env.STORAGE_PROVIDER,
        },
        "Direct storage upload failed"
      );
      throw new CustomError(
        "Unable to store the uploaded image right now. Please try again in a moment.",
        502,
        { code: "STORAGE_UPLOAD_FAILED" }
      );
    }

    logger.info({ fileKey, bucket: rules.bucket, sha256Hash, provider: env.STORAGE_PROVIDER }, "Uploaded sanitized file successfully");

    return {
      fileKey,
      bucketName: rules.bucket,
      sha256Hash,
      mimeType: normalizedMime,
      size: processedBuffer.length,
    };
  }

  /**
   * Generates secure presigned PUT URL for client-side uploads with size & MIME metadata locks
   */
  static async generatePresignedUploadUrl(
    fileType: "AVATAR" | "DOCUMENT",
    fileName: string,
    mimeType: string,
    size: number
  ) {
    if (mimeType.toLowerCase().startsWith("video/")) {
      throw new BadRequestError("ArmSphere does not host video files. Video must be provided via URL reference.");
    }

    const rules = this.RULES[fileType];
    if (!rules) {
      throw new BadRequestError("Unsupported upload categorization.");
    }

    if (size > rules.maxSize) {
      throw new BadRequestError(`File exceeds maximum size threshold of ${rules.maxSize / (1024 * 1024)}MB.`);
    }

    if (!rules.allowedMime.includes(mimeType.toLowerCase())) {
      throw new BadRequestError(`MIME type '${mimeType}' is restricted.`);
    }

    const extension = fileName.split(".").pop() || "bin";
    const fileKey = `${fileType.toLowerCase()}s/${crypto.randomUUID()}.${extension}`;

    const provider = this.getProvider();

    const policyResult = await provider.generatePresignedPostPolicy(
      rules.bucket,
      fileKey,
      600,
      rules.maxSize,
      mimeType
    );

    return {
      postURL: policyResult.postURL,
      formData: policyResult.formData,
      fileKey,
      bucketName: rules.bucket,
      expiryInSeconds: 600,
    };
  }

  /**
   * Generates temporary presigned GET URL for authenticated viewing of private compliance assets
   */
  static async generatePresignedDownloadUrl(bucketName: string, fileKey: string) {
    const provider = this.getProvider();
    const downloadUrl = await provider.generatePresignedDownloadUrl(bucketName, fileKey, 3600); // 1 hour validity
    return downloadUrl;
  }

  /**
   * Private, access-controlled upload for highly sensitive CNIC & live selfie images.
   * - Strictly image/jpeg or image/png with magic-byte validation.
   * - Enforces 5MB upper limit.
   * - Strips JPEG EXIF / PNG metadata chunks before encryption at rest (SSE-AES256).
   * - Never generates a public URL and never logs raw image bytes or sensitive filenames.
   */
  static async uploadPrivateIdentityImage(
    kind: "CNIC_FRONT" | "LIVE_SELFIE",
    mimeType: string,
    rawBuffer: Buffer
  ) {
    const normalizedMime = mimeType.trim().toLowerCase();
    const allowedMimes = ["image/jpeg", "image/jpg", "image/png"];
    if (!allowedMimes.includes(normalizedMime)) {
      throw new BadRequestError(
        `Unsupported identity image MIME type '${mimeType}'. Only JPEG and PNG photographs are accepted.`,
        { code: "INVALID_IDENTITY_IMAGE_MIME" }
      );
    }

    const maxBytes = 5 * 1024 * 1024; // 5MB
    if (rawBuffer.length === 0) {
      throw new BadRequestError("Identity photograph payload is empty.", {
        code: "EMPTY_IDENTITY_IMAGE",
      });
    }
    if (rawBuffer.length > maxBytes) {
      throw new BadRequestError("Identity photograph exceeds the maximum 5MB size limit.", {
        code: "IDENTITY_IMAGE_TOO_LARGE",
      });
    }

    if (!matchesImageMagicBytes(rawBuffer, normalizedMime)) {
      throw new BadRequestError(
        "Uploaded identity image content does not match its declared JPEG/PNG format.",
        { code: "INVALID_IDENTITY_IMAGE_SIGNATURE" }
      );
    }

    const processedBuffer =
      normalizedMime === "image/png" ? stripPngMetadata(rawBuffer) : stripExif(rawBuffer);

    const sha256Hash = crypto.createHash("sha256").update(processedBuffer).digest("hex");
    const ext = normalizedMime === "image/png" ? "png" : "jpg";
    const fileKey = `identity-private/${kind.toLowerCase()}/${crypto.randomUUID()}.${ext}`;
    const bucketName = env.B2_BUCKET_COMPLIANCE_DOCS;

    const provider = this.getProvider();
    await provider.putObject(bucketName, fileKey, processedBuffer, normalizedMime, sha256Hash);

    logger.info(
      { kind, bucket: bucketName, sizeBytes: processedBuffer.length, sha256Prefix: sha256Hash.slice(0, 12) },
      "Stored private identity image securely with metadata stripped"
    );

    return {
      fileKey,
      bucketName,
      sha256Hash,
      mimeType: normalizedMime,
      sizeBytes: processedBuffer.length,
    };
  }

  /**
   * Generates a strictly short-lived (default 120s) signed retrieval URL for
   * authorized Admin identity review only.
   */
  static async generateShortLivedIdentityImageUrl(
    bucketName: string,
    fileKey: string,
    expirySeconds = 120
  ): Promise<{ signedUrl: string; expiresInSeconds: number; expiresAt: string }> {
    const safeExpiry = Math.max(30, Math.min(expirySeconds, 300));
    const provider = this.getProvider();
    const signedUrl = await provider.generatePresignedDownloadUrl(bucketName, fileKey, safeExpiry);
    return {
      signedUrl,
      expiresInSeconds: safeExpiry,
      expiresAt: new Date(Date.now() + safeExpiry * 1000).toISOString(),
    };
  }

  /**
   * Private, access-controlled upload for manual PKR tournament payment receipts.
   * - Strictly image/jpeg or image/png with magic-byte signature validation.
   * - Enforces 5MB upper limit.
   * - Strips JPEG EXIF / PNG metadata chunks before encryption at rest (SSE-AES256).
   * - Stores only in the private compliance bucket; never returns a public URL.
   */
  static async uploadPrivatePaymentReceiptImage(
    eventId: string,
    registrationId: string,
    mimeType: string,
    rawBuffer: Buffer
  ) {
    const normalizedMime = mimeType.trim().toLowerCase();
    const allowedMimes = ["image/jpeg", "image/jpg", "image/png"];
    if (!allowedMimes.includes(normalizedMime)) {
      throw new BadRequestError(
        `Unsupported payment receipt MIME type '${mimeType}'. Only JPEG and PNG screenshots/photos are accepted.`,
        { code: "INVALID_RECEIPT_MIME" }
      );
    }

    const maxBytes = 5 * 1024 * 1024; // 5MB
    if (rawBuffer.length === 0) {
      throw new BadRequestError("Payment receipt image payload is empty.", {
        code: "EMPTY_RECEIPT_IMAGE",
      });
    }
    if (rawBuffer.length > maxBytes) {
      throw new BadRequestError("Payment receipt image exceeds the maximum 5MB size limit.", {
        code: "RECEIPT_IMAGE_TOO_LARGE",
      });
    }

    if (!matchesImageMagicBytes(rawBuffer, normalizedMime)) {
      throw new BadRequestError(
        "Uploaded payment receipt does not match a valid JPEG or PNG file signature.",
        { code: "INVALID_RECEIPT_SIGNATURE" }
      );
    }

    const processedBuffer =
      normalizedMime === "image/png" ? stripPngMetadata(rawBuffer) : stripExif(rawBuffer);

    const sha256Hash = crypto.createHash("sha256").update(processedBuffer).digest("hex");
    const ext = normalizedMime === "image/png" ? "png" : "jpg";
    const safeEvent = eventId.replace(/[^a-zA-Z0-9-]/g, "");
    const safeReg = registrationId.replace(/[^a-zA-Z0-9-]/g, "");
    const fileKey = `payment-receipts/${safeEvent}/${safeReg}/${crypto.randomUUID()}.${ext}`;
    const bucketName = env.B2_BUCKET_COMPLIANCE_DOCS;

    const provider = this.getProvider();
    await provider.putObject(bucketName, fileKey, processedBuffer, normalizedMime, sha256Hash);

    logger.info(
      { eventId: safeEvent, registrationId: safeReg, bucket: bucketName, sizeBytes: processedBuffer.length, sha256Prefix: sha256Hash.slice(0, 12) },
      "Stored private payment receipt image securely with metadata stripped"
    );

    return {
      fileKey,
      bucketName,
      sha256Hash,
      mimeType: normalizedMime,
      sizeBytes: processedBuffer.length,
    };
  }

  /**
   * Generates a strictly short-lived (default 180s, max 300s) signed retrieval URL
   * for authorized payment receipt inspection (event organizer/admin or submitting athlete only).
   */
  static async generateShortLivedPaymentReceiptUrl(
    bucketName: string,
    fileKey: string,
    expirySeconds = 180
  ): Promise<{ signedUrl: string; expiresInSeconds: number; expiresAt: string }> {
    const safeExpiry = Math.max(30, Math.min(expirySeconds, 300));
    const provider = this.getProvider();
    const signedUrl = await provider.generatePresignedDownloadUrl(bucketName, fileKey, safeExpiry);
    return {
      signedUrl,
      expiresInSeconds: safeExpiry,
      expiresAt: new Date(Date.now() + safeExpiry * 1000).toISOString(),
    };
  }

  /**
   * Builds a deterministic, ASCII-safe, human-readable object key for private
   * athlete face-recording verification videos so downloaded backups are easy to
   * locate locally without exposing sensitive PII (no CNIC, phone, or email).
   */
  static buildReadableFaceVideoKey(params: {
    athleteName: string;
    userId: string;
    documentId: string;
    mimeType: string;
    now?: Date;
  }): { fileKey: string; filename: string; ext: string } {
    const ext = params.mimeType.toLowerCase() === "video/quicktime" ? "mov" : "mp4";
    const slug = params.athleteName
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, "-")
      .replace(/^-+|-+$/g, "")
      .slice(0, 40) || "athlete";
    const userShort = params.userId.replace(/[^a-zA-Z0-9]/g, "").toLowerCase().slice(0, 8) || "user";
    const docShort = params.documentId.replace(/[^a-zA-Z0-9]/g, "").toLowerCase().slice(0, 8) || "video";
    const ts = (params.now ?? new Date())
      .toISOString()
      .replace(/[-:]/g, "")
      .replace(/\.\d+Z$/, "Z");
    const filename = `${slug}__${userShort}__${ts}__${docShort}.${ext}`;
    const fileKey = `private/verification/face-video/${userShort}/${filename}`;
    return { fileKey, filename, ext };
  }

  /**
   * Generates a presigned direct-to-B2 POST policy strictly for short athlete
   * face-verification videos (`video/mp4` or `video/quicktime`, max 25 MB),
   * bypassing serverless request body limits safely.
   */
  /**
   * Generates a presigned direct-to-B2 HTTP PUT URL strictly for short athlete
   * face-verification videos (`video/mp4` or `video/quicktime`, max 25 MB).
   *
   * Uses S3 presigned PUT (natively supported by Backblaze B2 S3-compatible API;
   * unlike multipart POST policies which B2 does not implement) and bypasses
   * Vercel's 4.5 MB serverless body limit.
   */
  static async generatePresignedFaceVideoPostPolicy(params: {
    athleteName: string;
    userId: string;
    mimeType: string;
    sizeBytes: number;
  }): Promise<{
    documentId: string;
    bucketName: string;
    fileKey: string;
    filename: string;
    method: "PUT";
    uploadUrl: string;
    headers: Record<string, string>;
    formData: Record<string, string>;
    maxSizeBytes: number;
    expiresInSeconds: number;
  }> {
    const normalizedMime = params.mimeType.trim().toLowerCase();
    const allowedMimes = ["video/mp4", "video/quicktime"];
    if (!allowedMimes.includes(normalizedMime)) {
      throw new BadRequestError("Face verification video must be MP4 or MOV format.", {
        code: "INVALID_FACE_VIDEO_MIME",
      });
    }
    const maxSizeBytes = 25 * 1024 * 1024;
    if (!Number.isFinite(params.sizeBytes) || params.sizeBytes <= 0) {
      throw new BadRequestError("Recorded video file is empty.", {
        code: "EMPTY_FACE_VIDEO",
      });
    }
    if (params.sizeBytes > maxSizeBytes) {
      throw new BadRequestError(
        "Face verification video exceeds the 25 MB maximum size. Record a shorter clip (up to 10 seconds).",
        { code: "FACE_VIDEO_TOO_LARGE" }
      );
    }

    const documentId = crypto.randomUUID();
    const { fileKey: finalFileKey, filename } = this.buildReadableFaceVideoKey({
      athleteName: params.athleteName,
      userId: params.userId,
      documentId,
      mimeType: normalizedMime,
    });
    // Issue the writable presigned PUT URL to a separate staging prefix so
    // submitFaceVideoVerification can copy it to the immutable final key and
    // delete the writable staging object (prevents post-submit overwrite).
    const userShort = params.userId.replace(/[^a-zA-Z0-9]/g, "").toLowerCase().slice(0, 8) || "user";
    const fileKey = `private/verification/face-video-uploads/${userShort}/${filename}`;
    const bucketName = env.B2_BUCKET_COMPLIANCE_DOCS;
    const expiresInSeconds = 600;
    const provider = this.getProvider();
    const uploadUrl = await provider.generatePresignedPutUrl(
      bucketName,
      fileKey,
      expiresInSeconds,
      normalizedMime,
      Math.round(params.sizeBytes)
    );

    return {
      documentId,
      bucketName,
      fileKey,
      filename: finalFileKey.split("/").pop() ?? filename,
      method: "PUT",
      uploadUrl,
      headers: {
        "Content-Type": normalizedMime,
      },
      formData: {},
      maxSizeBytes,
      expiresInSeconds,
    };
  }

  static async copyPrivateObject(
    bucketName: string,
    sourceKey: string,
    destinationKey: string
  ): Promise<void> {
    const provider = this.getProvider();
    await provider.copyObject(bucketName, sourceKey, destinationKey);
  }

  static async headPrivateObject(
    bucketName: string,
    fileKey: string
  ): Promise<{ exists: boolean; contentLength: number | null; contentType: string | null }> {
    const provider = this.getProvider();
    return provider.headObject(bucketName, fileKey);
  }

  static async deletePrivateObjectAllVersions(
    bucketName: string,
    fileKey: string
  ): Promise<{ deletedCount: number }> {
    const provider = this.getProvider();
    const result = await provider.deleteObjectAllVersions(bucketName, fileKey);
    logger.info(
      { bucket: bucketName, keyPrefix: fileKey.split("/").slice(0, 2).join("/"), deletedCount: result.deletedCount },
      "Permanently purged all versions of private object from storage"
    );
    return result;
  }

  /**
   * Generates a short-lived signed download URL with `Content-Disposition: attachment`
   * so admin backups save directly with their human-readable filename.
   */
  static async generateShortLivedFaceVideoUrl(
    bucketName: string,
    fileKey: string,
    downloadFilename?: string,
    expirySeconds = 120
  ): Promise<{ signedUrl: string; expiresInSeconds: number; expiresAt: string }> {
    const safeExpiry = Math.max(30, Math.min(expirySeconds, 600));
    const provider = this.getProvider();
    const signedUrl = await provider.generatePresignedDownloadUrl(
      bucketName,
      fileKey,
      safeExpiry,
      downloadFilename
    );
    return {
      signedUrl,
      expiresInSeconds: safeExpiry,
      expiresAt: new Date(Date.now() + safeExpiry * 1000).toISOString(),
    };
  }

  /**
   * Permanently deletes a private object from storage (used for automatic
   * CNIC/selfie retention purge or payment receipt cleanup on DB failure).
   */
  static async deletePrivateObject(bucketName: string, fileKey: string): Promise<void> {
    const provider = this.getProvider();
    await provider.deleteObject(bucketName, fileKey);
    logger.info(
      { bucket: bucketName, keyPrefix: fileKey.split("/").slice(0, 2).join("/") },
      "Purged private object from storage"
    );
  }
}


