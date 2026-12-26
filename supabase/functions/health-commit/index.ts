import {
  bodyHasUserId,
  callHealthRpc,
  corsHeaders,
  jsonResponse,
  readJson,
  serviceClient,
  verifyRequestUser,
} from "../_shared/health_http.ts";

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

  const draftId = typeof body.draft_id === "string" ? body.draft_id : "";
  if (!draftId) return jsonResponse({ error: "draft_id_required" }, 400);

  try {
    const admin = serviceClient();
    const saveItemIds = Array.isArray(body.save_item_ids)
      ? body.save_item_ids.filter((id): id is string => typeof id === "string")
      : [];
    const acceptLinks = Array.isArray(body.accept_links) ? body.accept_links : [];
    const result = await callHealthRpc<Record<string, unknown>>(admin, "health_commit_draft", {
      p_user_id: user.id,
      p_draft_id: draftId,
      p_save_item_ids: saveItemIds,
      p_accept_links: acceptLinks,
    });

    if (result.ok === true) {
      return jsonResponse({
        idempotent_replay: result.idempotent_replay === true,
        meal_log: result.meal_log,
        totals: result.totals,
        day_totals: result.day_totals,
        draft_id: result.draft_id,
        draft_status: result.draft_status,
        package_suggestion: result.package_suggestion ?? null,
      });
    }

    const error = String(result.error ?? "commit_failed");
    if (error === "draft_not_found") return jsonResponse({ error: "not_found" }, 404);
    if (error === "commit_state_invalid") {
      return jsonResponse({ error }, 500);
    }
    if (
      error === "draft_changed" || error === "cannot_commit" || error === "draft_not_open" ||
      error === "food_match_conflict"
    ) {
      return jsonResponse(result, 409);
    }
    return jsonResponse({ error }, 400);
  } catch (error) {
    const message = error instanceof Error ? error.message : "commit_failed";
    return jsonResponse({ error: message }, 400);
  }
});
