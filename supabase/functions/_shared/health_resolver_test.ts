import { assertEquals } from "jsr:@std/assert@1";
import { resolveMealType, suggestMealTypeByTime } from "./health_meal_type.ts";
import { normalizeHealthText } from "./health_normalize.ts";
import { resolveHealthText, type ResolverCatalog } from "./health_resolver.ts";

const catalog: ResolverCatalog = {
  foods: [
    { id: "banana", name: "בננה", serving_amount: 1, serving_unit: "unit", archived: false },
    { id: "milk", name: "חלב", serving_amount: 100, serving_unit: "ml", archived: false },
    { id: "rice", name: "אורז", serving_amount: 100, serving_unit: "gram", archived: false },
    { id: "chicken", name: "חזה עוף", serving_amount: 100, serving_unit: "gram", archived: false },
  ],
  conversions: [
    { food_item_id: "banana", from_unit: "unit", to_unit: "gram", factor: 120 },
  ],
  aliases: [
    { alias: "בננה", alias_normalized: "בננה", target_type: "food_item", food_item_id: "banana", meal_package_id: null },
    { alias: "חלב", alias_normalized: "חלב", target_type: "food_item", food_item_id: "milk", meal_package_id: null },
    { alias: "ארוחת בוקר", alias_normalized: "ארוחת בוקר", target_type: "meal_package", food_item_id: null, meal_package_id: "pkg-breakfast" },
  ],
  packages: [
    {
      id: "pkg-breakfast",
      name: "בוקר קבוע",
      meal_type: "breakfast",
      archived: false,
      items: [
        { food_item_id: "banana", quantity: 1, serving_amount: 1, serving_unit: "unit", name: "בננה" },
      ],
    },
  ],
  history: [],
};

Deno.test("normalizes Hebrew text without splitting words", () => {
  assertEquals(normalizeHealthText("  בננה,  חלב "), "בננה חלב");
});

Deno.test("exact package match happens before tokenization", () => {
  const draft = resolveHealthText("בוקר קבוע", catalog);
  assertEquals(draft.matchedPackageId, "pkg-breakfast");
  assertEquals(draft.items[0].food_item_id, "banana");
  assertEquals(draft.items[0].match_stage, "package_exact");
});

Deno.test("package alias resolves only at alias stage", () => {
  const draft = resolveHealthText("ארוחת בוקר", catalog);
  assertEquals(draft.matchedPackageId, "pkg-breakfast");
  assertEquals(draft.items[0].match_stage, "alias");
});

Deno.test("banana and milk split only when both sides resolve", () => {
  const draft = resolveHealthText("בננה וחלב", catalog);
  assertEquals(draft.items.map((item) => item.food_item_id), ["banana", "milk"]);
});

Deno.test("mixed meal keeps the catalog match and leaves the unknown part", () => {
  const draft = resolveHealthText("בננה וחביתה", catalog);
  assertEquals(draft.items[0].food_item_id, "banana");
  assertEquals(draft.items[1].food_item_id, null);
  assertEquals(draft.items[1].reason, "unresolved_item");
  assertEquals(draft.items[1].name, "חביתה");
});

Deno.test("vav inside a word is not a separator", () => {
  const draft = resolveHealthText("שוקולד", catalog);
  assertEquals(draft.items.length, 1);
  assertEquals(draft.items[0].reason, "unresolved_item");
});

Deno.test("quantities and missing conversion", () => {
  assertEquals(resolveHealthText("1 בננה", catalog).items[0].quantity, 1);
  assertEquals(resolveHealthText("0.5 בננה", catalog).items[0].quantity, 0.5);
  assertEquals(resolveHealthText("1.5 בננה", catalog).items[0].quantity, 1.5);
  assertEquals(resolveHealthText("אחד בננה", catalog).items[0].quantity, 1);
  assertEquals(resolveHealthText("אחת בננה", catalog).items[0].quantity, 1);
  assertEquals(resolveHealthText("חצי מנה של בננה", catalog).items[0].quantity, 0.5);
  assertEquals(resolveHealthText("חצי מנה של בננה", catalog).items[0].food_item_id, "banana");
  const slices = resolveHealthText("שתי פרוסות לחם", {
    ...catalog,
    foods: [...catalog.foods, { id: "bread", name: "לחם", serving_amount: 1, serving_unit: "slice", archived: false }],
  }).items[0];
  assertEquals(slices.food_item_id, "bread");
  assertEquals(slices.quantity, 2);
  assertEquals(slices.serving_unit, "slice");
  const grams = resolveHealthText("150 גרם בננה", catalog).items[0];
  assertEquals(grams.serving_unit, "gram");
  assertEquals(grams.quantity, 150);
  assertEquals(grams.reason, null);
  const milk = resolveHealthText("200 מל חלב", catalog).items[0];
  assertEquals(milk.serving_unit, "ml");
  assertEquals(milk.quantity, 200);
  const missing = resolveHealthText("200 מל בננה", catalog).items[0];
  assertEquals(missing.food_item_id, "banana");
  assertEquals(missing.reason, "missing_unit_conversion");
});

