import { normalizeHealthText } from "./health_normalize.ts";

export const GEMINI_UNITS = ["unit", "gram", "ml", "cup", "slice", "scoop"] as const;
export type GeminiUnit = typeof GEMINI_UNITS[number];

export type GeminiItem = {
  name: string;
  brand: string | null;
  quantity: number;
  serving_amount: number;
  serving_unit: GeminiUnit;
  estimated_weight_g: number | null;
  base_calories: number | null;
  base_protein_g: number | null;
  base_carbs_g: number | null;
  base_fat_g: number | null;
  base_fiber_g: number | null;
  estimated: true;
  confidence: number;
  assumptions: string[];
  nutrition_source: "ai_estimate";
  needs_review: boolean;
};

export type GeminiConfig = {
  enabled: boolean;
  model: string;
  apiKey: string;
  timeoutMs: number;
  maxInputChars: number;
  maxItems: number;
  maxOutputTokens: number;
  dailyLimit: number;
  monthlyLimit: number;
  mock: boolean;
};

export type GeminiCallResult = {
  ok: boolean;
  items: GeminiItem[];
  model: string;
  latencyMs: number;
  promptTokens: number | null;
  outputTokens: number | null;
  error: string | null;
};

const UNIT_ALIASES: Record<string, GeminiUnit> = {
  unit: "unit",
  gram: "gram",
  g: "gram",
  ml: "ml",
  cup: "cup",
  slice: "slice",
  scoop: "scoop",
};

