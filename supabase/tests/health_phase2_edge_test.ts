// Local Edge Function checks. Do not point this file at Production.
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
    headers: {
      apikey: anon,
      "Content-Type": "application/json",
    },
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
  const payload = await response.json();
  return { status: response.status, payload };
}

function assert(condition: unknown, message: string): void {
  if (!condition) throw new Error(message);
}

const tokenA = await login(emailA, passwordA);
const tokenB = await login(emailB, passwordB);

const noJwt = await call("health-intake", null, { raw_text: "בננה" });
assert(noJwt.status === 401, `missing jwt should be 401, got ${noJwt.status}`);

const clientUser = await call("health-intake", tokenA, {
  raw_text: "בננה",
  user_id: "00000000-0000-0000-0000-000000000000",
});
assert(clientUser.status === 400, "client user_id should be rejected");
assert(clientUser.payload.error === "user_id_not_allowed", "user_id rejection code");

const intake = await call("health-intake", tokenA, {
  raw_text: "בננה וחלב",
  eaten_at: "2026-12-19T06:00:00Z",
});
assert(intake.status === 200, `intake failed: ${intake.status} ${JSON.stringify(intake.payload)}`);
const draft = intake.payload.draft as Record<string, unknown>;
const draftId = String(draft.id);
const items = draft.items as Array<Record<string, unknown>>;
assert(draft.meal_type === "breakfast", `expected breakfast, got ${draft.meal_type}`);
assert(draft.meal_type_source === "time_suggestion", "meal type should come from time");
assert(items.length === 2, `expected banana and milk, got ${items.length}`);
assert(items[0]?.name === "בננה" && items[1]?.name === "חלב", `items should keep intake order, got ${items.map((item) => item.name).join(",")}`);
assert(items.every((item) => item.resolved === true), "both items should resolve");
assert(draft.can_commit === true, "resolved draft should be commitable");

const timeUpdate = await call("health-draft", tokenA, {
  action: "update",
  draft_id: draftId,
  eaten_at: "2026-12-19T11:00:00Z",
  items: items.map((item) => ({
    name: item.name,
    food_item_id: item.food_item_id,
    quantity: item.quantity,
    serving_unit: item.serving_unit,
  })),
});
assert(timeUpdate.status === 200, `time update failed: ${timeUpdate.status} ${JSON.stringify(timeUpdate.payload)}`);
const timeDraft = timeUpdate.payload.draft as Record<string, unknown>;
assert(timeDraft.meal_type === "lunch", `time suggestion should become lunch, got ${timeDraft.meal_type}`);
assert(timeDraft.meal_type_source === "time_suggestion", "time change should keep time_suggestion");

const manualUpdate = await call("health-draft", tokenA, {
  action: "update",
  draft_id: draftId,
  meal_type: "dinner",
  eaten_at: "2026-12-19T06:00:00Z",
  items: items.map((item) => ({
    name: item.name,
    food_item_id: item.food_item_id,
    quantity: item.quantity,
    serving_unit: item.serving_unit,
  })),
});
assert(manualUpdate.status === 200, `manual meal type update failed: ${manualUpdate.status}`);
const manualDraft = manualUpdate.payload.draft as Record<string, unknown>;
assert(manualDraft.meal_type === "dinner" && manualDraft.meal_type_source === "user", "manual meal type should stick");

const keepManual = await call("health-draft", tokenA, {
  action: "update",
  draft_id: draftId,
  eaten_at: "2026-12-19T11:00:00Z",
  items: items.map((item) => ({
    name: item.name,
    food_item_id: item.food_item_id,
    quantity: item.quantity,
    serving_unit: item.serving_unit,
  })),
});
assert(keepManual.status === 200, `manual keep update failed: ${keepManual.status}`);
const keptDraft = keepManual.payload.draft as Record<string, unknown>;
assert(keptDraft.meal_type === "dinner" && keptDraft.meal_type_source === "user", "manual meal type should survive a time change");

const riceIntake = await call("health-intake", tokenA, { raw_text: "אורז" });
assert(riceIntake.status === 200, `rice intake failed: ${riceIntake.status}`);
const riceDraft = riceIntake.payload.draft as Record<string, unknown>;
const riceItems = riceDraft.items as Array<Record<string, unknown>>;
const riceBefore = riceItems[0];
assert(riceBefore != null, "rice draft should contain one item");
const riceUpdate = await call("health-draft", tokenA, {
  action: "update",
  draft_id: riceDraft.id,
  eaten_at: "2026-12-19T06:00:00Z",
  items: riceItems.map((item) => ({
    name: item.name,
    food_item_id: item.food_item_id,
    quantity: item.quantity,
    serving_amount: item.serving_amount,
    serving_unit: item.serving_unit,
  })),
});
assert(riceUpdate.status === 200, `rice update failed: ${riceUpdate.status} ${JSON.stringify(riceUpdate.payload)}`);
const riceAfter = ((riceUpdate.payload.draft as Record<string, unknown>).items as Array<Record<string, unknown>>)[0];
assert(riceAfter.serving_amount === riceBefore.serving_amount, `rice serving amount changed from ${riceBefore.serving_amount} to ${riceAfter.serving_amount}`);
assert(riceAfter.calories === riceBefore.calories, `rice calories changed from ${riceBefore.calories} to ${riceAfter.calories}`);
await call("health-draft", tokenA, { action: "discard", draft_id: riceDraft.id });

const foreignRead = await call("health-draft", tokenB, {
  action: "read",
  draft_id: draftId,
});
assert(foreignRead.status === 404, `cross-user read should be 404, got ${foreignRead.status}`);

const foreignCommit = await call("health-commit", tokenB, { draft_id: draftId });
assert(foreignCommit.status === 404, `cross-user commit should be 404, got ${foreignCommit.status}`);

const [first, second] = await Promise.all([
  call("health-commit", tokenA, { draft_id: draftId }),
  call("health-commit", tokenA, { draft_id: draftId }),
]);
assert(first.status === 200 && second.status === 200, "parallel commits should both succeed");
const mealA = (first.payload.meal_log as Record<string, unknown>).id;
const mealB = (second.payload.meal_log as Record<string, unknown>).id;
assert(mealA === mealB, "parallel commits must return one meal");
const replays = [first.payload.idempotent_replay, second.payload.idempotent_replay];
assert(replays.includes(true) && replays.includes(false), "one commit is original and one is replay");
const suggestion = (first.payload.package_suggestion ?? second.payload.package_suggestion) as
  | Record<string, unknown>
  | null;
if (suggestion != null) {
  assert(suggestion.prompt === "save_as_package", "a returned suggestion must be save_as_package");
}

const retry = await call("health-commit", tokenA, { draft_id: draftId });
assert(retry.status === 200, "retry should succeed");
assert(retry.payload.idempotent_replay === true, "retry should be idempotent");
assert(
  (retry.payload.meal_log as Record<string, unknown>).id === mealA,
  "retry should return the same meal",
);
assert(
  JSON.stringify(retry.payload.package_suggestion ?? null) === JSON.stringify(suggestion),
  "retry should replay the stored suggestion",
);

console.log(JSON.stringify({
  ok: true,
  draft_id: draftId,
  meal_id: mealA,
  parallel_replay: replays,
  suggestion,
}));
