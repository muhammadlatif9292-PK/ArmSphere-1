import { Router, Request, Response } from "express";
import env from "../config/env.js";
import { runDueScheduledJobs } from "../services/scheduledJobs.js";
import { logger } from "@armsphere/core";
import { safeSecretCompare } from "../middlewares/security.js";

export const internalRouter = Router();

function extractCronSecret(req: Request): string | undefined {
  const headerSecret = req.headers["x-cron-secret"];
  if (typeof headerSecret === "string" && headerSecret.trim()) {
    return headerSecret.trim();
  }
  if (Array.isArray(headerSecret) && headerSecret[0]?.trim()) {
    return headerSecret[0].trim();
  }

  // Also support Authorization: Bearer <CRON_SECRET> (standard Vercel Cron format)
  const authHeader = req.headers.authorization;
  if (typeof authHeader === "string" && authHeader.startsWith("Bearer ")) {
    const token = authHeader.slice(7).trim();
    if (token) return token;
  }

  return undefined;
}

async function handleRunScheduledJobs(req: Request, res: Response): Promise<void> {
  const provided = extractCronSecret(req);

  if (!safeSecretCompare(provided, env.CRON_SECRET)) {
    logger.warn({ ip: req.ip, method: req.method }, "Unauthorized access attempt to internal scheduled-jobs trigger");
    res.status(401).json({ error: "Unauthorized: Invalid or missing X-Cron-Secret or Bearer cron secret" });
    return;
  }

  try {
    const result = await runDueScheduledJobs();
    res.status(200).json({
      success: true,
      message: "Scheduled jobs execution triggered successfully",
      data: result,
    });
  } catch (error: any) {
    logger.error({ error }, "Error running due scheduled jobs via internal route");
    res.status(500).json({ error: error?.message || "Internal server error running scheduled jobs" });
  }
}

/**
 * Protected internal route for triggering scheduled jobs via infrastructure
 * (GitHub Actions cron, Vercel Cron, Cloudflare Cron, etc.).
 * Accepts both POST and GET with X-Cron-Secret or Authorization: Bearer <CRON_SECRET>.
 */
internalRouter.post("/scheduled-jobs/run", handleRunScheduledJobs);
internalRouter.get("/scheduled-jobs/run", handleRunScheduledJobs);

export default internalRouter;
