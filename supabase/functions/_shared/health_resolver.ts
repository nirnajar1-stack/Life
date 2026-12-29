import { normalizeHealthText, singularFallback } from "./health_normalize.ts";

export type CatalogFood = {
  id: string;
  name: string;
  serving_amount: number;
  serving_unit: string;
  archived: boolean;
  default_amount?: number | null;
  verified?: boolean;
};

export type CatalogConversion = {
  food_item_id: string;
  from_unit: string;
  to_unit: string;
  factor: number;
};

export type CatalogAlias = {
  alias: string;
  alias_normalized: string;
  target_type: "food_item" | "meal_package";
  food_item_id: string | null;
  meal_package_id: string | null;
};

export type CatalogPackageItem = {
  food_item_id: string;
  quantity: number;
  serving_amount: number;
  serving_unit: string;
  name: string;
};

export type CatalogPackage = {
  id: string;
  name: string;
  meal_type: string | null;
  archived: boolean;
  items: CatalogPackageItem[];
};

export type CatalogHistory = {
  name_snapshot: string;
  food_item_id: string;
  eaten_at: string;
};

export type ResolverCatalog = {
  foods: CatalogFood[];
  conversions: CatalogConversion[];
  aliases: CatalogAlias[];
  packages: CatalogPackage[];
  history: CatalogHistory[];
};

export type ResolvedItem = {
  name: string;
  food_item_id: string | null;
  quantity: number;
  serving_amount: number;
  serving_unit: string;
  match_stage: string | null;
  confidence: number | null;
  reason: string | null;
  candidates: { id: string; name: string }[];
};

export type ResolvedDraft = {
  name: string;
  matchedPackageId: string | null;
  packageMealType: string | null;
  confidence: number | null;
  items: ResolvedItem[];
};

type QuantityParse = {
  quantity: number | null;
  unit: string | null;
  rest: string;
};

type IdentityMatch =
  | { kind: "food"; food: CatalogFood; stage: string; confidence: number }
  | { kind: "package"; mealPackage: CatalogPackage; stage: string; confidence: number }
  | { kind: "ambiguous"; stage: string; candidates: { id: string; name: string }[] }
  | { kind: "none" };

const UNIT_WORDS: Record<string, string> = {
  [normalizeHealthText("גרם")]: "gram",
  [normalizeHealthText("ג")]: "gram",
  [normalizeHealthText("מל")]: "ml",
  [normalizeHealthText("מ״ל")]: "ml",
  [normalizeHealthText("פרוסה")]: "slice",
  [normalizeHealthText("פרוסות")]: "slice",
};

function activeFoods(catalog: ResolverCatalog): CatalogFood[] {
  return catalog.foods.filter((food) => !food.archived);
}

function activePackages(catalog: ResolverCatalog): CatalogPackage[] {
  return catalog.packages.filter((mealPackage) => !mealPackage.archived);
}

function foodById(catalog: ResolverCatalog, id: string | null): CatalogFood | null {
  if (!id) return null;
  return activeFoods(catalog).find((food) => food.id === id) ?? null;
}

function packageById(catalog: ResolverCatalog, id: string | null): CatalogPackage | null {
  if (!id) return null;
  return activePackages(catalog).find((mealPackage) => mealPackage.id === id) ?? null;
}

export function parseQuantity(text: string): QuantityParse {
  const normalized = normalizeHealthText(text);
  const tokens = normalized.split(" ").filter(Boolean);
  if (tokens.length === 0) {
    return { quantity: null, unit: null, rest: "" };
  }

  const readNumber = (token: string): number | null => {
    if (token === "אחד" || token === "אחת") return 1;
    if (token === "שני" || token === "שתי" || token === "שתיימ") return 2;
    if (token === "חצי") return 0.5;
    if (/^\d+(?:\.\d+)?$/.test(token)) return Number(token);
    return null;
  };

  const startNumber = readNumber(tokens[0]);
  if (startNumber != null) {
    const unit = UNIT_WORDS[tokens[1] ?? ""] ?? null;
    const restTokens = tokens.slice(unit ? 2 : 1);
    return { quantity: startNumber, unit, rest: restTokens.join(" ") };
  }

  const endNumber = readNumber(tokens[tokens.length - 1]);
  if (endNumber != null && tokens.length > 1) {
    return {
      quantity: endNumber,
      unit: null,
      rest: tokens.slice(0, -1).join(" "),
    };
  }

  if (tokens.length > 2) {
    const maybeUnit = UNIT_WORDS[tokens[tokens.length - 1]] ?? null;
    const maybeNumber = readNumber(tokens[tokens.length - 2]);
    if (maybeUnit && maybeNumber != null) {
      return {
        quantity: maybeNumber,
        unit: maybeUnit,
        rest: tokens.slice(0, -2).join(" "),
      };
    }
  }

  return { quantity: null, unit: null, rest: normalized };
}

