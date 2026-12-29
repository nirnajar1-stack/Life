import {
  addDays,
  type AgentData,
  type AgentMeal,
  answer,
  correctItems,
  daysIn,
  findItem,
  HELP,
  type Intent,
  METRICS,
  metricIn,
  type Metric,
  type Nutrients,
  parseAgentIntent,
  withAmount,
} from "./health_agent.ts";
import { readGeminiConfig } from "./health_gemini.ts";
import { callHealthRpc } from "./health_http.ts";
import { jerusalemClockMinutes } from "./health_meal_type.ts";
import { geminiJson, type Row } from "./health_media.ts";
import { resolveHealthText } from "./health_resolver.ts";
import { aiAvailable, type Channel, draftFromMeal, draftFromText, fillItems, loadCatalog, updateDraftItems, withAi } from "./health_service.ts";
import { correctionTarget, extractMealContext } from "./health_telegram.ts";

export type AgentReply = { reply: string; draft?: Row; intent?: Intent };

export const jerusalemDay = (date: Date) =>
  new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Jerusalem", year: "numeric", month: "2-digit", day: "2-digit" }).format(date);

const values = (row: Row, prefix = "", scale = 1): Nutrients => ({
  calories: Number(row[`${prefix}calories`] ?? 0) * scale,
  protein: Number(row[`${prefix}protein_g`] ?? 0) * scale,
  fiber: Number(row[`${prefix}fiber_g`] ?? 0) * scale,
  carbs: Number(row[`${prefix}carbs_g`] ?? 0) * scale,
  fat: Number(row[`${prefix}fat_g`] ?? 0) * scale,
});

async function rows(query: PromiseLike<{ data: unknown; error: { message: string } | null }>): Promise<Row[]> {
  const { data, error } = await query;
  if (error) throw new Error(error.message);
  return (data ?? []) as Row[];
}

async function loadMeals(ch: Channel, from: string): Promise<AgentMeal[]> {
  const data = await rows(
    ch.admin.from("meal_logs").select("*, meal_log_items(*)").eq("user_id", ch.userId)
      .gte("eaten_on", from).order("eaten_at", { ascending: false }).limit(1000),
  );
  return data.reverse().map((row) => ({
    id: String(row.id),
    day: String(row.eaten_on),
    eatenAt: String(row.eaten_at),
    hour: Math.floor(jerusalemClockMinutes(new Date(String(row.eaten_at))) / 60),
    type: String(row.meal_type),
    name: String(row.name),
    values: values(row, "total_"),
    items: ((row.meal_log_items ?? []) as Row[]).map((item) => ({
      name: String(item.name_snapshot),
      foodId: (item.food_item_id as string | null) ?? null,
      estimated: item.estimated === true,
      values: values(item),
    })),
  }));
}

export async function loadAgentData(ch: Channel, now = new Date()): Promise<AgentData> {
  const today = jerusalemDay(now);
  const [meals, targets, foods, prefs] = await Promise.all([
    loadMeals(ch, addDays(today, -89)),
    rows(ch.admin.from("nutrition_targets").select("*").eq("user_id", ch.userId)),
    rows(ch.admin.from("food_items").select("*").eq("user_id", ch.userId).eq("archived", false)),
    rows(ch.admin.from("health_preferences").select("excluded_foods").eq("user_id", ch.userId)),
  ]);
  return {
    today,
    meals,
    targets: targets.map((t) => ({
      from: String(t.effective_from),
      values: {
        calories: Number(t.calories_target), protein: Number(t.protein_target_g), fiber: Number(t.fiber_target_g),
        carbs: Number(t.carbs_target_g), fat: Number(t.fat_target_g),
      },
    })),
    foods: foods.map((f) => {
      const base = Number(f.serving_amount);
      const amount = f.default_amount == null ? base : Number(f.default_amount);
      return {
        id: String(f.id), name: String(f.name), amount, unit: String(f.serving_unit),
        favorite: f.is_favorite === true, uses: Number(f.usage_count ?? 0), values: values(f, "", amount / base),
      };
    }),
    excluded: (prefs[0]?.excluded_foods as string[] | undefined) ?? [],
  };
}

const KINDS = ["status", "summary", "goal_days", "sources", "patterns", "gaps", "suggest", "log", "medical", "unknown"];

