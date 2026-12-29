// Local-only end-to-end checks for editing, deleting, the agent, media and Telegram.
const env = (k: string) => Deno.env.get(k) ?? "";
const base = env("HEALTH_EDGE_URL");
const anon = env("HEALTH_ANON_KEY");
const service = env("SUPABASE_SERVICE_ROLE_KEY");
const secret = env("HEALTH_TELEGRAM_WEBHOOK_SECRET");
const botId = env("HEALTH_TELEGRAM_BOT_ID");
if (!base || !service || base.includes("supabase.co")) throw new Error("local env required");

// deno-lint-ignore no-explicit-any
type J = any;
function assert(c: unknown, m: unknown): asserts c {
  if (!c) throw new Error(typeof m === "string" ? m : JSON.stringify(m));
}

async function http(path: string, token: string, body?: unknown, method = "POST", extra: Record<string, string> = {}) {
  const r = await fetch(base + path, {
    method,
    headers: { apikey: anon, Authorization: `Bearer ${token}`, "Content-Type": "application/json", Prefer: "return=representation", ...extra },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await r.text();
  return { status: r.status, body: (text ? JSON.parse(text) : null) as J };
}

async function newUser(): Promise<string> {
  const creds = { email: `up-${crypto.randomUUID()}@example.test`, password: crypto.randomUUID() };
  const made = await http("/auth/v1/admin/users", service, { ...creds, email_confirm: true }, "POST", { apikey: service });
  assert(made.status < 300, made);
  return (await http("/auth/v1/token?grant_type=password", anon, creds)).body.access_token;
}

const a = await newUser();
const b = await newUser();
const fn = (name: string, body: unknown, t = a) => http(`/functions/v1/${name}`, t, body);
const ok = async (name: string, body: unknown) => {
  const r = await fn(name, body);
  assert(r.status === 200, r);
  return r.body;
};
const rest = async (path: string, body?: unknown, method?: string) => {
  const r = await http(`/rest/v1/${path}`, a, body, method ?? (body ? "POST" : "GET"));
  assert(r.status < 300, r);
  return r.body;
};
const commit = (id: string) => ok("health-commit", { draft_id: id });
const ask = (message: string, extra = {}) => ok("health-intake", { action: "agent", message, ...extra });

const [rice] = await rest("food_items", { name: "אורז", serving_amount: 100, serving_unit: "gram", calories: 130, protein_g: 3, carbs_g: 28, fat_g: 0, fiber_g: 1, barcode: "7290000000017" });
await rest("food_items", { name: "בננה", serving_amount: 1, serving_unit: "unit", calories: 100, protein_g: 1, carbs_g: 25, fat_g: 0, fiber_g: 3 });
await rest("nutrition_targets", { effective_from: "2020-01-01", calories_target: 2000, protein_target_g: 100, carbs_target_g: 200, fat_target_g: 60, fiber_target_g: 25 });
await rest("health_preferences", { priority_metrics: ["protein"], excluded_foods: ["אורז"] });
assert((await http("/rest/v1/health_preferences", b, undefined, "GET")).body.length === 0, "prefs are private");

// create + commit
const yesterday = new Date(Date.now() - 86400000).toISOString();
const item = { name: "אורז", food_item_id: rice.id, quantity: 1, serving_amount: 100, serving_unit: "gram" };
const created = (await ok("health-draft", { action: "create", items: [item], eaten_at: yesterday, meal_type: "breakfast" })).draft;
const meal = (await commit(created.id)).meal_log;
assert(Number(meal.total_calories) === 130, meal);

// isolation
assert((await fn("health-draft", { action: "from_meal", meal_log_id: meal.id, mode: "edit" }, b)).status === 404, "foreign edit");
assert((await fn("health-draft", { action: "delete_meal", meal_log_id: meal.id }, b)).body.deleted === false, "foreign delete");
assert((await http("/rest/v1/rpc/health_delete_meal", a, { p_user_id: meal.user_id, p_meal_log_id: meal.id })).status >= 400, "rpc is server only");

// agent repeat + correction + commit
const rep = await ask("תוסיף את אותה ארוחת בוקר כמו אתמול");
assert(rep.draft?.source === "agent", rep);
const fixed = await ask("תשנה את האורז ל-150 גרם", { draft_id: rep.draft.id });
assert(Number(fixed.draft.items[0].calories) === 195, fixed);
const today = (await commit(fixed.draft.id)).meal_log;
assert(today.source === "agent", today);
const status = await ask("איך אני ביחס ליעד החלבון שלי היום?");
assert(status.reply.includes("4.5 ג׳ מתוך 100"), status);
assert((await ask("ומה עם סיבים?", { previous: status.intent })).reply.includes("סיבים"), "follow up");

// editing keeps the logged snapshot after the library changes
await rest(`food_items?id=eq.${rice.id}`, { calories: 200 }, "PATCH");
const edit = await ask("תתקן את כמות האורז בארוחה האחרונה ל-200 גרם");
assert(edit.draft.replaces_meal_log_id === today.id && Number(edit.draft.items[0].calories) === 260, edit);
const again = (await ok("health-draft", { action: "from_meal", meal_log_id: today.id, mode: "edit" })).draft;
assert(again.id === edit.draft.id, "one edit draft per meal");
const resaved = (await ok("health-draft", { action: "update", draft_id: again.id, items: again.items.map((i: J) => ({ ...i, calories: undefined })) })).draft;
assert(Number(resaved.items[0].calories) === 260, resaved);
const replaced = await commit(again.id);
assert(replaced.meal_log.id === today.id && Number(replaced.meal_log.total_calories) === 260 && Number(replaced.day_totals.calories) === 260, replaced);
assert((await commit(again.id)).idempotent_replay === true, "replay");
assert((await rest("meal_logs")).length === 2, "no extra meal");
assert((await rest(`food_items?id=eq.${rice.id}`))[0].usage_count === 2, "usage unchanged by edit");

// duplicate uses current library values
const dup = (await ok("health-draft", { action: "from_meal", meal_log_id: meal.id, mode: "duplicate" })).draft;
assert(Number(dup.items[0].calories) === 200, dup);

// delete
assert((await ok("health-draft", { action: "delete_meal", meal_log_id: today.id })).deleted === true, "delete");
assert((await fn("health-commit", { draft_id: again.id })).status === 409, "deleted meal stays deleted");
assert((await rest(`food_items?id=eq.${rice.id}`))[0].usage_count === 1, "usage rolled back");

// media and barcode
const image = { mime_type: "image/jpeg", data: "AAAA" };
assert((await ok("health-intake", { action: "capabilities" })).ai === true, "caps");
assert((await ok("health-intake", { action: "photo", media: image })).draft.items[0].estimated === true, "photo");
assert((await ok("health-intake", { action: "label", media: image })).product.origin === "label", "label");
assert((await ok("health-intake", { action: "barcode", barcode: "7290000000017" })).product.food_item_id === rice.id, "library barcode");
assert((await fn("health-intake", { action: "barcode", barcode: "12ab" })).status === 400, "bad barcode");

// telegram
let n = Date.now();
const chat = n % 1e9;
const tg = async (msg: J, media?: J) => {
  n++;
  const r = await http("/functions/v1/health-telegram", anon, {
    bot_id: botId, media,
    update: { update_id: n, message: { message_id: n, chat: { id: chat, type: "private" }, from: { id: chat }, ...msg } },
  }, "POST", { "x-life-health-secret": secret });
  assert(r.status === 200, r);
  return String(r.body.reply.text);
};
await tg({ text: (await rest("rpc/health_create_telegram_link_code", {})).code });
assert((await tg({ text: "איך אני ביחס ליעד החלבון שלי היום?" })).includes("100"), "tg status");
assert((await tg({ text: "תוסיף את אותה ארוחת בוקר כמו אתמול" })).includes("טיוטה"), "tg repeat");
assert((await tg({ text: "אשר" })).includes("נשמר"), "tg confirm");
assert((await tg({ text: "תתקן את כמות האורז בארוחה האחרונה ל-300 גרם" })).includes("600"), "tg edit");
assert((await tg({ text: "אשר" })).includes("נשמר"), "tg confirm edit");
assert((await tg({ text: "/today" })).includes("600"), "tg today");
assert((await tg({ voice: { file_id: "v" } }, { mime_type: "audio/ogg", data: "AAAA" })).includes("בננה"), "tg voice");
await tg({ text: "בטל" });
assert((await tg({ photo: [{ file_id: "p" }] }, image)).includes("טיוטה"), "tg photo");
assert((await tg({ text: "אשר" })).includes("נשמר"), "tg photo confirm");
assert((await rest("meal_logs?source=eq.telegram_image")).length === 1, "image source");
assert((await tg({ photo: [{ file_id: "p" }] })).includes("לא הוגדרה"), "media not configured");
console.log(JSON.stringify({ ok: true }));
