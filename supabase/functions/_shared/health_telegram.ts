import { normalizeHealthText } from "./health_normalize.ts";

export type TelegramIntent =
  | { kind: "help" }
  | { kind: "today" }
  | { kind: "week" }
  | { kind: "packages" }
  | { kind: "link"; code: string }
  | { kind: "add_package"; name: string }
  | { kind: "confirm" }
  | { kind: "discard" }
  | { kind: "correct"; text: string }
  | { kind: "meal"; text: string };

export type MealContext = {
  foodText: string;
  eatenAt: Date;
  mentionedTime: boolean;
};

const UNIT_LABEL: Record<string, string> = {
  unit: "יחידה",
  gram: "גרם",
  ml: "מ״ל",
  cup: "כוס",
  slice: "פרוסה",
  scoop: "סקופ",
};

export function parseTelegramIntent(raw: string): TelegramIntent {
  const text = raw.trim();
  const normalized = normalizeHealthText(text);
  if (!normalized) return { kind: "help" };

  if (normalized === "help" || normalized === "/help" || text === "/help" || normalized === "עזרה") {
    return { kind: "help" };
  }
  if (text === "/today" || normalized === "today" || normalized === normalizeHealthText("מה אכלתי היום")) {
    return { kind: "today" };
  }
  if (
    text === "/week" ||
    normalized === "week" ||
    normalized.includes(normalizeHealthText("כמה חלבון אכלתי השבוע")) ||
    normalized === normalizeHealthText("סיכום השבוע")
  ) {
    return { kind: "week" };
  }
  if (
    text === "/packages" ||
    normalized === "packages" ||
    normalized.includes(normalizeHealthText("אילו חבילות")) ||
    normalized.includes(normalizeHealthText("חבילות שמורות"))
  ) {
    return { kind: "packages" };
  }

  const link = text.match(/^\/?link\s+([A-Za-z0-9]{8})$/i) ??
    text.match(/^([A-Za-z0-9]{8})$/);
  if (link) return { kind: "link", code: link[1].toUpperCase() };

  const packageMatch = text.match(/^(?:תוסיף|הוסף|תוסיפי)\s+(?:את\s+)?(?:ה)?חבילת\s+(.+)$/) ??
    text.match(/^(?:תוסיף|הוסף)\s+(?:את\s+)?חבילה\s+(.+)$/);
  if (packageMatch) return { kind: "add_package", name: packageMatch[1].trim() };

  if (normalized === "אשר" || normalized === "מאשר" || text === "/confirm") {
    return { kind: "confirm" };
  }
  if (normalized === "בטל" || normalized === "בטלי" || text === "/cancel") {
    return { kind: "discard" };
  }

  if (
    /^(תוסיף|הוסף|תוסיפי)\s+/.test(text) ||
    /^(בעצמ|בעצם)\s+/.test(text) ||
    /^(בלי|ללא|תוריד|תסיר|הורד)\s+/.test(text) ||
    normalized.includes("חצי מנה")
  ) {
    return { kind: "correct", text };
  }

  return { kind: "meal", text };
}

export function stripMealLead(text: string): string {
  return text
    .replace(/^(אכלתי|שתיתי|אכלנו|שתינו)\s+/u, "")
    .trim();
}

function jerusalemParts(date: Date): { year: number; month: number; day: number; hour: number; minute: number } {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Jerusalem",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(date);
  const read = (type: string) => Number(parts.find((part) => part.type === type)?.value ?? "0");
  return {
    year: read("year"),
    month: read("month"),
    day: read("day"),
    hour: read("hour"),
    minute: read("minute"),
  };
}

export function jerusalemDate(year: number, month: number, day: number, hour: number, minute: number): Date {
  const guess = new Date(Date.UTC(year, month - 1, day, hour - 2, minute));
  const parts = jerusalemParts(guess);
  const wanted = Date.UTC(year, month - 1, day, hour, minute);
  const got = Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour, parts.minute);
  return new Date(guess.getTime() + (wanted - got));
}