function tokenPhraseIncludes(haystack: string, needle: string): boolean {
  if (!haystack || !needle) return false;
  return ` ${haystack} `.includes(` ${needle} `);
}

function uniqueById<T extends { id: string }>(rows: T[]): T[] {
  const seen = new Set<string>();
  const unique: T[] = [];
  for (const row of rows) {
    if (seen.has(row.id)) continue;
    seen.add(row.id);
    unique.push(row);
  }
  return unique;
}

// Among several matches, a single verified food wins over estimates.
function preferVerified(foods: CatalogFood[]): CatalogFood[] {
  if (foods.length < 2) return foods;
  const verified = foods.filter((food) => food.verified === true);
  return verified.length === 1 ? verified : foods;
}

function matchIdentity(phrase: string, catalog: ResolverCatalog): IdentityMatch {
  const normalized = normalizeHealthText(phrase);
  if (!normalized) return { kind: "none" };

  const aliasHits = catalog.aliases.filter((alias) =>
    normalizeHealthText(alias.alias_normalized || alias.alias) === normalized
  );
  if (aliasHits.length > 1) {
    return {
      kind: "ambiguous",
      stage: "alias",
      candidates: aliasHits.map((alias) => ({
        id: alias.food_item_id ?? alias.meal_package_id ?? "",
        name: alias.alias,
      })),
    };
  }
  if (aliasHits.length === 1) {
    const alias = aliasHits[0];
    if (alias.target_type === "meal_package") {
      const mealPackage = packageById(catalog, alias.meal_package_id);
      if (!mealPackage) return { kind: "none" };
      return { kind: "package", mealPackage, stage: "alias", confidence: 0.95 };
    }
    const food = foodById(catalog, alias.food_item_id);
    if (!food) return { kind: "none" };
    return { kind: "food", food, stage: "alias", confidence: 0.95 };
  }

  const exactFoods = preferVerified(activeFoods(catalog).filter((food) =>
    normalizeHealthText(food.name) === normalized
  ));
  if (exactFoods.length > 1) {
    return {
      kind: "ambiguous",
      stage: "food_exact",
      candidates: exactFoods.map((food) => ({ id: food.id, name: food.name })),
    };
  }
  if (exactFoods.length === 1) {
    return { kind: "food", food: exactFoods[0], stage: "food_exact", confidence: 0.9 };
  }

  const singular = singularFallback(normalized);
  if (singular) {
    const singularFoods = activeFoods(catalog).filter((food) =>
      normalizeHealthText(food.name) === singular
    );
    if (singularFoods.length > 1) {
      return {
        kind: "ambiguous",
        stage: "singular",
        candidates: singularFoods.map((food) => ({ id: food.id, name: food.name })),
      };
    }
    if (singularFoods.length === 1) {
      return { kind: "food", food: singularFoods[0], stage: "singular", confidence: 0.8 };
    }
  }

  const containsFoods = preferVerified(activeFoods(catalog).filter((food) => {
    const name = normalizeHealthText(food.name);
    return tokenPhraseIncludes(name, normalized) || tokenPhraseIncludes(normalized, name);
  }));
  if (containsFoods.length > 1) {
    return {
      kind: "ambiguous",
      stage: "contains",
      candidates: containsFoods.map((food) => ({ id: food.id, name: food.name })),
    };
  }
  if (containsFoods.length === 1) {
    const food = containsFoods[0];
    const name = normalizeHealthText(food.name);
    // Extra words mean a different dish, so Gemini can estimate it.
    if (tokenPhraseIncludes(normalized, name) && normalized !== name) {
      return { kind: "none" };
    }
    return { kind: "food", food, stage: "contains", confidence: 0.7 };
  }

  const historyFoods = uniqueById(
    catalog.history
      .filter((row) => normalizeHealthText(row.name_snapshot) === normalized)
      .map((row) => foodById(catalog, row.food_item_id))
      .filter((food): food is CatalogFood => food != null),
  );
  if (historyFoods.length > 1) {
    return {
      kind: "ambiguous",
      stage: "history",
      candidates: historyFoods.map((food) => ({ id: food.id, name: food.name })),
    };
  }
  if (historyFoods.length === 1) {
    return { kind: "food", food: historyFoods[0], stage: "history", confidence: 0.6 };
  }

  return { kind: "none" };
}