/** Maps a classifier result to a read-only or logging intent. */
export function intentFromModel(out: Row, text: string): Intent {
  const metric = METRICS.includes(out.metric as Metric) ? out.metric as Metric : null;
  const days = Math.min(90, Math.max(2, Math.round(Number(out.days) || 7)));
  switch (out.kind) {
    case "status": return { kind: "status", metric, offset: out.yesterday === true ? 1 : 0 };
    case "summary": return { kind: "summary", days, metric };
    case "goal_days": return { kind: "goal_days", metric: metric ?? "calories", days };
    case "sources": return { kind: "sources", metric: metric ?? "protein", days };
    case "suggest": return { kind: "suggest", metric };
    case "patterns": case "gaps": case "medical": return { kind: out.kind };
    case "log": return { kind: "log", text };
    default: return { kind: "unknown" };
  }
}

async function classify(ch: Channel, text: string, previous: Intent | null): Promise<Intent> {
  const config = readGeminiConfig();
  if (!aiAvailable() || config.mock) return { kind: "unknown" };
  try {
    const out = await withAi(ch, async () => {
      const { call, payload } = await geminiJson(
        config,
        "סווג בקשה לעוזר תזונה. status=מצב יומי, summary=סיכום תקופה, goal_days=ימים שבהם הושג יעד, sources=מקורות של רכיב, patterns=הרגלים, gaps=נתונים חסרים, suggest=הצעת מזון, log=תיאור מזון שנאכל, medical=שאלה רפואית. אחרת unknown.",
        [{ text: `בקשה: ${text.slice(0, 300)}${previous ? `\nהבקשה הקודמת: ${JSON.stringify(previous)}` : ""}` }],
        {
          type: "object",
          properties: {
            kind: { type: "string", enum: KINDS },
            metric: { type: "string", enum: [...METRICS, "none"] },
            days: { type: "number" },
            yesterday: { type: "boolean" },
          },
          required: ["kind"],
        },
      );
      return { call, value: payload ?? {} };
    });
    return intentFromModel(out, text);
  } catch {
    return { kind: "unknown" };
  }
}

/** Short follow-ups such as "ומה עם סיבים?" or "אתמול?" reuse the previous question. */
export function followUp(text: string, previous: Intent | null, metric: Metric | null): Intent | null {
  const t = text.trim().replace(/[?!.]+$/, "");
  if (!previous || t.length > 40) return null;
  const bare = /^(ה?חלבון|ה?סיבים|ה?פחמימות|ה?שומן|ה?קלוריות|היום|אתמול|(ב|ל)?(ה)?(שבוע|שבועיים|חודש)( האחרון)?)$/.test(t);
  if (!bare && !/^(ו|אז |מה עם |מה לגבי |לגבי |גם )/.test(t)) return null;
  const asked = parseAgentIntent(t);
  if (["log", "correct", "repeat", "set_amount", "medical"].includes(asked.kind)) return null;
  const span = daysIn(t, 0);
  const offset = /אתמול/.test(t) ? 1 : /היום/.test(t) ? 0 : null;
  if (!metric && !span && offset == null) return null;
  switch (previous.kind) {
    case "status":
      return span
        ? { kind: "summary", days: span, metric: metric ?? previous.metric }
        : { kind: "status", metric: metric ?? previous.metric, offset: offset ?? previous.offset };
    case "summary":
      if (offset != null) return { kind: "status", metric: metric ?? previous.metric, offset };
      return { ...previous, metric: metric ?? previous.metric, days: span || previous.days };
    case "goal_days": case "sources":
      return { ...previous, metric: metric ?? previous.metric, days: span || previous.days };
    case "suggest": return { kind: "suggest", metric: metric ?? previous.metric };
    default: return null;
  }
}

export async function applyCorrection(ch: Channel, draft: Row, text: string): Promise<Row> {
  const items = (draft.items ?? []) as Row[];
  let next = correctItems(items, text);
  if (!next) {
    const catalog = await loadCatalog(ch);
    const filled = await fillItems(ch, resolveHealthText(correctionTarget(text), catalog).items, catalog);
    next = [...items, ...filled.items];
  }
  return await updateDraftItems(ch, draft, next);
}

async function openDraft(ch: Channel, id: string | null): Promise<Row | null> {
  if (!id) return null;
  const draft = await callHealthRpc<Row | null>(ch.admin, "health_read_draft", { p_user_id: ch.userId, p_draft_id: id });
  return draft?.status === "open" ? draft : null;
}

