import { type AgentData, type AgentMeal, answer, findItem, goalMet, metricIn, parseAgentIntent, withAmount } from "./health_agent.ts";
import { followUp } from "./health_agent_run.ts";
import { readGeminiConfig } from "./health_gemini.ts";
import { downloadTelegramMedia, productFromOpenFoodFacts, readImageWithGemini, readMedia, telegramMedia } from "./health_media.ts";
import { resolveHealthText, type ResolverCatalog } from "./health_resolver.ts";
import { photoItems } from "./health_service.ts";

function assert(condition: unknown, message: string): void {
  if (!condition) throw new Error(message);
}
const same = (a: unknown, b: unknown) => assert(JSON.stringify(a) === JSON.stringify(b), `${JSON.stringify(a)} != ${JSON.stringify(b)}`);

Deno.test("agent understands the core requests", () => {
  same(parseAgentIntent("איך אני ביחס ליעד החלבון שלי היום?"), { kind: "status", metric: "protein", offset: 0 });
  same(parseAgentIntent("סכם לי את התזונה של השבוע האחרון."), { kind: "summary", days: 7, metric: null });
  same(parseAgentIntent("באילו ימים הגעתי ליעד הסיבים?"), { kind: "goal_days", metric: "fiber", days: 30 });
  same(parseAgentIntent("מהם מקורות החלבון העיקריים שלי?"), { kind: "sources", metric: "protein", days: 30 });
  same(parseAgentIntent("תוסיף את אותה ארוחת בוקר כמו אתמול."), { kind: "repeat", type: "breakfast", offset: 1 });
  same(parseAgentIntent("תתקן את כמות האורז בארוחה האחרונה ל-200 גרם."), { kind: "set_amount", food: "האורז", amount: 200, unit: "gram", last: true });
  same(parseAgentIntent("תשנה את הבננה ל 2"), { kind: "set_amount", food: "הבננה", amount: 2, unit: null, last: false });
  same(parseAgentIntent("אכלתי בננה").kind, "log");
  same(parseAgentIntent("אכלתי חטיף חלבון").kind, "log");
  same(parseAgentIntent("תוסיף עוד בננה").kind, "correct");
  same(parseAgentIntent("בעצם אכלתי חצי מנה").kind, "correct");
  same(parseAgentIntent("אילו הרגלים יש לי?").kind, "patterns");
  same(parseAgentIntent("מה כדאי לאכול עכשיו?").kind, "suggest");
  same(parseAgentIntent("יש לי נתונים חסרים?").kind, "gaps");
  same(parseAgentIntent("מה מותר לאכול עם סוכרת?").kind, "medical");
  same(parseAgentIntent("בננה").kind, "unknown");
});

Deno.test("follow-up keeps the previous question", () => {
  const text = "ומה עם סיבים?";
  same(followUp(text, { kind: "sources", metric: "protein", days: 30 }, metricIn(text)), { kind: "sources", metric: "fiber", days: 30 });
  const yesterday = { kind: "status", metric: "protein", offset: 1 } as const;
  same(followUp("והיום?", yesterday, null), { kind: "status", metric: "protein", offset: 0 });
  same(followUp("סיבים?", yesterday, "fiber"), { kind: "status", metric: "fiber", offset: 1 });
  same(followUp("מה לגבי החודש?", yesterday, null), { kind: "summary", days: 30, metric: "protein" });
  same(followUp("ואתמול?", { kind: "summary", days: 7, metric: null }, null), { kind: "status", metric: null, offset: 1 });
  same(followUp("וופל", yesterday, null), null);
  same(followUp("ואכלתי חטיף חלבון", yesterday, "protein"), null);
});

const n = (calories: number, protein: number, fiber = 0) => ({ calories, protein, fiber, carbs: 0, fat: 0 });
const meal = (day: string, calories: number, protein: number): AgentMeal => ({
  id: day, day, eatenAt: `${day}T10:00:00Z`, hour: 12, type: "lunch", name: "עוף",
  values: n(calories, protein), items: [{ name: "חזה עוף", foodId: "f1", estimated: false, values: n(calories, protein) }],
});
const data: AgentData = {
  today: "2026-12-29",
  meals: [meal("2026-12-27", 1000, 110), meal("2026-12-29", 1500, 110)],
  targets: [{ from: "2026-12-01", values: n(2000, 100) }, { from: "2026-12-28", values: n(2000, 150) }],
  foods: [
    { id: "f1", name: "חזה עוף", amount: 100, unit: "gram", favorite: false, uses: 3, values: n(165, 31) },
    { id: "f2", name: "טופו", amount: 100, unit: "gram", favorite: false, uses: 1, values: n(140, 15) },
    { id: "f3", name: "עוגה", amount: 1, unit: "unit", favorite: true, uses: 1, values: n(900, 10) },
  ],
  excluded: ["עוף"],
};

