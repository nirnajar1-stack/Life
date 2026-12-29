import {
  estimateMealWithGemini,
  logGeminiCall,
  readGeminiConfig,
  type GeminiCallResult,
  type GeminiConfig,
  type GeminiItem,
  type GeminiKnownItem,
} from "./health_gemini.ts";
import { normalizeHealthText } from "./health_normalize.ts";
import {
  resolveHealthText,
  unresolvedFragments,
  type ResolvedItem,
  type ResolverCatalog,
} from "./health_resolver.ts";

export type GeminiFillStatus = {
  attempted: boolean;
  ok: boolean;
  error: string | null;
  model: string | null;
};

export type GeminiFillResult = {
  items: ResolvedItem[];
  gemini: GeminiFillStatus;
  calls: GeminiCallResult[];
};

type DraftItemPayload = Record<string, unknown>;

function catalogItemFromName(
  name: string,
  quantity: number,
  servingUnit: string | null,
  catalog: ResolverCatalog,
): ResolvedItem | null {
  const resolved = resolveHealthText(name, catalog);
  if (resolved.items.length !== 1) return null;
  const item = resolved.items[0];
  if (!item.food_item_id || item.reason === "ambiguous_match") return null;
  return {
    ...item,
    quantity: quantity > 0 ? quantity : item.quantity,
    serving_unit: servingUnit ?? item.serving_unit,
    serving_amount: servingUnit && servingUnit !== item.serving_unit ? 1 : item.serving_amount,
  };
}

export function geminiDraftItem(item: GeminiItem, sourceQuantity: number | null, sourceUnit: string | null): DraftItemPayload {
  const quantity = sourceQuantity && sourceQuantity > 0 ? sourceQuantity : item.quantity;
  const servingUnit = sourceUnit ?? item.serving_unit;
  const servingAmount = sourceUnit && sourceUnit !== item.serving_unit ? 1 : item.serving_amount;
  return {
    name: item.name,
    brand: item.brand,
    food_item_id: null,
    quantity,
    serving_amount: servingAmount,
    serving_unit: servingUnit,
    match_stage: "gemini",
    confidence: item.confidence,
    reason: item.needs_review ? "needs_review" : null,
    candidates: [],
    nutrition_source: "ai_estimate",
    estimated: true,
    assumptions: item.assumptions,
    estimated_weight_g: item.estimated_weight_g,
    needs_review: item.needs_review,
    base_serving_amount: item.serving_amount,
    base_serving_unit: item.serving_unit,
    base_calories: item.base_calories,
    base_protein_g: item.base_protein_g,
    base_carbs_g: item.base_carbs_g,
    base_fat_g: item.base_fat_g,
    base_fiber_g: item.base_fiber_g,
  };
}

function knownMealItems(items: ResolvedItem[]): GeminiKnownItem[] {
  return items
    .filter((item) => item.food_item_id != null)
    .map((item) => ({
      name: item.name,
      quantity: item.quantity,
      serving_amount: item.serving_amount,
      serving_unit: item.serving_unit,
    }));
}

function knownMentionExcluded(normalized: string, name: string): boolean {
  // "ללא אורז" and "ללא תוספת אורז" both exclude the known side.
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`(?:^|\\s)(?:ו)?(?:בלי|ללא|לא כולל)(?:\\s+\\S+){0,2}\\s+${escaped}(?=\\s|$)`).test(normalized);
}

function mentionsKnownFood(text: string, known: GeminiKnownItem[]): boolean {
  const normalized = ` ${normalizeHealthText(text)} `;
  return known.some((item) => {
    const name = normalizeHealthText(item.name);
    if (!name || !normalized.includes(` ${name} `)) return false;
    let from = 0;
    while (from < normalized.length) {
      const at = normalized.indexOf(` ${name} `, from);
      if (at < 0) return false;
      const mention = normalized.slice(0, at + name.length + 2);
      if (!knownMentionExcluded(mention, name)) return true;
      from = at + 1;
    }
    return false;
  });
}

function knownNameExcluded(text: string, known: GeminiKnownItem[]): boolean {
  const normalized = ` ${normalizeHealthText(text)} `;
  return known.some((item) => {
    const name = normalizeHealthText(item.name);
    return Boolean(name) && knownMentionExcluded(normalized, name);
  });
}

function duplicatesKnownFood(name: string, known: GeminiKnownItem[]): boolean {
  const normalized = normalizeHealthText(name);
  return known.some((item) => normalizeHealthText(item.name) === normalized);
}

function sourceQuantityForEstimate(
  sourceQuantity: number,
  sourceUnit: string,
  estimated: GeminiItem,
): number | null {
  if (sourceQuantity === 1 && sourceUnit === "unit") return null;
  // Gemini already put this amount in the serving, so applying it again would scale twice.
  if (
    estimated.quantity === 1 &&
    estimated.serving_amount === sourceQuantity &&
    (estimated.serving_unit === sourceUnit || sourceUnit === "unit")
  ) {
    return null;
  }
  return sourceQuantity;
}

