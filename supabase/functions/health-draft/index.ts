import { isMealType, suggestMealTypeByTime } from "../_shared/health_meal_type.ts";
import {
  bodyHasUserId,
  callHealthRpc,
  corsHeaders,
  jsonResponse,
  mapPrivateError,
  readJson,
  serviceClient,
  verifyRequestUser,
} from "../_shared/health_http.ts";
import { createDraft, draftFromMeal, loadCatalog, mealTitle } from "../_shared/health_service.ts";
import {
  packageItems,
  reresolveDraftItems,
  type ResolverCatalog,
} from "../_shared/health_resolver.ts";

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

  const action = typeof body.action === "string" ? body.action : "";
  const admin = serviceClient();

  try {
    const ch = { admin, userId: user.id };

    if (action === "create") {
      const mealType = typeof body.meal_type === "string" ? body.meal_type : null;
      if (mealType != null && !isMealType(mealType)) return jsonResponse({ error: "invalid_meal_type" }, 400);
      const eatenAt = typeof body.eaten_at === "string" && body.eaten_at ? new Date(body.eaten_at) : new Date();
      if (Number.isNaN(eatenAt.getTime())) return jsonResponse({ error: "invalid_eaten_at" }, 400);
      if (typeof body.package_id === "string") {
        const mealPackage = (await loadCatalog(ch)).packages.find((p) => p.id === body.package_id && !p.archived);
        if (!mealPackage) return jsonResponse({ error: "not_found" }, 404);
        return jsonResponse({
          draft: await createDraft(ch, {
            name: mealPackage.name,
            items: packageItems(mealPackage, "package_exact"),
            eatenAt,
            mealType,
            packageMealType: mealPackage.meal_type,
            packageId: mealPackage.id,
            confidence: 1,
            source: "package",
          }),
        });
      }
      const items = Array.isArray(body.items) ? body.items as Record<string, unknown>[] : [];
      if (items.length > 40) return jsonResponse({ error: "too_many_items" }, 400);
      if (items.length === 0) return jsonResponse({ error: "items_required" }, 400);
      const name = (typeof body.name === "string" && body.name.trim()) ||
        mealTitle(items) || "ארוחה";
      return jsonResponse({ draft: await createDraft(ch, { name, items, eatenAt, mealType }) });
    }

    if (action === "from_meal" || action === "delete_meal") {
      const mealId = typeof body.meal_log_id === "string" ? body.meal_log_id : "";
      if (!mealId) return jsonResponse({ error: "meal_log_id_required" }, 400);
      if (action === "delete_meal") {
        return jsonResponse(await callHealthRpc(admin, "health_delete_meal", {
          p_user_id: user.id,
          p_meal_log_id: mealId,
        }));
      }
      const mode = body.mode === "edit" ? "edit" : "duplicate";
      const eatenAt = typeof body.eaten_at === "string" && body.eaten_at ? new Date(body.eaten_at) : undefined;
      if (eatenAt && Number.isNaN(eatenAt.getTime())) return jsonResponse({ error: "invalid_eaten_at" }, 400);
      return jsonResponse({ draft: await draftFromMeal(ch, mealId, mode, eatenAt) });
    }

    if (action === "read") {
      const draftId = typeof body.draft_id === "string" ? body.draft_id : "";
      if (!draftId) return jsonResponse({ error: "draft_id_required" }, 400);
      const draft = await callHealthRpc(admin, "health_read_draft", {
        p_user_id: user.id,
        p_draft_id: draftId,
      });
      if (!draft) return jsonResponse({ error: "not_found" }, 404);
      return jsonResponse({ draft });
    }

    if (action === "discard") {
      const draftId = typeof body.draft_id === "string" ? body.draft_id : "";
      if (!draftId) return jsonResponse({ error: "draft_id_required" }, 400);
      const existing = await callHealthRpc(admin, "health_read_draft", {
        p_user_id: user.id,
        p_draft_id: draftId,
      });
      if (!existing) return jsonResponse({ error: "not_found" }, 404);
      const result = await callHealthRpc(admin, "health_discard_draft", {
        p_user_id: user.id,
        p_draft_id: draftId,
      });
      return jsonResponse(result);
    }

    if (action === "dismiss_package_suggestion") {
      const patternKey = typeof body.pattern_key === "string" ? body.pattern_key : "";
      if (!patternKey) return jsonResponse({ error: "pattern_key_required" }, 400);
      const result = await callHealthRpc(admin, "health_mark_pattern_suggestion", {
        p_user_id: user.id,
        p_pattern_key: patternKey,
      });
      return jsonResponse(result);
    }

    if (action === "link_saved_package") {
      const patternKey = typeof body.pattern_key === "string" ? body.pattern_key : "";
      const packageId = typeof body.package_id === "string" ? body.package_id : "";
      if (!patternKey || !packageId) {
        return jsonResponse({ error: "pattern_and_package_required" }, 400);
      }
      const result = await callHealthRpc<Record<string, unknown>>(admin, "health_link_saved_package", {
        p_user_id: user.id,
        p_pattern_key: patternKey,
        p_package_id: packageId,
      });
      if (result.ok === false) {
        return jsonResponse({ error: result.error }, 409);
      }
      return jsonResponse(result);
    }

    if (action !== "update") {
      return jsonResponse({ error: "invalid_action" }, 400);
    }

    const draftId = typeof body.draft_id === "string" ? body.draft_id : "";
    if (!draftId) return jsonResponse({ error: "draft_id_required" }, 400);

    const existing = await callHealthRpc<Record<string, unknown> | null>(admin, "health_read_draft", {
      p_user_id: user.id,
      p_draft_id: draftId,
    });
    if (!existing) return jsonResponse({ error: "not_found" }, 404);
    if (existing.status !== "open") {
      return jsonResponse({ error: "draft_not_open" }, 409);
    }

    const requestedMealType = typeof body.meal_type === "string" ? body.meal_type : null;
    if (requestedMealType != null && !isMealType(requestedMealType)) {
      return jsonResponse({ error: "invalid_meal_type" }, 400);
    }
    const eatenAt = typeof body.eaten_at === "string" && body.eaten_at
      ? new Date(body.eaten_at)
      : null;
    if (eatenAt != null && Number.isNaN(eatenAt.getTime())) {
      return jsonResponse({ error: "invalid_eaten_at" }, 400);
    }
    const keepChosenType = existing.meal_type_source === "user" ||
      existing.meal_type_source === "package";
    const mealType = requestedMealType ??
      (!keepChosenType && eatenAt != null ? suggestMealTypeByTime(eatenAt) : null);
    const mealTypeSource = requestedMealType != null
      ? "user"
      : (mealType != null ? "time_suggestion" : null);

    const catalog = await callHealthRpc<ResolverCatalog>(admin, "health_load_catalog", {
      p_user_id: user.id,
    });
    const rawItems = Array.isArray(body.items) ? body.items : [];
    const existingItems = Array.isArray(existing.items)
      ? existing.items as Array<Record<string, unknown>>
      : [];
    const prepared: Record<string, unknown>[] = [];

    for (const raw of rawItems) {
      const row = raw as Record<string, unknown>;
      const previous = existingItems.find((item) => item.id === row.id) ?? null;
      const source = typeof row.nutrition_source === "string"
        ? row.nutrition_source
        : (typeof previous?.nutrition_source === "string" ? previous.nutrition_source : null);
      const foodId = typeof row.food_item_id === "string" ? row.food_item_id : null;
      const keepEstimate = source === "ai_estimate" || source === "manual" ||
        (foodId == null && previous?.base_calories != null);
      const valuesVerified = typeof row.values_verified === "boolean"
        ? row.values_verified
        : previous?.values_verified === true;

      if (keepEstimate && foodId == null) {
        prepared.push({
          ...(previous ?? {}),
          ...row,
          food_item_id: null,
          nutrition_source: row.manual_edit === true ? "manual" : (source ?? "ai_estimate"),
          values_verified: valuesVerified,
          estimated: !valuesVerified,
          manual_edit: row.manual_edit === true,
        });
        continue;
      }

      // A linked item that was edited by hand keeps its own values on later saves.
      if (row.manual_edit !== true && source === "manual" && previous?.nutrition_source === "manual" &&
        previous.food_item_id === foodId && previous.base_calories != null) {
        prepared.push({
          ...previous,
          quantity: row.quantity ?? previous.quantity,
          serving_amount: row.serving_amount ?? previous.serving_amount,
          serving_unit: row.serving_unit ?? previous.serving_unit,
          values_verified: valuesVerified,
          estimated: !valuesVerified,
        });
        continue;
      }

      if (row.manual_edit === true) {
        prepared.push({
          ...(previous ?? {}),
          ...row,
          nutrition_source: "manual",
          values_verified: valuesVerified,
          estimated: !valuesVerified,
          manual_edit: true,
        });
        continue;
      }

      const resolved = reresolveDraftItems([{
        text: typeof row.text === "string" ? row.text : null,
        name: typeof row.name === "string" ? row.name : null,
        food_item_id: foodId,
        quantity: typeof row.quantity === "number" ? row.quantity : null,
        serving_amount: typeof row.serving_amount === "number" ? row.serving_amount : null,
        serving_unit: typeof row.serving_unit === "string" ? row.serving_unit : null,
      }], catalog);
      prepared.push(...resolved.map((item) => ({
        ...item,
        values_verified: valuesVerified,
      })));
    }

    if (prepared.some((item) => item.reason === "food_unavailable" && item.food_item_id == null)) {
      const requestedForeign = rawItems.some((item) => {
        const row = item as Record<string, unknown>;
        return typeof row.food_item_id === "string" &&
          !catalog.foods.some((food) => food.id === row.food_item_id);
      });
      if (requestedForeign) return jsonResponse({ error: "not_found" }, 404);
    }

    const draft = await callHealthRpc(admin, "health_update_draft", {
      p_user_id: user.id,
      p_draft_id: draftId,
      p_name: typeof body.name === "string" ? body.name : null,
      p_meal_type: mealType,
      p_meal_type_source: mealTypeSource,
      p_eaten_at: eatenAt?.toISOString() ?? null,
      p_matched_package_id: existing.matched_package_id ?? null,
      p_confidence: existing.confidence ?? null,
      p_items: prepared,
    });
    return jsonResponse({ draft });
  } catch (error) {
    const message = error instanceof Error ? error.message : "draft_failed";
    const mapped = mapPrivateError(message);
    return jsonResponse({ error: mapped.error }, mapped.status);
  }
});