Deno.test("answers use the target valid on each day and skip empty days", () => {
  assert(answer({ kind: "status", metric: "protein", offset: 0 }, data).includes("110 ג׳ מתוך 150 ג׳ (73%)"), "status");
  const goals = answer({ kind: "goal_days", metric: "protein", days: 7 }, data);
  assert(goals.includes("1 מתוך 2") && goals.includes("27.12"), goals);
  const week = answer({ kind: "summary", days: 7, metric: null }, data);
  assert(week.includes("1250 קק״ל") && week.includes("חלקיים"), week);
  assert(answer({ kind: "status", metric: null, offset: 1 }, data).includes("אין ארוחות"), "empty day");
  assert(answer({ kind: "status", metric: "fiber", offset: 0 }, data).includes("לא הוגדר יעד"), "zero target");
  assert(answer({ kind: "patterns" }, data).includes("לפחות 5"), "patterns need data");
  assert(goalMet("calories", 2150, 2000) && !goalMet("calories", 2300, 2000), "range rule");
});

Deno.test("suggestions respect preferences and remaining calories", () => {
  const reply = answer({ kind: "suggest", metric: "protein" }, data);
  assert(reply.includes("טופו") && !reply.includes("חזה עוף") && !reply.includes("עוגה"), reply);
});

Deno.test("amount corrections", () => {
  const item = { name: "אורז", food_item_id: "r", quantity: 2.5, serving_amount: 100, serving_unit: "gram", base_serving_unit: "gram" };
  same(findItem([{ name: "עוף" }, item], "האורז"), 1);
  same(withAmount(item, 200, "gram", [])?.quantity, 2);
  same(withAmount(item, 1, "cup", []), null);
  same(withAmount(item, 1, "cup", [{ food_item_id: "r", from_unit: "cup", to_unit: "gram", factor: 180 }])?.serving_unit, "cup");
});

const catalog: ResolverCatalog = {
  foods: [
    { id: "a", name: "יוגורט", serving_amount: 100, serving_unit: "gram", archived: false, verified: true, default_amount: 150 },
    { id: "b", name: "יוגורט", serving_amount: 100, serving_unit: "gram", archived: false, verified: false },
  ],
  conversions: [], aliases: [], packages: [], history: [],
};

Deno.test("verified foods and usual amounts win", () => {
  const item = resolveHealthText("יוגורט", catalog).items[0];
  same([item.food_item_id, item.serving_amount], ["a", 150]);
  same(resolveHealthText("2 יוגורט", catalog).items[0].serving_amount, 100);
});

const live = readGeminiConfig({ get: (k: string) => k === "GEMINI_API_KEY" ? "test" : undefined });
const image = readMedia({ mime_type: "image/jpeg", data: "AAAA" }, "image");

Deno.test("image reading sends the image and prefers library values", async () => {
  let sent = "";
  const fake = ((_url: string, init: RequestInit) => {
    sent = String(init.body);
    const items = [{ name: "יוגורט", quantity: 2, serving_amount: 100, serving_unit: "gram", base_calories: 60, base_protein_g: 5, base_carbs_g: 5, base_fat_g: 2, base_fiber_g: 0, confidence: 0.8 }];
    return Promise.resolve(Response.json({ candidates: [{ content: { parts: [{ text: JSON.stringify({ items }) }] } }] }));
  }) as typeof fetch;
  const result = await readImageWithGemini("photo", image, live, "", fake);
  assert(result.ok && sent.includes("inlineData"), "image sent");
  const [item] = photoItems(result.items, catalog) as Record<string, unknown>[];
  same([item.food_item_id, item.quantity, item.serving_amount], ["a", 200, 1]);
});

Deno.test("barcode products keep missing values missing", () => {
  const p = productFromOpenFoodFacts("7290000000001", {
    status: 1,
    product: { product_name: "Milk", quantity: "1000 ml", nutriments: { "energy-kj_100g": 250, proteins_100g: 3.3 } },
  })!;
  same([p.serving_unit, p.calories, p.protein_g, p.fiber_g], ["ml", 60, 3.3, null]);
  same(productFromOpenFoodFacts("1", { status: 0 }), null);
});

Deno.test("telegram media download hides the token on failure", async () => {
  const file = telegramMedia({ voice: { file_id: "v1" } })!;
  const ok = ((url: string) => Promise.resolve(url.includes("getFile")
    ? Response.json({ result: { file_path: "voice/1.oga", file_size: 3 } })
    : new Response(new Uint8Array([1, 2, 3])))) as typeof fetch;
  same(await downloadTelegramMedia("t", file, ok), { mimeType: "audio/ogg", data: "AQID" });
  const bad = ((url: string) => Promise.reject(new Error(url))) as typeof fetch;
  same(await downloadTelegramMedia("secret", file, bad).catch((e) => e.message), "media_download_failed");
});