Deno.test("quantity without unit uses the food serving unit", () => {
  const item = resolveHealthText("2 חלב", catalog).items[0];
  assertEquals(item.serving_unit, "ml");
  assertEquals(item.serving_amount, 100);
  assertEquals(item.quantity, 2);
});

Deno.test("meal type precedence and Jerusalem windows", () => {
  const morning = new Date("2026-12-19T06:00:00Z"); // 08:00 Jerusalem in winter
  assertEquals(suggestMealTypeByTime(morning), "breakfast");
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T09:00:00Z")), "snack"); // 11:00
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T11:00:00Z")), "lunch"); // 13:00
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T14:30:00Z")), "snack"); // 16:30
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T17:00:00Z")), "dinner"); // 19:00
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T21:00:00Z")), "snack"); // 23:00
  assertEquals(
    resolveMealType({ userMealType: "dinner", packageMealType: "lunch", eatenAt: morning }),
    { mealType: "dinner", mealTypeSource: "user" },
  );
  assertEquals(
    resolveMealType({ packageMealType: "lunch", eatenAt: morning }),
    { mealType: "lunch", mealTypeSource: "package" },
  );
  assertEquals(
    resolveMealType({ eatenAt: morning }),
    { mealType: "breakfast", mealTypeSource: "time_suggestion" },
  );
});

Deno.test("approved Hebrew intake examples resolve without guessing", () => {
  const exampleCatalog: ResolverCatalog = {
    ...catalog,
    foods: [
      ...catalog.foods,
      { id: "pudding", name: "מעדן חלבון", serving_amount: 1, serving_unit: "unit", archived: false },
      { id: "coffee", name: "קפה", serving_amount: 1, serving_unit: "unit", archived: false },
    ],
    conversions: [
      ...catalog.conversions,
      { food_item_id: "rice", from_unit: "gram", to_unit: "gram", factor: 1 },
    ],
  };

  const pudding = resolveHealthText("מעדן חלבון ובננה", exampleCatalog);
  assertEquals(pudding.items.map((item) => item.food_item_id), ["pudding", "banana"]);

  const half = resolveHealthText("חצי בננה וקפה עם חלב", exampleCatalog);
  assertEquals(half.items.map((item) => item.food_item_id), ["banana", "coffee", "milk"]);
  assertEquals(half.items[0].quantity, 0.5);

  const grams = resolveHealthText("150 גרם אורז ו־200 גרם חזה עוף", exampleCatalog);
  assertEquals(grams.items.map((item) => item.food_item_id), ["rice", "chicken"]);
  assertEquals(grams.items.map((item) => item.quantity), [150, 200]);
  assertEquals(grams.items.every((item) => item.serving_unit === "gram"), true);
  assertEquals(grams.items.every((item) => item.serving_amount === 1), true);

  const unknown = resolveHealthText("משהו שלא קיים", exampleCatalog);
  assertEquals(unknown.items[0].food_item_id, null);
  assertEquals(unknown.items[0].reason, "unresolved_item");

  const longerDish = resolveHealthText("קפה הפוך בינוני", exampleCatalog);
  assertEquals(longerDish.items[0].food_item_id, null);
  assertEquals(longerDish.items[0].reason, "unresolved_item");

  const plateCatalog: ResolverCatalog = {
    ...exampleCatalog,
    foods: [
      ...exampleCatalog.foods,
      { id: "salad", name: "סלט", serving_amount: 1, serving_unit: "unit", archived: false },
    ],
  };
  const plate = resolveHealthText("שווארמה בצלחת עם אורז וסלט", plateCatalog);
  assertEquals(plate.items.map((item) => item.food_item_id), [null, "rice", "salad"]);
  assertEquals(plate.items[0].reason, "unresolved_item");

  const proteinSnack = resolveHealthText("מעדן חלבון ובננה", catalog);
  assertEquals(proteinSnack.items[0].food_item_id, null);
  assertEquals(proteinSnack.items[0].reason, "unresolved_item");
  assertEquals(proteinSnack.items[1].food_item_id, "banana");
});

Deno.test("ambiguous contains match returns candidates", () => {
  const ambiguousCatalog: ResolverCatalog = {
    ...catalog,
    foods: [
      ...catalog.foods,
      { id: "yogurt-plain", name: "יוגורט טבעי", serving_amount: 1, serving_unit: "unit", archived: false },
      { id: "yogurt-bio", name: "יוגורט ביו", serving_amount: 1, serving_unit: "unit", archived: false },
    ],
  };
  const draft = resolveHealthText("יוגורט", ambiguousCatalog);
  assertEquals(draft.items[0].food_item_id, null);
  assertEquals(draft.items[0].reason, "ambiguous_match");
  assertEquals(draft.items[0].candidates.length, 2);
});

Deno.test("meal type boundaries are half-open", () => {
  // Winter offset is UTC+2.
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T03:00:00Z")), "breakfast"); // 05:00
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T08:30:00Z")), "snack"); // 10:30
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T10:00:00Z")), "lunch"); // 12:00
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T14:00:00Z")), "snack"); // 16:00
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T15:30:00Z")), "dinner"); // 17:30
  assertEquals(suggestMealTypeByTime(new Date("2026-12-19T19:30:00Z")), "snack"); // 21:30
});
