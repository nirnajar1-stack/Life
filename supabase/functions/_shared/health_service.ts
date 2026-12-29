import { type GeminiCallResult, logGeminiCall, readGeminiConfig } from "./health_gemini.ts";
import { fillUnresolvedItems, geminiDraftItem, type GeminiFillStatus } from "./health_gemini_fill.ts";
import { callHealthRpc, type serviceClient } from "./health_http.ts";
import { resolveMealType } from "./health_meal_type.ts";
import { lookupBarcode, type Media, type Product, readImageWithGemini, type Row, transcribeWithGemini } from "./health_media.ts";
import {
  hasConversion,
  type ResolvedItem,
  resolveHealthText,
  type ResolverCatalog,
} from "./health_resolver.ts";

export type Admin = ReturnType<typeof serviceClient>;

/** Who is logging and through which channel. */
export type Channel = {
  admin: Admin;
  userId: string;
  source?: string;
  telegram?: { botId: string; chatId: string; messageId: string | null };
};

export function loadCatalog(ch: Channel): Promise<ResolverCatalog> {
  return callHealthRpc<ResolverCatalog>(ch.admin, "health_load_catalog", { p_user_id: ch.userId });
}

async function reserve(ch: Channel): Promise<boolean> {
  const config = readGeminiConfig();
  const reserved = await callHealthRpc<{ allowed?: boolean }>(ch.admin, "health_reserve_ai_call", {
    p_user_id: ch.userId,
    p_daily_limit: config.dailyLimit,
    p_monthly_limit: config.monthlyLimit,
  });
  return reserved.allowed === true;
}

async function logCall(ch: Channel, call: GeminiCallResult): Promise<void> {
  await callHealthRpc(ch.admin, "health_log_ai_call", {
    p_user_id: ch.userId,
    p_model: call.model,
    p_latency_ms: call.latencyMs,
    p_prompt_tokens: call.promptTokens,
    p_output_tokens: call.outputTokens,
    p_status: call.ok ? "ok" : "error",
    p_error_code: call.error,
  });
}

export function aiAvailable(): boolean {
  const config = readGeminiConfig();
  return config.enabled && (config.mock || Boolean(config.apiKey));
}

/** Runs one AI call under the shared quota. */
export async function withAi<T>(ch: Channel, run: () => Promise<{ call: GeminiCallResult; value: T }>): Promise<T> {
  const config = readGeminiConfig();
  if (!config.enabled) throw new Error("gemini_disabled");
  if (!aiAvailable()) throw new Error("gemini_unconfigured");
  if (!await reserve(ch)) throw new Error("gemini_rate_limited");
  const { call, value } = await run();
  logGeminiCall(call);
  await logCall(ch, call);
  if (!call.ok) throw new Error(call.error ?? "gemini_invalid");
  return value;
}

export async function fillItems(ch: Channel, items: ResolvedItem[], catalog: ResolverCatalog) {
  const filled = await fillUnresolvedItems(items, catalog, {
    config: readGeminiConfig(),
    reserve: () => reserve(ch),
  });
  for (const call of filled.calls) await logCall(ch, call);
  return filled;
}

function channelArgs(ch: Channel, source?: string): Row {
  return {
    p_source: source ?? ch.source ?? "manual",
    p_telegram_bot_id: ch.telegram?.botId ?? null,
    p_telegram_chat_id: ch.telegram?.chatId ?? null,
    p_telegram_message_id: ch.telegram?.messageId ?? null,
  };
}

export function createDraft(ch: Channel, input: {
  name: string;
  items: unknown[];
  eatenAt: Date;
  mealType?: string | null;
  packageMealType?: string | null;
  packageId?: string | null;
  rawText?: string | null;
  confidence?: number | null;
  source?: string;
}): Promise<Row> {
  const meal = resolveMealType({
    userMealType: input.mealType,
    packageMealType: input.packageMealType,
    eatenAt: input.eatenAt,
  });
  return callHealthRpc<Row>(ch.admin, "health_create_draft", {
    p_user_id: ch.userId,
    p_name: input.name,
    p_meal_type: meal.mealType,
    p_meal_type_source: meal.mealTypeSource,
    p_eaten_at: input.eatenAt.toISOString(),
    p_raw_text: input.rawText ?? null,
    p_matched_package_id: input.packageId ?? null,
    p_confidence: input.confidence ?? null,
    p_items: input.items,
    ...channelArgs(ch, input.source),
  });
}

/** A readable meal name built from its items. */
export function mealTitle(items: Row[]): string {
  const names = [...new Set(items.map((item) => String(item.name ?? "").trim()).filter(Boolean))];
  return names.slice(0, 3).join(", ") + (names.length > 3 ? ` ועוד ${names.length - 3}` : "");
}

