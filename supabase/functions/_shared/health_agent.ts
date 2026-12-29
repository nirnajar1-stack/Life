// Nutrition assistant shared by the app and Telegram.
// Every number is computed here from stored rows. The language model is used
// only to classify an unrecognized request, and never sees the user's history.
import { normalizeHealthText } from "./health_normalize.ts";
import { correctionKind, correctionTarget } from "./health_telegram.ts";

export type Metric = "calories" | "protein" | "fiber" | "carbs" | "fat";
export const METRICS: Metric[] = ["calories", "protein", "fiber", "carbs", "fat"];
export type Nutrients = Record<Metric, number>;

export type AgentItem = { name: string; foodId: string | null; estimated: boolean; values: Nutrients };
export type AgentMeal = { id: string; day: string; eatenAt: string; hour: number; type: string; name: string; values: Nutrients; items: AgentItem[] };
export type AgentTarget = { from: string; values: Nutrients };
export type AgentFood = { id: string; name: string; amount: number; unit: string; favorite: boolean; uses: number; values: Nutrients };
export type AgentData = { today: string; meals: AgentMeal[]; targets: AgentTarget[]; foods: AgentFood[]; excluded: string[] };

export type Intent =
  | { kind: "status"; metric: Metric | null; offset: number }
  | { kind: "summary"; days: number; metric: Metric | null }
  | { kind: "goal_days"; metric: Metric; days: number }
  | { kind: "sources"; metric: Metric; days: number }
  | { kind: "patterns" }
  | { kind: "gaps" }
  | { kind: "suggest"; metric: Metric | null }
  | { kind: "repeat"; type: string | null; offset: number | null }
  | { kind: "set_amount"; food: string; amount: number; unit: string | null; last: boolean }
  | { kind: "correct"; text: string }
  | { kind: "log"; text: string }
  | { kind: "medical" }
  | { kind: "help" }
  | { kind: "unknown" };

export const METRIC_LABEL: Record<Metric, string> = {
  calories: "קלוריות", protein: "חלבון", fiber: "סיבים", carbs: "פחמימות", fat: "שומן",
};
const TYPE_LABEL: Record<string, string> = { breakfast: "בוקר", lunch: "צהריים", dinner: "ערב", snack: "ביניים", other: "אחר" };
const UNIT_LABEL: Record<string, string> = { unit: "יח׳", gram: "גרם", ml: "מ״ל", cup: "כוס", slice: "פרוסה", scoop: "סקופ" };
const UNITS: Record<string, string> = {
  "גרם": "gram", "ג": "gram", "g": "gram", "גר": "gram", "מל": "ml", "מ״ל": "ml", 'מ"ל': "ml",
  "כוס": "cup", "כוסות": "cup", "פרוסה": "slice", "פרוסות": "slice", "יחידה": "unit", "יחידות": "unit",
  "סקופ": "scoop", "סקופים": "scoop",
};

const clean = (text: string) => text.replace(/[?!]/g, " ").replace(/[.,]+$/, "").replace(/\s+/g, " ").trim();

export function metricIn(text: string): Metric | null {
  if (/חלבון|חלבונים/.test(text)) return "protein";
  if (/סיבים/.test(text)) return "fiber";
  if (/פחמימ/.test(text)) return "carbs";
  if (/שומן|שומנים/.test(text)) return "fat";
  if (/קלורי|קק.?ל/.test(text)) return "calories";
  return null;
}

function typeIn(text: string): string | null {
  if (/בוקר/.test(text)) return "breakfast";
  if (/צהרי?ים/.test(text)) return "lunch";
  if (/ערב/.test(text)) return "dinner";
  if (/ביניים|נשנוש|חטיף/.test(text)) return "snack";
  return null;
}

export function daysIn(text: string, fallback: number): number {
  const n = text.match(/(\d{1,3})\s*(?:ה)?ימים/);
  if (n) return Math.min(90, Math.max(2, Number(n[1])));
  if (/שלושה חודשים|רבעון/.test(text)) return 90;
  if (/חודש/.test(text)) return 30;
  if (/שבועיים/.test(text)) return 14;
  if (/שבוע/.test(text)) return 7;
  return fallback;
}