function fragmentText(item: ResolvedItem): string {
  const unit = item.serving_unit && item.serving_unit !== "unit" ? ` ${item.serving_unit}` : "";
  const quantity = item.quantity && item.quantity !== 1 ? `${item.quantity} ` : "";
  return `${quantity}${item.name}${unit}`.trim();
}

export async function fillUnresolvedItems(
  items: ResolvedItem[],
  catalog: ResolverCatalog,
  options: {
    config?: GeminiConfig;
    reserve?: () => Promise<boolean>;
    fetchImpl?: typeof fetch;
  } = {},
): Promise<{ items: DraftItemPayload[]; gemini: GeminiFillStatus; calls: GeminiCallResult[] }> {
  const config = options.config ?? readGeminiConfig();
  const missing = unresolvedFragments(items);
  const payload: DraftItemPayload[] = items.map((item) => ({ ...item }));

  if (missing.length === 0) {
    return {
      items: payload,
      gemini: { attempted: false, ok: true, error: null, model: null },
      calls: [],
    };
  }

  if (!config.enabled) {
    return {
      items: payload,
      gemini: { attempted: false, ok: false, error: "gemini_disabled", model: config.model },
      calls: [],
    };
  }

  if (options.reserve) {
    const allowed = await options.reserve();
    if (!allowed) {
      return {
        items: payload,
        gemini: { attempted: true, ok: false, error: "gemini_rate_limited", model: config.model },
        calls: [],
      };
    }
  }

  const calls: GeminiCallResult[] = [];
  const replacements = new Map<number, DraftItemPayload[]>();
  const known = knownMealItems(items);
  let failure: string | null = null;

  for (let index = 0; index < items.length; index++) {
    const item = items[index];
    if (item.food_item_id != null || item.reason !== "unresolved_item") continue;

    const result = await estimateMealWithGemini(
      fragmentText(item),
      config,
      options.fetchImpl ?? fetch,
      known,
    );
    logGeminiCall(result);
    calls.push(result);
    if (!result.ok) {
      failure = result.error;
      break;
    }

    const next: DraftItemPayload[] = [];
    // A split phrase such as "half avocado and two slices" must keep each Gemini quantity.
    const applySourceAmount = result.items.length === 1;
    for (const estimated of result.items) {
      if (duplicatesKnownFood(estimated.name, known)) continue;
      const sourceQuantity = applySourceAmount
        ? sourceQuantityForEstimate(item.quantity, item.serving_unit, estimated)
        : null;
      const catalogHit = catalogItemFromName(
        estimated.name,
        sourceQuantity ?? estimated.quantity,
        item.serving_unit === "unit" ? null : item.serving_unit,
        catalog,
      );
      if (catalogHit) {
        next.push({ ...catalogHit });
        continue;
      }
      const ambiguous = resolveHealthText(estimated.name, catalog);
      // A Gemini name may mention sides that are already separate items. That is not a catalog ambiguity.
      if (ambiguous.items[0]?.reason === "ambiguous_match" && !mentionsKnownFood(estimated.name, known) && !knownNameExcluded(estimated.name, known)) {
        next.push({
          ...ambiguous.items[0],
          quantity: sourceQuantity ?? estimated.quantity,
        });
        continue;
      }
      const separated = !mentionsKnownFood(
        `${estimated.name} ${estimated.assumptions.join(" ")}`,
        known,
      );
      const draftItem = geminiDraftItem(
        estimated,
        sourceQuantity,
        applySourceAmount && item.serving_unit !== "unit" ? item.serving_unit : null,
      );
      if (!separated) {
        draftItem.needs_review = true;
        draftItem.reason = "needs_review";
        const assumptions = Array.isArray(draftItem.assumptions) ? draftItem.assumptions as string[] : [];
        draftItem.assumptions = [...assumptions, "לא ניתן להפריד את המנה מהפריטים שכבר זוהו"].slice(0, 6);
      }
      next.push(draftItem);
    }
    if (next.length === 0) {
      next.push({
        ...item,
        needs_review: true,
        reason: "needs_review",
      });
    }
    replacements.set(index, next);
  }

  if (failure) {
    return {
      items: payload,
      gemini: { attempted: true, ok: false, error: failure, model: config.mock ? "mock" : config.model },
      calls,
    };
  }

  const merged: DraftItemPayload[] = [];
  for (let index = 0; index < payload.length; index++) {
    const replacement = replacements.get(index);
    if (replacement) merged.push(...replacement);
    else merged.push(payload[index]);
  }

  return {
    items: merged,
    gemini: { attempted: true, ok: true, error: null, model: config.mock ? "mock" : config.model },
    calls,
  };
}