export async function draftFromText(ch: Channel, input: {
  text: string;
  rawText?: string;
  eatenAt: Date;
  mealType?: string | null;
}): Promise<{ draft: Row; gemini: GeminiFillStatus }> {
  const catalog = await loadCatalog(ch);
  const resolved = resolveHealthText(input.text, catalog);
  const filled = await fillItems(ch, resolved.items, catalog);
  const draft = await createDraft(ch, {
    name: resolved.matchedPackageId || filled.items.some((item) => !item.food_item_id && item.base_calories == null)
      ? resolved.name || input.text
      : mealTitle(filled.items as unknown as Row[]) || resolved.name || input.text,
    items: filled.items,
    eatenAt: input.eatenAt,
    mealType: input.mealType,
    packageMealType: resolved.packageMealType,
    packageId: resolved.matchedPackageId,
    rawText: input.rawText ?? input.text,
    confidence: resolved.confidence,
  });
  return { draft, gemini: filled.gemini };
}

export function readImage(ch: Channel, kind: "photo" | "label", media: Media, hint = "") {
  return withAi(ch, async () => {
    const call = await readImageWithGemini(kind, media, readGeminiConfig(), hint);
    return { call, value: call.items };
  });
}

export function transcribe(ch: Channel, media: Media): Promise<string> {
  return withAi(ch, async () => {
    const { call, text } = await transcribeWithGemini(media, readGeminiConfig());
    return { call, value: text };
  });
}

/** Library values win over a photo estimate for the same food. */
export function photoItems(items: Awaited<ReturnType<typeof readImage>>, catalog: ResolverCatalog): unknown[] {
  return items.map((item) => {
    const hit = resolveHealthText(item.name, catalog).items;
    const food = hit.length === 1 && hit[0].food_item_id
      ? catalog.foods.find((f) => f.id === hit[0].food_item_id)
      : undefined;
    if (!food) return geminiDraftItem(item, null, null);
    const eaten = item.quantity * item.serving_amount;
    if (hasConversion(catalog, food, item.serving_unit)) {
      return { ...hit[0], quantity: eaten, serving_amount: 1, serving_unit: item.serving_unit, reason: null };
    }
    if (item.estimated_weight_g && hasConversion(catalog, food, "gram")) {
      return { ...hit[0], quantity: item.estimated_weight_g, serving_amount: 1, serving_unit: "gram", reason: null };
    }
    return hit[0];
  });
}

export async function draftFromPhoto(ch: Channel, input: {
  media: Media;
  hint?: string;
  eatenAt: Date;
  mealType?: string | null;
}): Promise<Row> {
  const estimated = await readImage(ch, "photo", input.media, input.hint);
  const items = photoItems(estimated, await loadCatalog(ch)) as Row[];
  return await createDraft(ch, {
    name: mealTitle(items),
    items,
    eatenAt: input.eatenAt,
    mealType: input.mealType,
    rawText: input.hint || null,
    confidence: Math.min(...estimated.map((item) => item.confidence)),
    source: ch.telegram ? "telegram_image" : undefined,
  });
}

export async function findProduct(ch: Channel, barcode: string): Promise<Product | null> {
  if (!/^[0-9]{6,14}$/.test(barcode)) throw new Error("invalid_barcode");
  const { data, error } = await ch.admin.from("food_items").select("*")
    .eq("user_id", ch.userId).eq("barcode", barcode).eq("archived", false).limit(1);
  if (error) throw new Error(error.message);
  const food = data?.[0];
  if (!food) return await lookupBarcode(barcode);
  return {
    name: food.name,
    brand: food.brand,
    barcode,
    image_url: food.image_url,
    serving_amount: Number(food.serving_amount),
    serving_unit: food.serving_unit,
    default_amount: food.default_amount == null ? null : Number(food.default_amount),
    calories: Number(food.calories),
    protein_g: Number(food.protein_g),
    carbs_g: Number(food.carbs_g),
    fat_g: Number(food.fat_g),
    fiber_g: Number(food.fiber_g),
    origin: "library",
    food_item_id: food.id,
  };
}

export function draftFromMeal(ch: Channel, mealId: string, mode: "edit" | "duplicate", eatenAt?: Date): Promise<Row> {
  return callHealthRpc<Row>(ch.admin, "health_draft_from_meal", {
    p_user_id: ch.userId,
    p_meal_log_id: mealId,
    p_mode: mode,
    p_eaten_at: eatenAt?.toISOString() ?? null,
    ...channelArgs(ch),
  });
}

export function updateDraftItems(ch: Channel, draft: Row, items: unknown[]): Promise<Row> {
  return callHealthRpc<Row>(ch.admin, "health_update_draft", {
    p_user_id: ch.userId,
    p_draft_id: draft.id,
    p_name: draft.name,
    p_meal_type: null,
    p_meal_type_source: null,
    p_eaten_at: null,
    p_matched_package_id: draft.matched_package_id ?? null,
    p_confidence: draft.confidence ?? null,
    p_items: items,
  });
}
