import { resolveMealType, isMealType } from "../_shared/health_meal_type.ts";
import { fillUnresolvedItems } from "../_shared/health_gemini_fill.ts";
import { readGeminiConfig } from "../_shared/health_gemini.ts";
import {
  bodyHasUserId,
  callHealthRpc,
  corsHeaders,
  jsonResponse,
  readJson,
  serviceClient,
  verifyRequestUser,
} from "../_shared/health_http.ts";
import { resolveHealthText, type ResolverCatalog } from "../_shared/health_resolver.ts";

const localPort = Number(Deno.env.get("HEALTH_FUNCTION_PORT") ?? "");

Deno.serve(localPort ? { port: localPort } : {}, async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }

  const user = await verifyRequestUser(req);
  if (!user) return jsonResponse({ error: "unauthorized" }, 401);

  let body: Record<string, unknown>;
  try {
    body = await readJson(req);
  } catch {
    return jsonResponse({ error: "invalid_json" }, 400);
  }
  if (bodyHasUserId(body)) {
    return jsonResponse({ error: "user_id_not_allowed" }, 400);
  }

  const rawText = typeof body.raw_text === "string" ? body.raw_text.trim() : "";
  if (!rawText) return jsonResponse({ error: "empty_text" }, 400);

  const mealType = typeof body.meal_type === "string" ? body.meal_type : null;
  if (mealType != null && !isMealType(mealType)) {
    return jsonResponse({ error: "invalid_meal_type" }, 400);
  }

  const eatenAt = typeof body.eaten_at === "string" && body.eaten_at
    ? new Date(body.eaten_at)
    : new Date();
  if (Number.isNaN(eatenAt.getTime())) {
    return jsonResponse({ error: "invalid_eaten_at" }, 400);
  }

  try {
    const admin = serviceClient();
    const catalog = await callHealthRpc<ResolverCatalog>(admin, "health_load_catalog", {
      p_user_id: user.id,
    });
    const resolved = resolveHealthText(rawText, catalog);
    const config = readGeminiConfig();
    const filled = await fillUnresolvedItems(resolved.items, catalog, {
      config,
      reserve: async () => {
        const reserved = await callHealthRpc<{ allowed?: boolean }>(admin, "health_reserve_ai_call", {
          p_user_id: user.id,
          p_daily_limit: config.dailyLimit,
          p_monthly_limit: config.monthlyLimit,
        });
        return reserved.allowed === true;
      },
    });

    for (const call of filled.calls) {
      await callHealthRpc(admin, "health_log_ai_call", {
        p_user_id: user.id,
        p_model: call.model,
        p_latency_ms: call.latencyMs,
        p_prompt_tokens: call.promptTokens,
        p_output_tokens: call.outputTokens,
        p_status: call.ok ? "ok" : "error",
        p_error_code: call.error,
      });
    }

    const meal = resolveMealType({
      userMealType: mealType,
      packageMealType: resolved.packageMealType,
      eatenAt,
    });
    const draft = await callHealthRpc(admin, "health_create_draft", {
      p_user_id: user.id,
      p_name: resolved.name,
      p_meal_type: meal.mealType,
      p_meal_type_source: meal.mealTypeSource,
      p_eaten_at: eatenAt.toISOString(),
      p_raw_text: rawText,
      p_matched_package_id: resolved.matchedPackageId,
      p_confidence: resolved.confidence,
      p_items: filled.items,
    });
    return jsonResponse({ draft, gemini: filled.gemini });
  } catch (error) {
    const message = error instanceof Error ? error.message : "intake_failed";
    return jsonResponse({ error: message }, 400);
  }
});