export function parseAgentIntent(raw: string): Intent {
  const text = clean(raw);
  if (!text) return { kind: "help" };
  if (/^(עזרה|help|\/help|מה אתה יודע|מה אפשר לשאול)/.test(text)) return { kind: "help" };

  const metric = metricIn(text);
  const question = /\?/.test(raw) || /^(מה|מהם|מהן|מהו|איך|כמה|האם|באילו|באיזה|אילו|איזה|מתי|למה|סכם|תסכם|סכמי|סיכום|הראה|תראה|הצג|תציג|תן|תני|הצע|תציע|תמליץ|המלץ)(\s|$)/.test(text);

  if (/(סוכרת|תרופ|מחלה|אבחנ|הריון|צום של|להרעיב|הקאה|אנורקס|בולימי|כמה קלוריות (אני )?(צריך|צריכה))/.test(text) && (question || /צריך|מותר/.test(text))) {
    return { kind: "medical" };
  }

  // "תתקן את כמות האורז בארוחה האחרונה ל-200 גרם"
  const amount = text.match(/^(?:תתקן|תקן|תתקני|תשנה|שנה|תשני|תעדכן|עדכן|תעדכני|בעצם)\s+(?:את\s+)?(?:ה?כמות\s+(?:של\s+)?)?(.+?)\s+(?:ל|לכמות של)?[-־–\s]*(\d+(?:\.\d+)?)\s*([^\s]*)(?:\s+(.*))?$/);
  if (amount && Number(amount[2]) > 0) {
    const unit = UNITS[amount[3]] ?? null;
    const scope = /אחרונה/.test(text);
    const food = amount[1]
      .replace(/(?:ב|של ה|מ)?ה?ארוחה(?:\s+ה?אחרונה)?/, "")
      .replace(/(?:היה|היו|אכלתי|זה)\s*/g, "")
      .trim();
    return { kind: "set_amount", food, amount: Number(amount[2]), unit, last: scope };
  }

  if (/(אותה|אותו|כמו|שכפל|תשכפל|תחזור על|חזור על|שוב את)/.test(text) && /(ארוח|אתמול|שלשום)/.test(text) && !/^(מה|איך|כמה|האם)/.test(text)) {
    const offset = /שלשום/.test(text) ? 2 : /אתמול/.test(text) ? 1 : null;
    return { kind: "repeat", type: typeIn(text), offset };
  }

  if (!question || /^(תרשום|רשום|תרשמי|תתעד|תעד)\s/.test(text)) {
    const log = text.match(/^(?:תרשום|רשום|תרשמי|תתעד|תעד|תוסיף|הוסף|תוסיפי)\s+(?:לי\s+)?(?:ש)?((?:אכלתי|שתיתי)\s+.+)$/);
    if (log) return { kind: "log", text: log[1] };
    const record = text.match(/^(?:תרשום|רשום|תרשמי|תתעד|תעד)\s+(?:לי\s+)?(.+)$/);
    if (record) return { kind: "log", text: record[1] };
    if (/^(תוסיף|הוסף|תוסיפי|בלי|ללא|תוריד|תסיר|הורד)\s+/.test(text) || /חצי מנה/.test(text)) {
      return { kind: "correct", text };
    }
    if (/(אכלתי|שתיתי|אכלנו|שתינו)/.test(text)) return { kind: "log", text };
  }

  if (/(מקור|מקורות|מאיפה|מאילו מזונות|ממה)/.test(text) && metric) {
    return { kind: "sources", metric, days: daysIn(text, 30) };
  }
  if (/(באילו|באיזה|אילו|איזה|כמה)\s+(ימים|יום)/.test(text) || /ימים ש(בהם)?/.test(text)) {
    return { kind: "goal_days", metric: metric ?? "calories", days: daysIn(text, 30) };
  }
  if (/(דפוס|הרגל|תובנ|מגמ)/.test(text)) return { kind: "patterns" };
  if (/(חסרים|חסר ב|חריג|נתונים חסרים|פערים|לא תיעדתי)/.test(text) && !metric) return { kind: "gaps" };
  if (/(מה (כדאי |אפשר |מומלץ )?(לאכול|לנשנש)|הצע|תציע|המלצ|תמליץ|המלץ|להשלים|להשלמת|איך להשלים)/.test(text)) {
    return { kind: "suggest", metric };
  }
  if (/(סכם|תסכם|סכמי|סיכום|ממוצע)/.test(text) || (question && /(שבוע|חודש|ימים)/.test(text))) {
    if (/היום|יומי/.test(text) && !/(שבוע|חודש|ימים)/.test(text)) return { kind: "status", metric, offset: 0 };
    if (/אתמול/.test(text)) return { kind: "status", metric, offset: 1 };
    return { kind: "summary", days: daysIn(text, 7), metric };
  }
  if (question && (metric || /(יעד|מצב|אכלתי|נשאר|נשאר לי|נותר|תזונה|איך אני)/.test(text))) {
    return { kind: "status", metric, offset: /אתמול/.test(text) ? 1 : 0 };
  }
  return { kind: "unknown" };
}