export function extractMealContext(raw: string, now = new Date()): MealContext {
  let text = raw.trim();
  const parts = jerusalemParts(now);
  let year = parts.year;
  let month = parts.month;
  let day = parts.day;
  let hour = parts.hour;
  let minute = parts.minute;
  let mentionedTime = false;

  if (/(^|\s)אתמול(\s|$)/.test(text)) {
    const yesterday = new Date(Date.UTC(year, month - 1, day) - 24 * 60 * 60 * 1000);
    year = yesterday.getUTCFullYear();
    month = yesterday.getUTCMonth() + 1;
    day = yesterday.getUTCDate();
    text = text.replace(/אתמול/g, " ");
    mentionedTime = true;
    hour = 12;
    minute = 0;
  } else if (/(^|\s)היום(\s|$)/.test(text)) {
    text = text.replace(/היום/g, " ");
    mentionedTime = true;
  }

  const clock = text.match(/(?:בשעה|ב־|ב-)\s*(\d{1,2})(?::(\d{2}))?/);
  if (clock) {
    hour = Number(clock[1]);
    minute = clock[2] ? Number(clock[2]) : 0;
    if (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
      text = text.replace(clock[0], " ");
      mentionedTime = true;
    }
  } else if (/בבוקר/.test(text)) {
    hour = 8;
    minute = 0;
    text = text.replace(/בבוקר/g, " ");
    mentionedTime = true;
  } else if (/בצהריים|בצהרים/.test(text)) {
    hour = 13;
    minute = 0;
    text = text.replace(/בצהריים|בצהרים/g, " ");
    mentionedTime = true;
  } else if (/בערב/.test(text)) {
    hour = 19;
    minute = 0;
    text = text.replace(/בערב/g, " ");
    mentionedTime = true;
  } else if (/בלילה/.test(text)) {
    hour = 22;
    minute = 0;
    text = text.replace(/בלילה/g, " ");
    mentionedTime = true;
  }

  const foodText = stripMealLead(text.replace(/[.?!,;:]+/g, " ").replace(/\s+/g, " ").trim());
  return {
    foodText,
    eatenAt: mentionedTime ? jerusalemDate(year, month, day, hour, minute) : now,
    mentionedTime,
  };
}

export function formatQuantity(item: {
  quantity?: unknown;
  serving_amount?: unknown;
  serving_unit?: unknown;
}): string {
  const quantity = Number(item.quantity ?? 1);
  const serving = Number(item.serving_amount ?? 1);
  const unit = UNIT_LABEL[String(item.serving_unit ?? "unit")] ?? String(item.serving_unit ?? "");
  const servingLabel = `${trimNumber(serving)} ${unit}`.trim();
  if (quantity === 1) return servingLabel;
  return `${trimNumber(quantity)} מנות של ${servingLabel}`;
}

function trimNumber(value: number): string {
  if (!Number.isFinite(value)) return "0";
  return Number.isInteger(value) ? String(value) : String(Math.round(value * 100) / 100);
}

export function formatDraftMessage(draft: Record<string, unknown>): string {
  const items = Array.isArray(draft.items) ? draft.items as Array<Record<string, unknown>> : [];
  const lines = items.map((item) => {
    const calories = item.calories == null ? "חסר" : `${Math.round(Number(item.calories))} קק״ל`;
    const protein = item.protein_g == null ? "" : `, ${trimNumber(Number(item.protein_g))} ג׳ חלבון`;
    return `• ${item.name}: ${formatQuantity(item)} — ${calories}${protein}`;
  });
  const block = draft.can_commit === true
    ? "לאשר שמירה?"
    : `עדיין אי אפשר לשמור: ${blockLabel(String(draft.block_reason ?? ""))}`;
  return [`טיוטה: ${draft.name}`, ...lines, block].join("\n");
}

export function blockLabel(reason: string): string {
  switch (reason) {
    case "ambiguous_match":
      return "יש התאמה לא ודאית";
    case "missing_unit_conversion":
      return "חסרה המרת יחידה";
    case "food_unavailable":
      return "המזון אינו זמין";
    case "needs_review":
      return "יש ערך שדורש בדיקה";
    default:
      return "יש פריט שלא זוהה";
  }
}

export function helpText(): string {
  return [
    "Life Health",
    "אפשר לכתוב ארוחה, למשל: אכלתי בננה.",
    "אפשר לתקן: תוסיף עוד בננה. בעצם אכלתי חצי מנה.",
    "השמירה קורית רק אחרי אישור.",
    "אפשר לשלוח הקלטה קולית או תמונה של ארוחה.",
    "אפשר לשאול: איך אני ביחס ליעד החלבון? תוסיף את אותה ארוחת בוקר כמו אתמול.",
    "/today סיכום יומי",
    "/week סיכום השבוע",
    "/packages חבילות שמורות",
    "/help ההסבר הזה",
  ].join("\n");
}

export function correctionKind(text: string): "add" | "half" | "remove" | "unknown" {
  const normalized = normalizeHealthText(text);
  if (normalized.includes("חצי מנה") || normalized.startsWith("בעצמ")) return "half";
  if (/^(בלי|ללא|תוריד|תסיר|הורד)\s+/.test(text.trim())) return "remove";
  if (/^(תוסיף|הוסף|תוסיפי)\s+/.test(text.trim())) return "add";
  return "unknown";
}

export function correctionTarget(text: string): string {
  return text
    .replace(/^(תוסיף|הוסף|תוסיפי|בלי|ללא|תוריד|תסיר|הורד)\s+/u, "")
    .replace(/^(עוד|את)\s+/u, "")
    .replace(/[.?!,;:]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

export function secretsMatch(expected: string, actual: string | null): boolean {
  if (!expected || !actual) return false;
  const left = new TextEncoder().encode(expected);
  const right = new TextEncoder().encode(actual);
  if (left.length !== right.length) return false;
  let diff = 0;
  for (let i = 0; i < left.length; i++) diff |= left[i] ^ right[i];
  return diff === 0;
}