export function hasConversion(
  catalog: ResolverCatalog,
  food: CatalogFood,
  unit: string,
): boolean {
  if (unit === food.serving_unit) return true;
  return catalog.conversions.some((conversion) =>
    conversion.food_item_id === food.id &&
    ((conversion.from_unit === unit && conversion.to_unit === food.serving_unit) ||
      (conversion.from_unit === food.serving_unit && conversion.to_unit === unit))
  );
}

function foodItem(
  food: CatalogFood,
  quantity: number | null,
  unit: string | null,
  stage: string,
  confidence: number,
  catalog: ResolverCatalog,
): ResolvedItem {
  const resolvedQuantity = quantity ?? 1;
  const servingUnit = unit ?? food.serving_unit;
  const usual = quantity == null && food.default_amount ? Number(food.default_amount) : null;
  const servingAmount = unit ? 1 : (usual ?? food.serving_amount);
  const convertible = hasConversion(catalog, food, servingUnit);
  return {
    name: food.name,
    food_item_id: food.id,
    quantity: resolvedQuantity,
    serving_amount: servingAmount,
    serving_unit: servingUnit,
    match_stage: stage,
    confidence,
    reason: convertible ? null : "missing_unit_conversion",
    candidates: [],
  };
}

function unresolvedItem(
  name: string,
  quantity: number | null,
  unit: string | null,
  reason: string,
  candidates: { id: string; name: string }[] = [],
): ResolvedItem {
  return {
    name,
    food_item_id: null,
    quantity: quantity ?? 1,
    serving_amount: 1,
    serving_unit: unit ?? "unit",
    match_stage: null,
    confidence: null,
    reason,
    candidates,
  };
}

export function packageItems(mealPackage: CatalogPackage, stage: string): ResolvedItem[] {
  return mealPackage.items.map((item) => ({
    name: item.name,
    food_item_id: item.food_item_id,
    quantity: Number(item.quantity),
    serving_amount: Number(item.serving_amount),
    serving_unit: item.serving_unit,
    match_stage: stage,
    confidence: 1,
    reason: null,
    candidates: [],
  }));
}

function resolvePhrase(
  phrase: string,
  catalog: ResolverCatalog,
  allowConjunctionSplit: boolean,
): { items: ResolvedItem[]; packageMealType: string | null; matchedPackageId: string | null } {
  const parsed = parseQuantity(phrase);
  const identityText = stripServingPhrase(parsed.rest || normalizeHealthText(phrase));
  const match = matchIdentity(identityText, catalog);

  const strongFood = match.kind === "food" && match.stage !== "contains" && match.stage !== "history";
  if (strongFood && match.kind === "food") {
    return {
      items: [foodItem(match.food, parsed.quantity, parsed.unit, match.stage, match.confidence, catalog)],
      packageMealType: null,
      matchedPackageId: null,
    };
  }
  if (match.kind === "package") {
    return {
      items: packageItems(match.mealPackage, match.stage),
      packageMealType: match.mealPackage.meal_type,
      matchedPackageId: match.mealPackage.id,
    };
  }
  if (allowConjunctionSplit) {
    const parts = splitConjunction(identityText);
    if (parts.length > 1) {
      const resolvedParts = parts.map((part) => resolvePhrase(part, catalog, false));
      const anyResolved = resolvedParts.some((part) =>
        part.items.some((item) => item.food_item_id && !item.reason)
      );
      if (anyResolved) {
        if (parsed.quantity != null && resolvedParts[0].items.length === 1) {
          const first = resolvedParts[0].items[0];
          const food = foodById(catalog, first.food_item_id);
          resolvedParts[0] = {
            ...resolvedParts[0],
            items: [
              food
                ? foodItem(
                  food,
                  parsed.quantity,
                  parsed.unit,
                  first.match_stage ?? "food",
                  first.confidence ?? 1,
                  catalog,
                )
                : { ...first, quantity: parsed.quantity },
            ],
          };
        }
        return {
          items: resolvedParts.flatMap((part) => part.items),
          packageMealType: resolvedParts.find((part) => part.packageMealType)?.packageMealType ?? null,
          matchedPackageId: resolvedParts.find((part) => part.matchedPackageId)?.matchedPackageId ?? null,
        };
      }
    }
  }

  if (match.kind === "food") {
    return {
      items: [foodItem(match.food, parsed.quantity, parsed.unit, match.stage, match.confidence, catalog)],
      packageMealType: null,
      matchedPackageId: null,
    };
  }

  if (match.kind === "ambiguous") {
    return {
      items: [unresolvedItem(identityText || phrase, parsed.quantity, parsed.unit, "ambiguous_match", match.candidates)],
      packageMealType: null,
      matchedPackageId: null,
    };
  }

  return {
    items: [unresolvedItem(identityText || phrase, parsed.quantity, parsed.unit, "unresolved_item")],
    packageMealType: null,
    matchedPackageId: null,
  };
}