// ---------- deterministic math ----------

export const zero = (): Nutrients => ({ calories: 0, protein: 0, fiber: 0, carbs: 0, fat: 0 });

export function addDays(day: string, n: number): string {
  const d = new Date(`${day}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

export function targetOn(targets: AgentTarget[], day: string, metric: Metric): number | null {
  let active: AgentTarget | null = null;
  for (const t of targets) if (t.from <= day && (!active || t.from > active.from)) active = t;
  const value = active?.values[metric] ?? 0;
  return value > 0 ? value : null;
}

/** Same rule as the app: protein and fiber are minimums, the rest are met within 10%. */
export function goalMet(metric: Metric, value: number, target: number): boolean {
  if (metric === "protein" || metric === "fiber") return value >= target;
  return Math.abs(value - target) <= target * 0.1;
}

export function byDay(meals: AgentMeal[]): Map<string, Nutrients> {
  const days = new Map<string, Nutrients>();
  for (const meal of meals) {
    const sum = days.get(meal.day) ?? zero();
    for (const m of METRICS) sum[m] += meal.values[m];
    days.set(meal.day, sum);
  }
  return days;
}

const num = (v: number) => String(Math.round(v * 10) / 10);
export const fmt = (m: Metric, v: number) => m === "calories" ? `${Math.round(v)} קק״ל` : `${num(v)} ג׳`;
const short = (day: string) => `${Number(day.slice(8))}.${Number(day.slice(5, 7))}`;

function inRange(data: AgentData, days: number): AgentMeal[] {
  const start = addDays(data.today, -(days - 1));
  return data.meals.filter((meal) => meal.day >= start && meal.day <= data.today);
}

function caution(logged: number, days: number): string {
  if (logged < 3 || logged / days < 0.6) return `\nהנתונים חלקיים (${logged} מתוך ${days} ימים), ולכן מוקדם להסיק מסקנות.`;
  return "";
}

function statusLine(m: Metric, value: number, target: number | null): string {
  if (target == null) return `${METRIC_LABEL[m]}: ${fmt(m, value)} (לא הוגדר יעד)`;
  const diff = target - value;
  const rest = diff > 0 ? `נשארו ${fmt(m, diff)}` : diff < 0 ? `${fmt(m, -diff)} מעל היעד` : "בדיוק ביעד";
  return `${METRIC_LABEL[m]}: ${fmt(m, value)} מתוך ${fmt(m, target)} (${Math.round(value / target * 100)}%), ${rest}`;
}

function topSources(meals: AgentMeal[], m: Metric): { name: string; total: number }[] {
  const map = new Map<string, { name: string; total: number }>();
  for (const item of meals.flatMap((meal) => meal.items)) {
    const key = item.foodId ?? normalizeHealthText(item.name);
    const row = map.get(key) ?? { name: item.name, total: 0 };
    row.total += item.values[m];
    map.set(key, row);
  }
  return [...map.values()].filter((row) => row.total > 0).sort((a, b) => b.total - a.total);
}

function goalStats(data: AgentData, days: Map<string, Nutrients>, m: Metric) {
  let eligible = 0;
  const met: string[] = [];
  for (const [day, values] of [...days].sort()) {
    const target = targetOn(data.targets, day, m);
    if (target == null) continue;
    eligible++;
    if (goalMet(m, values[m], target)) met.push(day);
  }
  return { eligible, met };
}

export const HELP = [
  "אפשר לשאול אותי למשל:",
  "• איך אני ביחס ליעד החלבון שלי היום?",
  "• סכם לי את התזונה של השבוע האחרון",
  "• באילו ימים הגעתי ליעד הסיבים?",
  "• מהם מקורות החלבון העיקריים שלי?",
  "• אילו הרגלים יש לי?",
  "• מה כדאי לאכול?",
  "• תוסיף את אותה ארוחת בוקר כמו אתמול",
  "• תתקן את כמות האורז בארוחה האחרונה ל-200 גרם",
  "• אכלתי בננה ויוגורט",
].join("\n");

export function answer(intent: Intent, data: AgentData): string {
  switch (intent.kind) {
    case "medical":
      return "אני לא נותן ייעוץ רפואי ולא קובע יעדים. בשאלות כאלה כדאי לפנות לרופא או לדיאטנית. אשמח לסכם את מה שתיעדת.";

    case "status": {
      const day = addDays(data.today, -intent.offset);
      const label = intent.offset === 0 ? "היום" : "אתמול";
      const meals = data.meals.filter((meal) => meal.day === day);
      if (meals.length === 0) {
        const target = intent.metric ? targetOn(data.targets, day, intent.metric) : null;
        const extra = intent.metric && target ? ` היעד הוא ${fmt(intent.metric, target)} ${METRIC_LABEL[intent.metric]}.` : "";
        return `${label} עדיין אין ארוחות מתועדות.${extra}`;
      }
      const sum = byDay(meals).get(day)!;
      const lines = (intent.metric ? [intent.metric] : METRICS).map((m) => statusLine(m, sum[m], targetOn(data.targets, day, m)));
      const list = intent.metric ? [] : meals.map((meal) => `• ${meal.name} — ${fmt("calories", meal.values.calories)}`);
      return [`${label} (${meals.length} ארוחות):`, ...list, ...lines].join("\n");
    }

    case "summary": {
      const meals = inRange(data, intent.days);
      const days = byDay(meals);
      if (days.size === 0) return `אין ארוחות מתועדות ב-${intent.days} הימים האחרונים.`;
      const lines = (intent.metric ? [intent.metric] : METRICS).map((m) => {
        const avg = [...days.values()].reduce((s, d) => s + d[m], 0) / days.size;
        const { eligible, met } = goalStats(data, days, m);
        const goal = eligible ? ` · היעד הושג ב-${met.length} מתוך ${eligible} ימים` : "";
        return `${METRIC_LABEL[m]}: ${fmt(m, avg)} בממוצע${goal}`;
      });
      return [`${intent.days} הימים האחרונים: תיעוד ב-${days.size} ימים, ${meals.length} ארוחות.`, "ממוצע לימים שתועדו:", ...lines].join("\n") +
        caution(days.size, intent.days);
    }

    case "goal_days": {
      const days = byDay(inRange(data, intent.days));
      const { eligible, met } = goalStats(data, days, intent.metric);
      if (days.size === 0) return `אין ארוחות מתועדות ב-${intent.days} הימים האחרונים.`;
      if (eligible === 0) return `לא הוגדר יעד ${METRIC_LABEL[intent.metric]} לימים שתועדו.`;
      const rule = intent.metric === "protein" || intent.metric === "fiber" ? "לפחות 100% מהיעד" : "בטווח של 10% מהיעד";
      const head = `יעד ה${METRIC_LABEL[intent.metric]} הושג ב-${met.length} מתוך ${eligible} ימים מתועדים ב-${intent.days} הימים האחרונים (${rule}).`;
      const list = met.slice(-14).map((day) => `• ${short(day)} — ${fmt(intent.metric, days.get(day)![intent.metric])}`);
      return [head, ...list].join("\n") + caution(days.size, intent.days);
    }

    case "sources": {
      const meals = inRange(data, intent.days);
      const sources = topSources(meals, intent.metric);
      if (sources.length === 0) return `אין נתוני ${METRIC_LABEL[intent.metric]} ב-${intent.days} הימים האחרונים.`;
      const total = sources.reduce((s, row) => s + row.total, 0);
      return [
        `מקורות ה${METRIC_LABEL[intent.metric]} העיקריים ב-${intent.days} הימים האחרונים:`,
        ...sources.slice(0, 5).map((row) => `• ${row.name} — ${fmt(intent.metric, row.total)} (${Math.round(row.total / total * 100)}%)`),
      ].join("\n") + caution(byDay(meals).size, intent.days);
    }

    case "patterns": {
      const meals = inRange(data, 30);
      const days = byDay(meals);
      if (days.size < 5) return `יש תיעוד ב-${days.size} ימים בלבד בחודש האחרון. כדי לזהות דפוסים צריך לפחות 5 ימים.`;
      const lines: string[] = [`דפוסים מ-${days.size} ימים מתועדים בחודש האחרון:`];
      const counts = new Map<string, number>();
      for (const meal of meals) counts.set(meal.name, (counts.get(meal.name) ?? 0) + 1);
      const [topName, topCount] = [...counts].sort((a, b) => b[1] - a[1])[0];
      if (topCount > 1) lines.push(`• הארוחה הנפוצה: ${topName} (${topCount} פעמים)`);
      const perType = new Map<string, number>();
      for (const meal of meals) perType.set(meal.type, (perType.get(meal.type) ?? 0) + meal.values.calories);
      const total = [...perType.values()].reduce((s, v) => s + v, 0);
      const [topType, topCal] = [...perType].sort((a, b) => b[1] - a[1])[0];
      if (total > 0) lines.push(`• ${Math.round(topCal / total * 100)}% מהקלוריות נאכלות בארוחת ${TYPE_LABEL[topType] ?? topType}`);
      const late = meals.filter((meal) => meal.hour >= 21).length;
      if (late > 0) lines.push(`• ${late} ארוחות נאכלו אחרי 21:00`);
      for (const m of ["protein", "fiber"] as Metric[]) {
        const { eligible, met } = goalStats(data, days, m);
        if (eligible >= 5) lines.push(`• יעד ה${METRIC_LABEL[m]} הושג ב-${met.length} מתוך ${eligible} ימים`);
      }
      return lines.join("\n") + caution(days.size, 30);
    }

    case "gaps": {
      const meals = inRange(data, 14);
      const days = byDay(meals);
      const missing: string[] = [];
      for (let i = 13; i >= 1; i--) {
        const day = addDays(data.today, -i);
        if (!days.has(day)) missing.push(short(day));
      }
      const lines: string[] = [];
      if (missing.length) lines.push(`• ימים ללא תיעוד בשבועיים האחרונים: ${missing.join(", ")}`);
      const past = [...days].filter(([day]) => day !== data.today).map(([, v]) => v.calories).sort((a, b) => a - b);
      if (past.length >= 5) {
        const median = past[Math.floor(past.length / 2)];
        for (const [day, v] of days) {
          if (day !== data.today && (v.calories > median * 1.6 || v.calories < median * 0.5)) {
            lines.push(`• ${short(day)}: ${fmt("calories", v.calories)}, רחוק מהחציון שלך (${fmt("calories", median)})`);
          }
        }
      }
      const items = meals.flatMap((meal) => meal.items);
      const estimated = items.filter((item) => item.estimated).length;
      if (estimated) lines.push(`• ${estimated} מתוך ${items.length} פריטים מבוססים על ערכים משוערים`);
      if (targetOn(data.targets, data.today, "calories") == null) lines.push("• לא הוגדרו יעדים אישיים");
      return lines.length ? lines.join("\n") : "לא מצאתי נתונים חסרים או חריגים בשבועיים האחרונים.";
    }

    case "suggest": {
      const eaten = byDay(data.meals.filter((meal) => meal.day === data.today)).get(data.today) ?? zero();
      const calTarget = targetOn(data.targets, data.today, "calories");
      if (calTarget == null) return "כדי להציע אפשרויות צריך קודם להגדיר יעדים אישיים.";
      const left = calTarget - eaten.calories;
      if (left < 50) return "הגעת ליעד הקלוריות שהגדרת להיום, ולכן אין לי הצעה שמתאימה לו.";
      const gap = (m: Metric) => {
        const t = targetOn(data.targets, data.today, m);
        return t == null ? 0 : Math.max(0, (t - eaten[m]) / t);
      };
      const focus = intent.metric && intent.metric !== "calories" ? intent.metric : (gap("fiber") > gap("protein") ? "fiber" : "protein");
      const excluded = data.excluded.map(normalizeHealthText).filter(Boolean);
      const options = data.foods
        .filter((food) => food.values.calories <= left && food.values[focus] > 0)
        .filter((food) => !excluded.some((word) => normalizeHealthText(food.name).includes(word)))
        .map((food) => ({ food, score: food.values[focus] / Math.max(food.values.calories, 50) * (food.favorite ? 1.5 : 1) * (1 + Math.min(food.uses, 10) / 20) }))
        .sort((a, b) => b.score - a.score)
        .slice(0, 3);
      if (options.length === 0) return "לא מצאתי בספרייה שלך מזון שמתאים למה שנשאר מהיעדים ולהעדפות שלך.";
      return [
        `נשארו ${fmt("calories", left)} מהיעד להיום. אפשרויות מהספרייה שלך עם דגש על ${METRIC_LABEL[focus]}:`,
        ...options.map(({ food }) => `• ${food.name} (${num(food.amount)} ${UNIT_LABEL[food.unit] ?? food.unit}) — ${fmt(focus, food.values[focus])} ${METRIC_LABEL[focus]}, ${fmt("calories", food.values.calories)}`),
      ].join("\n");
    }

    default:
      return HELP;
  }
}

// ---------- draft edits ----------

type Item = Record<string, unknown>;

export function findItem(items: Item[], food: string): number {
  const wanted = normalizeHealthText(food);
  const variants = [wanted, wanted.startsWith("ה") ? wanted.slice(1) : wanted].filter(Boolean);
  const names = items.map((item) => normalizeHealthText(String(item.name ?? "")));
  if (variants.length === 0) return items.length === 1 ? 0 : -1;
  const exact = names.findIndex((name) => variants.includes(name));
  if (exact >= 0) return exact;
  return names.findIndex((name) => variants.some((v) => name.includes(v) || v.includes(name)));
}

/** Sets the eaten amount. Returns null when the units cannot be converted. */
export function withAmount(
  item: Item,
  amount: number,
  unit: string | null,
  conversions: { food_item_id: string; from_unit: string; to_unit: string; factor: number }[],
): Item | null {
  const current = String(item.serving_unit);
  const serving = Number(item.serving_amount) || 1;
  if (!unit) {
    // A bare number on a gram item means grams; otherwise it counts servings.
    return current === "gram" || current === "ml"
      ? { ...item, quantity: amount / serving }
      : { ...item, quantity: amount };
  }
  if (unit === current) return { ...item, quantity: amount / serving };
  if (item.nutrition_source === "manual" || !item.food_item_id) return null;
  const base = String(item.base_serving_unit ?? current);
  const ok = unit === base || conversions.some((c) =>
    c.food_item_id === item.food_item_id &&
    ((c.from_unit === unit && c.to_unit === base) || (c.from_unit === base && c.to_unit === unit))
  );
  return ok ? { ...item, quantity: amount, serving_amount: 1, serving_unit: unit } : null;
}

/** Applies half/remove. Returns null for "add", which needs the resolver. */
export function correctItems(items: Item[], text: string): Item[] | null {
  const kind = correctionKind(text);
  if (kind === "add") return null;
  if (kind === "half") return items.map((item) => ({ ...item, quantity: Number(item.quantity ?? 1) * 0.5 }));
  if (kind === "remove") {
    const index = findItem(items, correctionTarget(text));
    if (index < 0) throw new Error("correction_not_found");
    const next = items.filter((_, i) => i !== index);
    if (next.length === 0) throw new Error("correction_removed_all");
    return next;
  }
  return items;
}
