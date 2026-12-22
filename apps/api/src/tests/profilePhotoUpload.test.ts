import { describe, it, expect, vi, afterEach } from "vitest";
import { B2Provider, StorageService, matchesImageMagicBytes, stripExif, testStorageTracker } from "../services/storage.js";
import { AthleteController } from "../controllers/athlete.js";
import { getB2Client } from "../config/b2.js";
import env from "../config/env.js";

function makeMinimalJpeg(): Buffer {
  // Minimal valid JPEG with APP1 EXIF segment
  const start = Buffer.from([0xff, 0xd8]);
  const app1 = Buffer.from([0xff, 0xe1]);
  const exifPayload = Buffer.from("Exif\0\0GPS:34.14,71.74");
  const len = Buffer.alloc(2);
  len.writeUInt16BE(exifPayload.length + 2, 0);
  const sos = Buffer.from([0xff, 0xda, 0x00, 0x02]);
  const end = Buffer.from([0xff, 0xd9]);
  return Buffer.concat([start, app1, len, exifPayload, sos, end]);
}

function makeMinimalPng(): Buffer {
  const sig = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  const chunk = (type: string, data: Buffer) => {
    const l = Buffer.alloc(4);
    l.writeUInt32BE(data.length, 0);
    return Buffer.concat([l, Buffer.from(type, "ascii"), data, Buffer.from([0, 0, 0, 0])]);
  };
  return Buffer.concat([
    sig,
    chunk("IHDR", Buffer.from("hdr")),
    chunk("tEXt", Buffer.from("Comment\0secret")),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

function makeMinimalWebp(): Buffer {
  const header = Buffer.from("RIFF", "ascii");
  const size = Buffer.alloc(4);
  size.writeUInt32LE(4, 0);
  const webp = Buffer.from("WEBP", "ascii");
  const vp8 = Buffer.from("VP8 ", "ascii");
  return Buffer.concat([header, size, webp, vp8, Buffer.alloc(8)]);
}

function invokeDirectUpload(body: Record<string, unknown>) {
  return new Promise<{ status: number; json?: any; error?: any }>((resolve) => {
    const req: any = { body, user: { id: "user-test-1" } };
    const res: any = {
      statusCode: 200,
      status(code: number) {
        this.statusCode = code;
        return this;
      },
      json(payload: any) {
        resolve({ status: this.statusCode, json: payload });
      },
    };
    const next = (err: any) => resolve({ status: err?.status || 500, error: err });
    AthleteController.directUpload(req, res, next);
  });
}

describe("RUNTIME-AND-UX-FIX — Profile Photo Direct Upload & Error Handling", () => {
  afterEach(() => {
    vi.restoreAllMocks();
    testStorageTracker.reset();
  });

  it("accepts a valid JPEG avatar (stripping data URI prefix & EXIF metadata)", async () => {
    const jpeg = makeMinimalJpeg();
    const res = await invokeDirectUpload({
      fileType: "AVATAR",
      fileName: "selfie.JPG",
      mimeType: "image/jpeg",
      base64Data: `data:image/jpeg;base64,${jpeg.toString("base64")}`,
    });

    expect(res.status).toBe(200);
    expect(res.json?.success).toBe(true);
    expect(res.json?.data?.fileKey).toMatch(/^avatars\/[0-9a-f-]+\.jpg$/);
    expect(res.json?.data?.mimeType).toBe("image/jpeg");
    expect(res.json?.data?.size).toBeLessThan(jpeg.length);
  });

  it("accepts a valid PNG avatar and strips embedded metadata chunks", async () => {
    const png = makeMinimalPng();
    const res = await invokeDirectUpload({
      fileType: "AVATAR",
      fileName: "avatar.png",
      mimeType: "image/png",
      base64Data: png.toString("base64"),
    });

    expect(res.status).toBe(200);
    expect(res.json?.data?.fileKey).toMatch(/^avatars\/[0-9a-f-]+\.png$/);
    expect(res.json?.data?.size).toBeLessThan(png.length);
  });

  it("accepts a valid WebP avatar with RIFF/WEBP magic bytes", async () => {
    const webp = makeMinimalWebp();
    expect(matchesImageMagicBytes(webp, "image/webp")).toBe(true);

    const res = await invokeDirectUpload({
      fileType: "AVATAR",
      fileName: "gallery.webp",
      mimeType: "image/webp",
      base64Data: webp.toString("base64"),
    });

    expect(res.status).toBe(200);
    expect(res.json?.data?.fileKey).toMatch(/^avatars\/[0-9a-f-]+\.webp$/);
    expect(res.json?.data?.mimeType).toBe("image/webp");
  });

  it("rejects oversized avatar uploads (>2MB) with HTTP 400 UPLOAD_TOO_LARGE", async () => {
    const huge = Buffer.concat([makeMinimalJpeg(), Buffer.alloc(2 * 1024 * 1024 + 64)]);
    const res = await invokeDirectUpload({
      fileType: "AVATAR",
      fileName: "huge.jpg",
      mimeType: "image/jpeg",
      base64Data: huge.toString("base64"),
    });

    expect(res.status).toBe(400);
    expect(res.error?.code).toBe("UPLOAD_TOO_LARGE");
  });

  it("rejects unsupported MIME types (video/mp4, image/gif) with HTTP 400", async () => {
    const gifRes = await invokeDirectUpload({
      fileType: "AVATAR",
      fileName: "anim.gif",
      mimeType: "image/gif",
      base64Data: Buffer.from("GIF89a").toString("base64"),
    });
    expect(gifRes.status).toBe(400);
    expect(gifRes.error?.code).toBe("UNSUPPORTED_UPLOAD_MIME");

    const vidRes = await invokeDirectUpload({
      fileType: "AVATAR",
      fileName: "clip.mp4",
      mimeType: "video/mp4",
      base64Data: Buffer.from("fake-video").toString("base64"),
    });
    expect(vidRes.status).toBe(400);
  });

  it("rejects spoofed magic bytes claiming image/jpeg with HTTP 400 INVALID_IMAGE_SIGNATURE", async () => {
    const fakeJpeg = Buffer.from("not actually a jpeg image");
    const res = await invokeDirectUpload({
      fileType: "AVATAR",
      fileName: "spoof.jpg",
      mimeType: "image/jpeg",
      base64Data: fakeJpeg.toString("base64"),
    });

    expect(res.status).toBe(400);
    expect(res.error?.code).toBe("INVALID_IMAGE_SIGNATURE");
  });

  it("rejects malformed base64 payloads with HTTP 400 INVALID_BASE64_PAYLOAD", async () => {
    const res = await invokeDirectUpload({
      fileType: "AVATAR",
      fileName: "bad.jpg",
      mimeType: "image/jpeg",
      base64Data: "!!!not-base64!!!",
    });

    expect(res.status).toBe(400);
    expect(res.error?.code).toBe("INVALID_BASE64_PAYLOAD");
  });

  it("attempts cleanup and throws structured 502 STORAGE_UPLOAD_FAILED when object storage putObject fails", async () => {
    vi.spyOn(B2Provider.prototype, "putObject").mockRejectedValueOnce(new Error("Upstream B2 socket hang up"));
    const deleteSpy = vi.spyOn(B2Provider.prototype, "deleteObject").mockResolvedValueOnce(undefined);

    await expect(
      StorageService.processAndUploadDirect("AVATAR", "avatar.jpg", "image/jpeg", makeMinimalJpeg(), {
        validateMagicBytes: true,
      })
    ).rejects.toMatchObject({
      status: 502,
      code: "STORAGE_UPLOAD_FAILED",
    });

    expect(deleteSpy).toHaveBeenCalledTimes(1);
  });

  it("throws structured 503 STORAGE_NOT_CONFIGURED when production B2 credentials are missing", () => {
    const prevNodeEnv = env.NODE_ENV;
    const prevProvider = env.STORAGE_PROVIDER;
    const prevKey = env.B2_ACCESS_KEY_ID;
    const prevSecret = env.B2_SECRET_ACCESS_KEY;

    try {
      (env as any).NODE_ENV = "production";
      (env as any).STORAGE_PROVIDER = "b2";
      (env as any).B2_ACCESS_KEY_ID = "";
      (env as any).B2_SECRET_ACCESS_KEY = "";

      expect(() => getB2Client()).toThrowError(/temporarily unavailable/i);
      try {
        getB2Client();
      } catch (err: any) {
        expect(err.status).toBe(503);
        expect(err.code).toBe("STORAGE_NOT_CONFIGURED");
      }
    } finally {
      (env as any).NODE_ENV = prevNodeEnv;
      (env as any).STORAGE_PROVIDER = prevProvider;
      (env as any).B2_ACCESS_KEY_ID = prevKey;
      (env as any).B2_SECRET_ACCESS_KEY = prevSecret;
    }
  });

  it("strips APP1 EXIF while preserving SOS entropy-coded JPEG scan data and stuffed bytes verbatim", () => {
    const start = Buffer.from([0xff, 0xd8]);
    const app1Payload = Buffer.from("Exif\0\0SecretGPS:34.14,71.74");
    const app1Len = Buffer.alloc(2);
    app1Len.writeUInt16BE(app1Payload.length + 2, 0);
    const app1 = Buffer.concat([Buffer.from([0xff, 0xe1]), app1Len, app1Payload]);

    const app0 = Buffer.from([0xff, 0xe0, 0x00, 0x06, 0x4a, 0x46, 0x49, 0x46]);
    const scanStream = Buffer.from([
      0xff, 0xda, 0x00, 0x04, 0x01, 0x00, // SOS header
      0x12, 0xff, 0x00, 0x34, 0xff, 0xe2, 0x99, 0xaa, // Compressed bytes with stuffed 0xFF and fake marker
      0xff, 0xd9, // EOI
    ]);
    const fullJpeg = Buffer.concat([start, app0, app1, scanStream]);
    const stripped = stripExif(fullJpeg);

    expect(stripped.includes(Buffer.from("SecretGPS"))).toBe(false);
    expect(stripped.equals(Buffer.concat([start, app0, scanStream]))).toBe(true);
  });
});