function stripServingPhrase(identityText: string): string {
  const tokens = identityText.split(" ").filter(Boolean);
  if (tokens[0] !== normalizeHealthText("מנה")) return identityText;
  const rest = tokens[1] === normalizeHealthText("של") ? tokens.slice(2) : tokens.slice(1);
  return rest.length > 0 ? rest.join(" ") : identityText;
}

function splitConjunction(identityText: string): string[] {
  const tokens = identityText.split(" ").filter(Boolean);
  if (tokens.length < 2) return [identityText];
  const parts: string[] = [];
  let current: string[] = [];
  for (const token of tokens) {
    if (current.length > 0 && (token === "ו" || token === "עמ")) {
      parts.push(current.join(" "));
      current = [];
    } else if (current.length > 0 && token.startsWith("ו") && token.length > 1) {
      parts.push(current.join(" "));
      current = [token.slice(1)];
    } else {
      current.push(token);
    }
  }
  if (current.length > 0) parts.push(current.join(" "));
  return parts;
}

function splitSafe(rawText: string): string[] {
  return rawText
    .split(/[\n,+]/)
    .map((part) => part.trim())
    .filter(Boolean);
}

export function resolveHealthText(rawText: string, catalog: ResolverCatalog): ResolvedDraft {
  const trimmed = rawText.trim();
  const whole = normalizeHealthText(trimmed);
  const packageHits = activePackages(catalog).filter((mealPackage) =>
    normalizeHealthText(mealPackage.name) === whole
  );

  if (packageHits.length > 1) {
    return {
      name: trimmed,
      matchedPackageId: null,
      packageMealType: null,
      confidence: null,
      items: [unresolvedItem(trimmed, 1, null, "ambiguous_match", packageHits.map((mealPackage) => ({
        id: mealPackage.id,
        name: mealPackage.name,
      })))],
    };
  }

  if (packageHits.length === 1) {
    const mealPackage = packageHits[0];
    return {
      name: mealPackage.name,
      matchedPackageId: mealPackage.id,
      packageMealType: mealPackage.meal_type,
      confidence: 1,
      items: packageItems(mealPackage, "package_exact"),
    };
  }

  const components = splitSafe(trimmed);
  const items: ResolvedItem[] = [];
  let matchedPackageId: string | null = null;
  let packageMealType: string | null = null;

  for (const component of components.length > 0 ? components : [trimmed]) {
    const resolved = resolvePhrase(component, catalog, true);
    items.push(...resolved.items);
    if (resolved.matchedPackageId && components.length === 1) {
      matchedPackageId = resolved.matchedPackageId;
      packageMealType = resolved.packageMealType;
    }
  }

  const confidences = items
    .map((item) => item.confidence)
    .filter((value): value is number => value != null);
  return {
    name: trimmed,
    matchedPackageId,
    packageMealType,
    confidence: confidences.length === 0
      ? null
      : Math.min(...confidences),
    items,
  };
}

export function unresolvedFragments(items: ResolvedItem[]): string[] {
  return items
    .filter((item) => item.food_item_id == null && item.reason === "unresolved_item")
    .map((item) => item.name.trim())
    .filter(Boolean);
}

export function reresolveDraftItems(
  items: Array<{
    text?: string | null;
    food_item_id?: string | null;
    quantity?: number | null;
    serving_amount?: number | null;
    serving_unit?: string | null;
    name?: string | null;
  }>,
  catalog: ResolverCatalog,
): ResolvedItem[] {
  const resolved: ResolvedItem[] = [];
  for (const item of items) {
    if (item.food_item_id) {
      const food = foodById(catalog, item.food_item_id);
      if (!food) {
        resolved.push(unresolvedItem(item.name ?? item.text ?? "פריט", item.quantity ?? 1, item.serving_unit ?? null, "food_unavailable"));
        continue;
      }
      const next = foodItem(
        food,
        item.quantity ?? 1,
        item.serving_unit ?? null,
        "user",
        1,
        catalog,
      );
      if (item.serving_amount != null && item.serving_amount > 0) {
        next.serving_amount = item.serving_amount;
      }
      resolved.push(next);
      continue;
    }
    const text = (item.text ?? item.name ?? "").trim();
    resolved.push(...resolvePhrase(text, catalog, true).items.map((entry) => ({
      ...entry,
      quantity: item.quantity ?? entry.quantity,
      serving_unit: item.serving_unit ?? entry.serving_unit,
    })));
  }
  return resolved;
}
