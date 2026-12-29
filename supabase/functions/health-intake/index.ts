import { type Intent } from "../_shared/health_agent.ts";
import { runAgent } from "../_shared/health_agent_run.ts";
import { isMealType } from "../_shared/health_meal_type.ts";
import {
  bodyHasUserId,
  corsHeaders,
  jsonResponse,
  readJson,
  serviceClient,
  verifyRequestUser,
} from "../_shared/health_http.ts";
import { productFromLabel, readMedia } from "../_shared/health_media.ts";
import { aiAvailable, type Channel, draftFromPhoto, draftFromText, findProduct, readImage } from "../_shared/health_service.ts";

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

  const action = typeof body.action === "string" ? body.action : "text";

  try {
    const ch: Channel = { admin: serviceClient(), userId: user.id };
    switch (action) {
      case "capabilities":
        return jsonResponse({ ai: aiAvailable(), barcode: true });
      case "photo":
        return jsonResponse({
          draft: await draftFromPhoto(ch, {
            media: readMedia(body.media, "image"),
            hint: typeof body.hint === "string" ? body.hint.trim() : "",
            eatenAt,
            mealType,
          }),
        });
      case "label": {
        const [item] = await readImage(ch, "label", readMedia(body.media, "image"));
        return jsonResponse({ product: productFromLabel(item) });
      }
      case "barcode": {
        const product = await findProduct(ch, typeof body.barcode === "string" ? body.barcode.trim() : "");
        return product ? jsonResponse({ product }) : jsonResponse({ error: "product_not_found" }, 404);
      }
      case "agent": {
        const message = typeof body.message === "string" ? body.message.trim().slice(0, 500) : "";
        if (!message) return jsonResponse({ error: "empty_text" }, 400);
        const previous = body.previous && typeof body.previous === "object" ? body.previous as Intent : null;
        return jsonResponse(await runAgent(
          { ...ch, source: "agent" },
          message,
          { draftId: typeof body.draft_id === "string" ? body.draft_id : null, previous },
        ));
      }
      case "text": {
        const rawText = typeof body.raw_text === "string" ? body.raw_text.trim() : "";
        if (!rawText) return jsonResponse({ error: "empty_text" }, 400);
        return jsonResponse(await draftFromText(ch, { text: rawText, eatenAt, mealType }));
      }
      default:
        return jsonResponse({ error: "invalid_action" }, 400);
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : "";
    // Only known codes reach the client; database details stay in the logs.
    if (/^[a-z0-9_]+$/.test(message)) return jsonResponse({ error: message }, 400);
    console.error("health-intake failed:", message);
    return jsonResponse({ error: "intake_failed" }, 400);
  }
});