export async function runAgent(
  ch: Channel,
  text: string,
  context: { draftId?: string | null; previous?: Intent | null; intent?: Intent } = {},
  now = new Date(),
): Promise<AgentReply> {
  const prior = context.previous;
  const previous = prior
    ? intentFromModel({ ...prior, yesterday: "offset" in prior && prior.offset === 1 }, "")
    : null;
  let intent = context.intent ?? followUp(text, previous, metricIn(text)) ?? parseAgentIntent(text);
  if (intent.kind === "unknown") intent = await classify(ch, text, previous);
  const today = jerusalemDay(now);

  switch (intent.kind) {
    case "unknown":
      return { reply: `לא בטוח שהבנתי.\n${HELP}` };
    case "help":
    case "medical":
      return { reply: answer(intent, { today, meals: [], targets: [], foods: [], excluded: [] }) };

    case "log": {
      const ctx = extractMealContext(intent.text, now);
      const { draft } = await draftFromText(ch, { text: ctx.foodText || intent.text, rawText: intent.text, eatenAt: ctx.eatenAt });
      return { reply: "הכנתי טיוטה. אפשר לבדוק, לתקן ולאשר.", draft };
    }

    case "correct": {
      const draft = await openDraft(ch, context.draftId ?? null);
      if (!draft) {
        if (/^(תוסיף|הוסף|תוסיפי)/.test(intent.text)) {
          return await runAgent(ch, text, { intent: { kind: "log", text: correctionTarget(intent.text) } }, now);
        }
        return { reply: "אין טיוטה פתוחה בשיחה. כדי לתקן ארוחה שמורה כתוב למשל: תתקן את כמות האורז בארוחה האחרונה ל-200 גרם." };
      }
      try {
        return { reply: "עדכנתי את הטיוטה.", draft: await applyCorrection(ch, draft, intent.text) };
      } catch (error) {
        const code = error instanceof Error ? error.message : "";
        if (code === "correction_removed_all") return { reply: "זה הפריט היחיד בטיוטה. אפשר לבטל את הטיוטה כולה." };
        if (code === "correction_not_found") return { reply: "לא מצאתי את הפריט הזה בטיוטה." };
        throw error;
      }
    }

    case "repeat": {
      const meals = await loadMeals(ch, addDays(today, -30));
      const day = intent.offset == null ? null : addDays(today, -intent.offset);
      const type = intent.type;
      const meal = meals.filter((m) => (!day || m.day === day) && (!type || m.type === type)).at(-1);
      if (!meal) return { reply: "לא מצאתי ארוחה מתועדת שמתאימה לבקשה." };
      return { reply: `הכנתי טיוטה לפי "${meal.name}".`, draft: await draftFromMeal(ch, meal.id, "duplicate", now) };
    }

    case "set_amount": {
      const catalog = await loadCatalog(ch);
      let draft = intent.last ? null : await openDraft(ch, context.draftId ?? null);
      let created = false;
      if (!draft) {
        const last = (await loadMeals(ch, addDays(today, -30))).at(-1);
        if (!last) return { reply: "לא מצאתי ארוחה אחרונה לתיקון." };
        if (findItem(last.items.map((item) => ({ name: item.name })), intent.food) < 0) {
          return { reply: `לא מצאתי "${intent.food}" בארוחה האחרונה ("${last.name}").` };
        }
        const pending = await rows(ch.admin.from("meal_drafts").select("id").eq("user_id", ch.userId)
          .eq("replaces_meal_log_id", last.id).eq("status", "open").limit(1));
        draft = await draftFromMeal(ch, last.id, "edit");
        created = pending.length === 0;
      }
      const items = [...(draft.items ?? []) as Row[]];
      const index = findItem(items, intent.food);
      const next = index < 0 ? null : withAmount(items[index], intent.amount, intent.unit, catalog.conversions);
      if (!next) {
        if (created) await callHealthRpc(ch.admin, "health_discard_draft", { p_user_id: ch.userId, p_draft_id: draft.id });
        return {
          reply: index < 0
            ? `לא מצאתי "${intent.food}" בארוחה.`
            : `אין המרת יחידות מתאימה עבור ${items[index].name}. אפשר להגדיר המרה בספרייה.`,
        };
      }
      items[index] = next;
      return {
        reply: draft.replaces_meal_log_id
          ? "הכנתי תיקון לארוחה השמורה. השינוי יישמר רק אחרי אישור."
          : "עדכנתי את הכמות בטיוטה.",
        draft: await updateDraftItems(ch, draft, items),
      };
    }

    default:
      return { reply: answer(intent, await loadAgentData(ch, now)), intent };
  }
}
