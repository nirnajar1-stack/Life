// Local Edge Function checks with mocked Gemini. Do not point this file at Production.
const base = Deno.env.get("HEALTH_EDGE_URL") ?? "";
const anon = Deno.env.get("HEALTH_ANON_KEY") ?? "";
const emailA = Deno.env.get("HEALTH_USER_A_EMAIL") ?? "";
const passwordA = Deno.env.get("HEALTH_USER_A_PASSWORD") ?? "";
const emailB = Deno.env.get("HEALTH_USER_B_EMAIL") ?? "";
const passwordB = Deno.env.get("HEALTH_USER_B_PASSWORD") ?? "";

if (!base || !anon || !emailA || !passwordA || !emailB || !passwordB) {
  throw new Error("local edge test env is incomplete");
}
if (base.includes("supabase.co")) {
  throw new Error("refusing to run edge tests against a hosted project");
}

async function login(email: string, password: string): Promise<string> {
  const response = await fetch(`${base}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: anon, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password }),
  });
  const payload = await response.json();
  if (!response.ok || typeof payload.access_token !== "string") {
    throw new Error(`login failed for ${email}: ${response.status}`);
  }
  return payload.access_token;
}

async function call(
  path: string,
  token: string | null,
  body: Record<string, unknown>,
): Promise<{ status: number; payload: Record<string, unknown> }> {
  const headers: Record<string, string> = {
    apikey: anon,
    "Content-Type": "application/json",
  };
  if (token) headers.Authorization = `Bearer ${token}`;
  const response = await fetch(`${base}/functions/v1/${path}`, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
  return { status: response.status, payload: await response.json() };
}

function assert(condition: unknown, message: string): void {
  if (!condition) throw new Error(message);
}

const tokenA = await login(emailA, passwordA);
const tokenB = await login(emailB, passwordB);
const runId = crypto.randomUUID().slice(0, 8);
// Unique names stay unresolved even when a saved חביתה already exists.
// The mock still returns the two-egg estimate because the phrase contains ביצ.
const omelette = `ביצת בדיקה ${runId}`;
const unknown = `לא ידוע ${runId}`;
const failed = `fail ${runId}`;

const serviceRole = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
if (serviceRole) {
  const userId = JSON.parse(atob(tokenA.split(".")[1]!)).sub as string;
  const reset = await fetch(
    `${base}/rest/v1/health_ai_usage?user_id=eq.${userId}`,
    {
      method: "DELETE",
      headers: {
        apikey: serviceRole,
        Authorization: `Bearer ${serviceRole}`,
      },
    },
  );
  if (!reset.ok) throw new Error(`usage reset failed: ${reset.status}`);
}

const known = await call("health-intake", tokenA, { raw_text: "בננה" });
assert(known.status === 200, `known intake failed: ${JSON.stringify(known.payload)}`);
const knownGemini = known.payload.gemini as Record<string, unknown>;
assert(knownGemini?.attempted === false, "fully known meal must not call Gemini");
const knownDraft = known.payload.draft as Record<string, unknown>;
await call("health-draft", tokenA, { action: "discard", draft_id: knownDraft.id });

const mixed = await call("health-intake", tokenA, { raw_text: `בננה ו${omelette}` });
assert(mixed.status === 200, `mixed intake failed: ${JSON.stringify(mixed.payload)}`);
const mixedDraft = mixed.payload.draft as Record<string, unknown>;
const mixedItems = mixedDraft.items as Array<Record<string, unknown>>;
assert(mixedItems[0]?.food_item_id != null, "known banana must stay a catalog match");
assert(mixedItems[1]?.nutrition_source === "ai_estimate", "missing egg dish should come from Gemini");
assert((mixed.payload.gemini as Record<string, unknown>).attempted === true, "mixed meal should call Gemini");
await call("health-draft", tokenA, { action: "discard", draft_id: mixedDraft.id });

const fresh = await call("health-intake", tokenA, { raw_text: omelette });
assert(fresh.status === 200, `omelette intake failed: ${JSON.stringify(fresh.payload)}`);
const freshDraft = fresh.payload.draft as Record<string, unknown>;
const freshItem = (freshDraft.items as Array<Record<string, unknown>>)[0];
assert(freshItem?.estimated === true, "new meal must be estimated");
assert(freshItem?.calories === 180, `expected 180 calories, got ${freshItem?.calories}`);
assert(freshItem?.name === omelette, `isolated omelette name changed: ${freshItem?.name}`);

const half = await call("health-draft", tokenA, {
  action: "update",
  draft_id: freshDraft.id,
  items: [{
    id: freshItem.id,
    name: freshItem.name,
    quantity: 0.5,
    serving_amount: freshItem.serving_amount,
    serving_unit: freshItem.serving_unit,
    nutrition_source: "ai_estimate",
    estimated: true,
    base_serving_amount: freshItem.base_serving_amount,
    base_serving_unit: freshItem.base_serving_unit,
    base_calories: freshItem.base_calories,
    base_protein_g: freshItem.base_protein_g,
    base_carbs_g: freshItem.base_carbs_g,
    base_fat_g: freshItem.base_fat_g,
    base_fiber_g: freshItem.base_fiber_g,
    assumptions: freshItem.assumptions,
    estimated_weight_g: freshItem.estimated_weight_g,
  }],
});
assert(half.status === 200, `quantity update failed: ${JSON.stringify(half.payload)}`);
const halfItem = ((half.payload.draft as Record<string, unknown>).items as Array<Record<string, unknown>>)[0];
assert(halfItem.calories === 90, `half omelette should be 90, got ${halfItem.calories}`);

const discarded = await call("health-draft", tokenA, { action: "discard", draft_id: freshDraft.id });
assert(discarded.status === 200, "discard should succeed");
const discardedCommit = await call("health-commit", tokenA, { draft_id: freshDraft.id });
assert(discardedCommit.status === 409, "discarded draft must not commit");

const unknownResponse = await call("health-intake", tokenA, { raw_text: unknown });
const unknownDraft = unknownResponse.payload.draft as Record<string, unknown>;
const unknownItem = (unknownDraft.items as Array<Record<string, unknown>>)[0];
assert(unknownItem.calories == null, "unknown calories must stay missing");
assert(unknownDraft.can_commit === false, "missing values must block commit");
await call("health-draft", tokenA, { action: "discard", draft_id: unknownDraft.id });

const failedResponse = await call("health-intake", tokenA, { raw_text: failed });
assert(failedResponse.status === 200, "gemini failure should still create a draft");
assert((failedResponse.payload.gemini as Record<string, unknown>).ok === false, "failure should be reported");
const failedDraft = failedResponse.payload.draft as Record<string, unknown>;
assert(failedDraft.can_commit === false, "failed estimate must stay unresolved");
await call("health-draft", tokenA, { action: "discard", draft_id: failedDraft.id });

const saveDraftResponse = await call("health-intake", tokenA, { raw_text: omelette });
const saveDraft = saveDraftResponse.payload.draft as Record<string, unknown>;
const saveItem = (saveDraft.items as Array<Record<string, unknown>>)[0];
const saved = await call("health-commit", tokenA, {
  draft_id: saveDraft.id,
  save_item_ids: [saveItem.id],
});
assert(saved.status === 200, `save commit failed: ${JSON.stringify(saved.payload)}`);
const replay = await call("health-commit", tokenA, {
  draft_id: saveDraft.id,
  save_item_ids: [saveItem.id],
});
assert(replay.payload.idempotent_replay === true, "replay must be idempotent");

const reused = await call("health-intake", tokenA, { raw_text: omelette });
const reusedDraft = reused.payload.draft as Record<string, unknown>;
const reusedItem = (reusedDraft.items as Array<Record<string, unknown>>)[0];
assert(reusedItem.food_item_id != null, "saved food should resolve without a new estimate path");
assert((reused.payload.gemini as Record<string, unknown>).attempted === false, "saved food must not call Gemini");
assert(reusedItem.estimated === true, "reused ai food must stay estimated");
assert(
  Array.isArray(reusedItem.assumptions) && reusedItem.assumptions.includes("מנת בסיס של שתי ביצים"),
  `reused ai food lost assumptions: ${JSON.stringify(reusedItem.assumptions)}`,
);
assert(reusedItem.estimated_weight_g === 120, `reused ai food lost weight: ${reusedItem.estimated_weight_g}`);
await call("health-draft", tokenA, { action: "discard", draft_id: reusedDraft.id });

const foreign = await call("health-draft", tokenB, { action: "read", draft_id: saveDraft.id });
assert(foreign.status === 404, "cross-user draft read must be 404");

console.log(JSON.stringify({ ok: true, saved_meal: (saved.payload.meal_log as Record<string, unknown>).id, food: omelette }));