export function readGeminiConfig(env: { get(name: string): string | undefined } = Deno.env): GeminiConfig {
  const model = (env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite").trim() || "gemini-3.5-flash-lite";
  return {
    enabled: (env.get("GEMINI_ENABLED") ?? "true").toLowerCase() !== "false",
    model,
    apiKey: env.get("GEMINI_API_KEY") ?? "",
    timeoutMs: positiveInt(env.get("GEMINI_TIMEOUT_MS"), 8000),
    maxInputChars: positiveInt(env.get("GEMINI_MAX_INPUT_CHARS"), 500),
    maxItems: positiveInt(env.get("GEMINI_MAX_ITEMS"), 12),
    maxOutputTokens: positiveInt(env.get("GEMINI_MAX_OUTPUT_TOKENS"), 1024),
    dailyLimit: positiveInt(env.get("GEMINI_DAILY_LIMIT"), 40),
    monthlyLimit: positiveInt(env.get("GEMINI_MONTHLY_LIMIT"), 400),
    mock: (env.get("HEALTH_GEMINI_MOCK") ?? "") === "1",
  };
}

function positiveInt(raw: string | undefined, fallback: number): number {
  const value = Number(raw);
  return Number.isInteger(value) && value > 0 ? value : fallback;
}

function asNumber(value: unknown): number | null {
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (typeof value === "string" && value.trim() !== "" && Number.isFinite(Number(value))) {
    return Number(value);
  }
  return null;
}

function asNullableNonNegative(value: unknown): number | null | undefined {
  if (value == null) return null;
  const parsed = asNumber(value);
  if (parsed == null || parsed < 0) return undefined;
  return parsed;
}

export function validateGeminiItems(payload: unknown, maxItems: number): GeminiItem[] {
  if (payload == null || typeof payload !== "object" || Array.isArray(payload)) {
    throw new Error("invalid_gemini_payload");
  }
  const items = (payload as { items?: unknown }).items;
  if (!Array.isArray(items) || items.length === 0 || items.length > maxItems) {
    throw new Error("invalid_gemini_items");
  }
  return items.map((raw) => validateGeminiItem(raw));
}

function validateGeminiItem(raw: unknown): GeminiItem {
  if (raw == null || typeof raw !== "object" || Array.isArray(raw)) {
    throw new Error("invalid_gemini_item");
  }
  const item = raw as Record<string, unknown>;
  const name = typeof item.name === "string" ? item.name.trim() : "";
  if (!name || name.length > 80) throw new Error("invalid_gemini_name");
  const brand = item.brand == null || item.brand === ""
    ? null
    : (typeof item.brand === "string" ? item.brand.trim().slice(0, 80) : null);
  if (item.brand != null && item.brand !== "" && brand == null) throw new Error("invalid_gemini_brand");

  const quantity = asNumber(item.quantity);
  const servingAmount = asNumber(item.serving_amount);
  if (quantity == null || !(quantity > 0) || quantity > 10000) throw new Error("invalid_gemini_quantity");
  if (servingAmount == null || !(servingAmount > 0) || servingAmount > 10000) {
    throw new Error("invalid_gemini_serving");
  }
  const unitRaw = typeof item.serving_unit === "string" ? item.serving_unit.trim().toLowerCase() : "";
  const servingUnit = UNIT_ALIASES[unitRaw];
  if (!servingUnit) throw new Error("invalid_gemini_unit");

  const weight = asNullableNonNegative(item.estimated_weight_g);
  const calories = asNullableNonNegative(item.base_calories ?? item.calories);
  const protein = asNullableNonNegative(item.base_protein_g ?? item.protein_g);
  const carbs = asNullableNonNegative(item.base_carbs_g ?? item.carbs_g);
  const fat = asNullableNonNegative(item.base_fat_g ?? item.fat_g);
  const fiber = asNullableNonNegative(item.base_fiber_g ?? item.fiber_g);
  if ([weight, calories, protein, carbs, fat, fiber].some((value) => value === undefined)) {
    throw new Error("invalid_gemini_nutrient");
  }
  if ((calories ?? 0) > 5000 || (protein ?? 0) > 500 || (carbs ?? 0) > 500 || (fat ?? 0) > 500 || (fiber ?? 0) > 200) {
    throw new Error("gemini_nutrient_out_of_range");
  }

  const confidence = asNumber(item.confidence);
  if (confidence == null || confidence < 0 || confidence > 1) throw new Error("invalid_gemini_confidence");
  const assumptions = Array.isArray(item.assumptions)
    ? item.assumptions.filter((entry): entry is string => typeof entry === "string").map((entry) => entry.trim()).filter(Boolean).slice(0, 6)
    : [];
  const missing = [calories, protein, carbs, fat, fiber].some((value) => value == null);
  const needsReview = item.needs_review === true || missing;
  const source = item.nutrition_source;
  if (source != null && source !== "ai_estimate") throw new Error("invalid_nutrition_source");

  return {
    name,
    brand,
    quantity,
    serving_amount: servingAmount,
    serving_unit: servingUnit,
    estimated_weight_g: weight ?? null,
    base_calories: calories ?? null,
    base_protein_g: protein ?? null,
    base_carbs_g: carbs ?? null,
    base_fat_g: fat ?? null,
    base_fiber_g: fiber ?? null,
    estimated: true,
    confidence,
    assumptions,
    nutrition_source: "ai_estimate",
    needs_review: needsReview,
  };
}

export function mockGeminiItems(text: string): GeminiItem[] {
  const normalized = normalizeHealthText(text);
  if (normalized.includes("fail")) throw new Error("gemini_mock_failure");
  if (normalized.includes("חביתה") || normalized.includes("ביצ")) {
    return validateGeminiItems({
      items: [{
        name: text.trim().slice(0, 80) || "חביתה",
        brand: null,
        quantity: 1,
        serving_amount: 2,
        serving_unit: "unit",
        estimated_weight_g: 120,
        base_calories: 180,
        base_protein_g: 12,
        base_carbs_g: 1,
        base_fat_g: 14,
        base_fiber_g: 0,
        estimated: true,
        confidence: 0.7,
        assumptions: ["מנת בסיס של שתי ביצים"],
        nutrition_source: "ai_estimate",
        needs_review: false,
      }],
    }, 12);
  }
  if (normalized.includes("לא ידוע")) {
    return validateGeminiItems({
      items: [{
        name: text.trim().slice(0, 80) || "מזון לא ידוע",
        brand: null,
        quantity: 1,
        serving_amount: 1,
        serving_unit: "unit",
        estimated_weight_g: null,
        base_calories: null,
        base_protein_g: null,
        base_carbs_g: null,
        base_fat_g: null,
        base_fiber_g: null,
        estimated: true,
        confidence: 0.2,
        assumptions: ["אין הערכה סבירה"],
        nutrition_source: "ai_estimate",
        needs_review: true,
      }],
    }, 12);
  }
  return validateGeminiItems({
    items: [{
      name: text.trim().slice(0, 80) || "מזון",
      brand: null,
      quantity: 1,
      serving_amount: 100,
      serving_unit: "gram",
      estimated_weight_g: 100,
      base_calories: 120,
      base_protein_g: 4,
      base_carbs_g: 20,
      base_fat_g: 2,
      base_fiber_g: 1,
      estimated: true,
      confidence: 0.55,
      assumptions: ["ערכים ל־100 גרם"],
      nutrition_source: "ai_estimate",
      needs_review: false,
    }],
  }, 12);
}

const RESPONSE_SCHEMA = {
  type: "object",
  properties: {
    items: {
      type: "array",
      items: {
        type: "object",
        properties: {
          name: { type: "string" },
          brand: { type: "string", nullable: true },
          quantity: { type: "number" },
          serving_amount: { type: "number" },
          serving_unit: { type: "string", enum: [...GEMINI_UNITS] },
          estimated_weight_g: { type: "number", nullable: true },
          base_calories: { type: "number", nullable: true },
          base_protein_g: { type: "number", nullable: true },
          base_carbs_g: { type: "number", nullable: true },
          base_fat_g: { type: "number", nullable: true },
          base_fiber_g: { type: "number", nullable: true },
          estimated: { type: "boolean" },
          confidence: { type: "number" },
          assumptions: { type: "array", items: { type: "string" } },
          nutrition_source: { type: "string", enum: ["ai_estimate"] },
          needs_review: { type: "boolean" },
        },
        required: [
          "name", "quantity", "serving_amount", "serving_unit",
          "base_calories", "base_protein_g", "base_carbs_g", "base_fat_g", "base_fiber_g",
          "estimated", "confidence", "assumptions", "nutrition_source", "needs_review",
        ],
      },
    },
  },
  required: ["items"],
};

export async function estimateMealWithGemini(
  text: string,
  config: GeminiConfig,
  fetchImpl: typeof fetch = fetch,
): Promise<GeminiCallResult> {
  const started = Date.now();
  const model = config.model;
  if (!config.enabled) {
    return emptyResult(model, started, "gemini_disabled");
  }
  const clipped = text.trim().slice(0, config.maxInputChars);
  if (!clipped) return emptyResult(model, started, "empty_text");

  if (config.mock) {
    try {
      const items = mockGeminiItems(clipped);
      return {
        ok: true,
        items,
        model: "mock",
        latencyMs: Date.now() - started,
        promptTokens: 0,
        outputTokens: 0,
        error: null,
      };
    } catch (error) {
      return emptyResult("mock", started, error instanceof Error ? error.message : "gemini_mock_failure");
    }
  }

  if (!config.apiKey) return emptyResult(model, started, "gemini_unconfigured");

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), config.timeoutMs);
  try {
    const response = await fetchImpl(
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": config.apiKey,
        },
        signal: controller.signal,
        body: JSON.stringify({
          systemInstruction: {
            parts: [{
              text: "Parse one meal fragment into foods. base_* values describe serving_amount of serving_unit. Use null and needs_review when a value cannot be estimated. nutrition_source must be ai_estimate. Do not claim a value was verified.",
            }],
          },
          contents: [{ role: "user", parts: [{ text: clipped }] }],
          generationConfig: {
            responseMimeType: "application/json",
            responseSchema: RESPONSE_SCHEMA,
            maxOutputTokens: config.maxOutputTokens,
            temperature: 0.2,
          },
        }),
      },
    );
    const payload = await response.json();
    const latencyMs = Date.now() - started;
    if (response.status === 429) {
      return { ok: false, items: [], model, latencyMs, promptTokens: null, outputTokens: null, error: "gemini_quota" };
    }
    if (!response.ok) {
      return {
        ok: false,
        items: [],
        model,
        latencyMs,
        promptTokens: null,
        outputTokens: null,
        error: `gemini_http_${response.status}`,
      };
    }
    const textOut = payload?.candidates?.[0]?.content?.parts?.[0]?.text;
    const parsed = typeof textOut === "string" ? JSON.parse(textOut) : null;
    const items = validateGeminiItems(parsed, config.maxItems);
    return {
      ok: true,
      items,
      model,
      latencyMs,
      promptTokens: numberOrNull(payload?.usageMetadata?.promptTokenCount),
      outputTokens: numberOrNull(payload?.usageMetadata?.candidatesTokenCount),
      error: null,
    };
  } catch (error) {
    const aborted = error instanceof Error && error.name === "AbortError";
    return emptyResult(model, started, aborted ? "gemini_timeout" : "gemini_invalid");
  } finally {
    clearTimeout(timer);
  }
}

function numberOrNull(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function emptyResult(model: string, started: number, error: string): GeminiCallResult {
  return {
    ok: false,
    items: [],
    model,
    latencyMs: Date.now() - started,
    promptTokens: null,
    outputTokens: null,
    error,
  };
}

export function logGeminiCall(result: GeminiCallResult): void {
  console.log(JSON.stringify({
    event: "health_gemini",
    model: result.model,
    latency_ms: result.latencyMs,
    prompt_tokens: result.promptTokens,
    output_tokens: result.outputTokens,
    status: result.ok ? "ok" : "error",
    error: result.error,
    item_count: result.items.length,
  }));
}
