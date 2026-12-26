import {
  correctionKind,
  extractMealContext,
  formatQuantity,
  parseTelegramIntent,
  secretsMatch,
  stripMealLead,
} from "./health_telegram.ts";

function assert(condition: unknown, message: string): void {
  if (!condition) throw new Error(message);
}

Deno.test("telegram intents cover commands and natural corrections", () => {
  assert(parseTelegramIntent("/today").kind === "today", "today command");
  assert(parseTelegramIntent("מה אכלתי היום?").kind === "today", "today question");
  assert(parseTelegramIntent("כמה חלבון אכלתי השבוע?").kind === "week", "week protein");
  assert(parseTelegramIntent("אילו חבילות שמורות לי?").kind === "packages", "packages");
  assert(parseTelegramIntent("תוסיף את חבילת ארוחת הבוקר").kind === "add_package", "add package");
  assert(parseTelegramIntent("תוסיף עוד בננה").kind === "correct", "add correction");
  assert(parseTelegramIntent("בעצם אכלתי חצי מנה").kind === "correct", "half correction");
  assert(parseTelegramIntent("אכלתי בננה").kind === "meal", "meal");
  const link = parseTelegramIntent("ab12cd34");
  assert(link.kind === "link" && link.code === "AB12CD34", "link code");
});

Deno.test("meal lead and quantity wording stay explicit", () => {
  assert(stripMealLead("אכלתי מעדן ובננה") === "מעדן ובננה", "strip ate");
  assert(stripMealLead("שתיתי קפה עם חלב") === "קפה עם חלב", "strip drank");
  assert(extractMealContext("אכלתי מעדן ובננה.").foodText === "מעדן ובננה", "drop trailing period");
  assert(
    formatQuantity({ quantity: 2, serving_amount: 100, serving_unit: "gram" }) === "2 מנות של 100 גרם",
    "servings are not grams",
  );
  assert(correctionKind("תוסיף עוד בננה") === "add", "add kind");
  assert(correctionKind("בעצם אכלתי חצי מנה") === "half", "half kind");
});

Deno.test("yesterday evening resolves in Jerusalem time", () => {
  const now = new Date("2026-12-27T10:00:00Z");
  const context = extractMealContext("אתמול בערב אכלתי בננה", now);
  assert(context.foodText === "בננה", `food text ${context.foodText}`);
  assert(context.mentionedTime, "time mentioned");
  const hour = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Jerusalem",
    hour: "2-digit",
    hourCycle: "h23",
  }).format(context.eatenAt);
  assert(hour === "19", `expected 19, got ${hour}`);
});

Deno.test("webhook secret comparison rejects a mismatch", () => {
  assert(secretsMatch("abc", "abc"), "same secret");
  assert(!secretsMatch("abc", "abd"), "different secret");
  assert(!secretsMatch("abc", null), "missing secret");
});
