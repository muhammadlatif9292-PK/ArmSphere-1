import env from "../config/env.js";
import { ServiceUnavailableError, logger } from "@armsphere/core";

export interface WhatsAppOtpDispatchResult {
  delivered: boolean;
  provider: "whatsapp_cloud_api" | "test_adapter";
  messageId: string;
}

export interface WhatsAppOtpTransport {
  sendAuthenticationOtp(params: {
    toE164: string;
    otpCode: string;
    maskedPhone: string;
  }): Promise<WhatsAppOtpDispatchResult>;
}

let testOnlyTransportOverride: WhatsAppOtpTransport | null = null;

function isAutomatedTestRuntime(): boolean {
  return process.env.NODE_ENV === "test" || process.env.VITEST === "true";
}

/**
 * Registers a deterministic transport adapter strictly inside automated test
 * environments. Calling this in development, staging, or production throws
 * immediately so it can NEVER masquerade as real WhatsApp verification.
 */
export function setTestWhatsAppOtpTransport(transport: WhatsAppOtpTransport | null): void {
  if (!isAutomatedTestRuntime()) {
    throw new Error(
      "Test WhatsApp OTP transport cannot be activated outside automated test execution."
    );
  }
  testOnlyTransportOverride = transport;
}

/**
 * Official Meta WhatsApp Cloud API Authentication Template dispatcher.
 *
 * Docs reference: Meta Graph API `POST /{version}/{phone-number-id}/messages`
 * with `type: "template"` and an approved WhatsApp Authentication template.
 *
 * Security & Honesty Guarantees:
 * - Credentials (`WHATSAPP_CLOUD_ACCESS_TOKEN`, `WHATSAPP_CLOUD_PHONE_NUMBER_ID`)
 *   live exclusively in server environment variables.
 * - Never logs the OTP code or the raw phone number.
 * - No false success: missing credentials or upstream delivery errors always
 *   throw a 503 ServiceUnavailableError with a machine-readable error code.
 */
export class WhatsAppOtpProvider {
  static isConfigured(): boolean {
    if (isAutomatedTestRuntime() && testOnlyTransportOverride) {
      return true;
    }
    return Boolean(
      env.WHATSAPP_CLOUD_ACCESS_TOKEN?.trim() &&
        env.WHATSAPP_CLOUD_PHONE_NUMBER_ID?.trim()
    );
  }

  static async sendAuthenticationOtp(params: {
    toE164: string;
    otpCode: string;
    maskedPhone: string;
  }): Promise<WhatsAppOtpDispatchResult> {
    if (isAutomatedTestRuntime() && testOnlyTransportOverride) {
      return await testOnlyTransportOverride.sendAuthenticationOtp(params);
    }

    const token = env.WHATSAPP_CLOUD_ACCESS_TOKEN?.trim();
    const phoneNumberId = env.WHATSAPP_CLOUD_PHONE_NUMBER_ID?.trim();
    const apiVersion = env.WHATSAPP_CLOUD_API_VERSION?.trim() || "v21.0";
    const templateName = env.WHATSAPP_OTP_TEMPLATE_NAME?.trim() || "armsphere_otp_verification";
    const templateLang = env.WHATSAPP_OTP_TEMPLATE_LANG?.trim() || "en_US";

    if (!token || !phoneNumberId) {
      logger.warn(
        { maskedPhone: params.maskedPhone },
        "WhatsApp Cloud API credentials are missing; refusing false OTP verification success"
      );
      throw new ServiceUnavailableError(
        "WhatsApp verification service is not configured on this server yet. Please try again later.",
        {
          code: "WHATSAPP_PROVIDER_UNCONFIGURED",
          details: { provider: "whatsapp_cloud_api" },
        }
      );
    }

    // Meta WhatsApp Cloud API expects digits without leading '+' in the `to` field.
    const waRecipient = params.toE164.replace(/^\+/, "");
    const endpoint = `https://graph.facebook.com/${encodeURIComponent(
      apiVersion
    )}/${encodeURIComponent(phoneNumberId)}/messages`;

    const body = {
      messaging_product: "whatsapp",
      recipient_type: "individual",
      to: waRecipient,
      type: "template",
      template: {
        name: templateName,
        language: { code: templateLang },
        components: [
          {
            type: "body",
            parameters: [{ type: "text", text: params.otpCode }],
          },
          {
            type: "button",
            sub_type: "url",
            index: "0",
            parameters: [{ type: "text", text: params.otpCode }],
          },
        ],
      },
    };

    let response: Response;
    try {
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 10000);
      try {
        response = await fetch(endpoint, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${token}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify(body),
          signal: controller.signal,
        });
      } finally {
        clearTimeout(timeout);
      }
    } catch (networkErr: any) {
      logger.error(
        {
          maskedPhone: params.maskedPhone,
          errorName: networkErr?.name || "FetchError",
        },
        "WhatsApp Cloud API network error while sending OTP"
      );
      throw new ServiceUnavailableError(
        "Unable to reach WhatsApp verification service right now. Your phone number was not verified.",
        {
          code: "WHATSAPP_PROVIDER_UNAVAILABLE",
          details: { provider: "whatsapp_cloud_api" },
        }
      );
    }

    let payload: any = null;
    try {
      payload = await response.json();
    } catch {
      payload = null;
    }

    if (!response.ok) {
      const waErrorCode = payload?.error?.code;
      const waErrorType = payload?.error?.type;
      logger.error(
        {
          maskedPhone: params.maskedPhone,
          httpStatus: response.status,
          waErrorCode,
          waErrorType,
        },
        "WhatsApp Cloud API rejected OTP template message"
      );
      throw new ServiceUnavailableError(
        "WhatsApp could not deliver the verification code right now. Please try again shortly.",
        {
          code: "WHATSAPP_DELIVERY_FAILED",
          details: {
            provider: "whatsapp_cloud_api",
            httpStatus: response.status,
            providerErrorCode: waErrorCode ?? null,
          },
        }
      );
    }

    const messageId =
      payload?.messages?.[0]?.id?.toString() || `wamid_unknown_${Date.now()}`;

    logger.info(
      { maskedPhone: params.maskedPhone, messageId },
      "WhatsApp OTP authentication template accepted by Cloud API"
    );

    return {
      delivered: true,
      provider: "whatsapp_cloud_api",
      messageId,
    };
  }
}
