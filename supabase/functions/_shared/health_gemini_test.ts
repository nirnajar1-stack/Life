import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  estimateMealWithGemini,
  mockGeminiItems,
  normalizeGeminiPortion,
  readGeminiConfig,
  validateGeminiItems,
} from "./health_gemini.ts";
import { nutritionFactor, scaleNutrients } from "./health_nutrition.ts";
import { fillUnresolvedItems } from "./health_gemini_fill.ts";
import { resolveHealthText, type ResolverCatalog } from "./health_resolver.ts";

const catalog: ResolverCatalog = {
  foods: [
    { id: "banana", name: "בננה", serving_amount: 1, serving_unit: "unit", archived: false },
  ],
  conversions: [],
  aliases: [],
  packages: [],
  history: [],
};

Deno.test("model name comes from configuration", () => {
  const config = readGeminiConfig({
    get(name: string) {
      if (name === "GEMINI_MODEL") return "custom-model";
      if (name === "GEMINI_ENABLED") return "false";
      return undefined;
    },
  });
  assertEquals(config.model, "custom-model");
  assertEquals(config.enabled, false);
});

Deno.test("mock omelette uses a two-egg base serving", () => {
  const items = mockGeminiItems("חביתה");
  assertEquals(items[0].serving_amount, 2);
  assertEquals(items[0].base_calories, 180);
  assertEquals(items[0].nutrition_source, "ai_estimate");
});

Deno.test("unknown mock values stay null and need review", () => {
  const items = mockGeminiItems("לא ידוע");
  assertEquals(items[0].base_calories, null);
  assertEquals(items[0].needs_review, true);
});

Deno.test("invalid gemini payload is rejected", () => {
  assertThrows(() => validateGeminiItems({ items: [{ name: "" }] }, 12));
});

Deno.test("known catalog meal does not need gemini items", async () => {
  const draft = resolveHealthText("בננה", catalog);
  const filled = await fillUnresolvedItems(draft.items, catalog, {
    config: readGeminiConfig({
      get(name: string) {
        if (name === "HEALTH_GEMINI_MOCK") return "1";
        return undefined;
      },
    }),
  });
  assertEquals(filled.gemini.attempted, false);
  assertEquals(filled.items[0].food_item_id, "banana");
});

Deno.test("unresolved item is filled by mock gemini", async () => {
  const draft = resolveHealthText("חביתה", catalog);
  const filled = await fillUnresolvedItems(draft.items, catalog, {
    config: readGeminiConfig({
      get(name: string) {
        if (name === "HEALTH_GEMINI_MOCK") return "1";
        return undefined;
      },
    }),
  });
  assertEquals(filled.gemini.ok, true);
  assertEquals(filled.items[0].nutrition_source, "ai_estimate");
  assertEquals(filled.items[0].food_item_id, null);
});

Deno.test("split gemini items keep their own quantities", async () => {
  const draft = resolveHealthText("חצי אבוקדו ושתי פרוסות לחם", catalog);
  const filled = await fillUnresolvedItems(draft.items, catalog, {
    config: readGeminiConfig({
      get(name: string) {
        if (name === "GEMINI_API_KEY") return "test-key";
        return undefined;
      },
    }),
    reserve: async () => true,
    fetchImpl: (async () => new Response(JSON.stringify({
      candidates: [{
        content: {
          parts: [{
            text: JSON.stringify({
              items: [
                {
                  name: "אבוקדו",
                  brand: null,
                  quantity: 0.5,
                  serving_amount: 1,
                  serving_unit: "unit",
                  estimated_weight_g: 75,
                  base_calories: 160,
                  base_protein_g: 2,
                  base_carbs_g: 9,
                  base_fat_g: 15,
                  base_fiber_g: 7,
                  estimated: true,
                  confidence: 0.8,
                  assumptions: ["חצי אבוקדו"],
                  nutrition_source: "ai_estimate",
                  needs_review: false,
                },
                {
                  name: "לחם",
                  brand: null,
                  quantity: 2,
                  serving_amount: 1,
                  serving_unit: "slice",
                  estimated_weight_g: 60,
                  base_calories: 80,
                  base_protein_g: 3,
                  base_carbs_g: 15,
                  base_fat_g: 1,
                  base_fiber_g: 2,
                  estimated: true,
                  confidence: 0.8,
                  assumptions: ["שתי פרוסות"],
                  nutrition_source: "ai_estimate",
                  needs_review: false,
                },
              ],
            }),
          }],
        },
      }],
      usageMetadata: { promptTokenCount: 20, candidatesTokenCount: 40 },
    }), { status: 200 })) as typeof fetch,
  });
  assertEquals(filled.items.map((item) => item.quantity), [0.5, 2]);
  assertEquals(filled.items.map((item) => item.serving_unit), ["unit", "slice"]);
});

Deno.test("live schema marks optional fields nullable", async () => {
  let captured = "";
  const result = await estimateMealWithGemini("חביתה", readGeminiConfig({
    get(name: string) {
      if (name === "GEMINI_API_KEY") return "test-key";
      return undefined;
    },
  }), (async (_url, init) => {
    captured = String(init?.body ?? "");
    return new Response(JSON.stringify({
      candidates: [{ content: { parts: [{ text: JSON.stringify({ items: mockGeminiItems("חביתה") }) }] } }],
      usageMetadata: { promptTokenCount: 11, candidatesTokenCount: 7 },
    }), { status: 200 });
  }) as typeof fetch);
  assertEquals(result.ok, true);
  assertEquals(captured.includes('"nullable":true'), true);
  assertEquals(captured.includes('["string","null"]'), false);
  assertEquals(captured.includes('["number","null"]'), false);
});

Deno.test("repeated eaten count is kept once", () => {
  assertEquals(normalizeGeminiPortion(2, 2), { quantity: 1, needsReview: false });
  assertEquals(normalizeGeminiPortion(2, 1), { quantity: 2, needsReview: false });
  assertEquals(normalizeGeminiPortion(150, 1), { quantity: 150, needsReview: false });
  const factor = nutritionFactor({
    quantity: 1,
    servingAmount: 2,
    servingUnit: "slice",
    baseAmount: 2,
    baseUnit: "slice",
  });
  assertEquals(scaleNutrients({
    calories: 160,
    protein_g: 6,
    carbs_g: 30,
    fat_g: 2,
    fiber_g: 4,
  }, factor).calories, 160);
});

Deno.test("gemini prompt asks for Hebrew and lists foods already counted", async () => {
  let captured = "";
  await estimateMealWithGemini("שווארמה בצלחת", readGeminiConfig({
    get(name: string) {
      if (name === "GEMINI_API_KEY") return "test-key";
      return undefined;
    },
  }), (async (_url, init) => {
    captured = String(init?.body ?? "");
    return new Response(JSON.stringify({
      candidates: [{ content: { parts: [{ text: JSON.stringify({ items: mockGeminiItems("שווארמה") }) }] } }],
      usageMetadata: { promptTokenCount: 11, candidatesTokenCount: 7 },
    }), { status: 200 });
  }) as typeof fetch, [{ name: "אורז", quantity: 1, serving_amount: 100, serving_unit: "gram" }]);
  assertEquals(captured.includes("בעברית"), true);
  assertEquals(captured.includes("אורז"), true);
  assertEquals(captured.includes("אל תכלול"), true);
});

Deno.test("known sides stay out of the missing dish estimate", async () => {
  const plateCatalog: ResolverCatalog = {
    ...catalog,
    foods: [
      ...catalog.foods,
      { id: "rice", name: "אורז", serving_amount: 100, serving_unit: "gram", archived: false },
      { id: "salad", name: "סלט", serving_amount: 1, serving_unit: "unit", archived: false },
    ],
  };
  const draft = resolveHealthText("שווארמה בצלחת עם אורז וסלט", plateCatalog);
  const filled = await fillUnresolvedItems(draft.items, plateCatalog, {
    config: readGeminiConfig({
      get(name: string) {
        if (name === "GEMINI_API_KEY") return "test-key";
        return undefined;
      },
    }),
    reserve: async () => true,
    fetchImpl: (async () => new Response(JSON.stringify({
      candidates: [{
        content: {
          parts: [{
            text: JSON.stringify({
              items: [
                {
                  name: "שווארמה",
                  brand: null,
                  quantity: 1,
                  serving_amount: 1,
                  serving_unit: "unit",
                  estimated_weight_g: 180,
                  base_calories: 320,
                  base_protein_g: 28,
                  base_carbs_g: 4,
                  base_fat_g: 20,
                  base_fiber_g: 0,
                  estimated: true,
                  confidence: 0.7,
                  assumptions: ["כולל אורז"],
                  nutrition_source: "ai_estimate",
                  needs_review: false,
                },
                {
                  name: "אורז",
                  brand: null,
                  quantity: 1,
                  serving_amount: 100,
                  serving_unit: "gram",
                  estimated_weight_g: 100,
                  base_calories: 130,
                  base_protein_g: 2.7,
                  base_carbs_g: 28,
                  base_fat_g: 0.3,
                  base_fiber_g: 0.4,
                  estimated: true,
                  confidence: 0.7,
                  assumptions: ["אורז"],
                  nutrition_source: "ai_estimate",
                  needs_review: false,
                },
              ],
            }),
          }],
        },
      }],
      usageMetadata: { promptTokenCount: 20, candidatesTokenCount: 40 },
    }), { status: 200 })) as typeof fetch,
  });
  assertEquals(filled.items.map((item) => item.name), ["שווארמה", "אורז", "סלט"]);
  assertEquals(filled.items[0].needs_review, true);
  assertEquals(filled.items[1].food_item_id, "rice");
});

Deno.test("excluded side names do not replace the dish estimate", async () => {
  const plateCatalog: ResolverCatalog = {
    ...catalog,
    foods: [
      ...catalog.foods,
      { id: "rice", name: "אורז", serving_amount: 100, serving_unit: "gram", archived: false },
      { id: "salad", name: "סלט", serving_amount: 1, serving_unit: "unit", archived: false },
    ],
  };
  const draft = resolveHealthText("שווארמה בצלחת עם אורז וסלט", plateCatalog);
  const filled = await fillUnresolvedItems(draft.items, plateCatalog, {
    config: readGeminiConfig({
      get(name: string) {
        if (name === "GEMINI_API_KEY") return "test-key";
        return undefined;
      },
    }),
    reserve: async () => true,
    fetchImpl: (async () => new Response(JSON.stringify({
      candidates: [{
        content: {
          parts: [{
            text: JSON.stringify({
              items: [{
                name: "שווארמה בצלחת ללא אורז וללא סלט",
                brand: null,
                quantity: 1,
                serving_amount: 1,
                serving_unit: "unit",
                estimated_weight_g: 250,
                base_calories: 500,
                base_protein_g: 35,
                base_carbs_g: 4,
                base_fat_g: 30,
                base_fiber_g: 0,
                estimated: true,
                confidence: 0.7,
                assumptions: ["בשר שווארמה בלבד"],
                nutrition_source: "ai_estimate",
                needs_review: false,
              }],
            }),
          }],
        },
      }],
      usageMetadata: { promptTokenCount: 20, candidatesTokenCount: 40 },
    }), { status: 200 })) as typeof fetch,
  });
  assertEquals(filled.items[0].name, "שווארמה בצלחת ללא אורז וללא סלט");
  assertEquals(filled.items[0].base_calories, 500);
  assertEquals(filled.items[0].needs_review, false);
  assertEquals(filled.items[1].food_item_id, "rice");
  assertEquals(filled.items[2].food_item_id, "salad");
});

Deno.test("excluding a known side with extra words does not force review", async () => {
  const plateCatalog: ResolverCatalog = {
    ...catalog,
    foods: [
      ...catalog.foods,
      { id: "rice", name: "אורז", serving_amount: 100, serving_unit: "gram", archived: false },
    ],
  };
  const draft = resolveHealthText("שווארמה בצלחת עם אורז וסלט", plateCatalog);
  assertEquals(draft.items.map((item) => item.name), ["שווארמה בצלחת", "אורז", "סלט"]);
  const filled = await fillUnresolvedItems(draft.items, plateCatalog, {
    config: readGeminiConfig({
      get(name: string) {
        if (name === "GEMINI_API_KEY") return "test-key";
        return undefined;
      },
    }),
    reserve: async () => true,
    fetchImpl: (async (_input, init) => {
      const body = String(init?.body ?? "");
      const salad = body.includes("סלט") && !body.includes("שווארמה");
      const item = salad
        ? {
          name: "סלט",
          brand: null,
          quantity: 1,
          serving_amount: 150,
          serving_unit: "gram",
          estimated_weight_g: 150,
          base_calories: 30,
          base_protein_g: 1,
          base_carbs_g: 6,
          base_fat_g: 0.2,
          base_fiber_g: 2,
          estimated: true,
          confidence: 0.6,
          assumptions: ["סלט ירקות"],
          nutrition_source: "ai_estimate",
          needs_review: false,
        }
        : {
          name: "שווארמה בצלחת",
          brand: null,
          quantity: 1,
          serving_amount: 1,
          serving_unit: "unit",
          estimated_weight_g: 300,
          base_calories: 450,
          base_protein_g: 35,
          base_carbs_g: 8,
          base_fat_g: 28,
          base_fiber_g: 1,
          estimated: true,
          confidence: 0.6,
          assumptions: ["הערכת מנת שווארמה בצלחת ללא תוספת אורז"],
          nutrition_source: "ai_estimate",
          needs_review: false,
        };
      return new Response(JSON.stringify({
        candidates: [{ content: { parts: [{ text: JSON.stringify({ items: [item] }) }] } }],
        usageMetadata: { promptTokenCount: 20, candidatesTokenCount: 40 },
      }), { status: 200 });
    }) as typeof fetch,
  });
  assertEquals(filled.items.map((item) => item.name), ["שווארמה בצלחת", "אורז", "סלט"]);
  assertEquals(filled.items[0].needs_review, false);
  assertEquals(filled.items[0].base_calories, 450);
  assertEquals(filled.items[1].food_item_id, "rice");
  assertEquals(filled.items[2].base_calories, 30);
});

Deno.test("half serving already in the estimate is not halved again", async () => {
  const draft = resolveHealthText("חצי אבוקדו", catalog);
  const filled = await fillUnresolvedItems(draft.items, catalog, {
    config: readGeminiConfig({
      get(name: string) {
        if (name === "GEMINI_API_KEY") return "test-key";
        return undefined;
      },
    }),
    reserve: async () => true,
    fetchImpl: (async () => new Response(JSON.stringify({
      candidates: [{
        content: {
          parts: [{
            text: JSON.stringify({
              items: [{
                name: "אבוקדו",
                brand: null,
                quantity: 1,
                serving_amount: 0.5,
                serving_unit: "unit",
                estimated_weight_g: 75,
                base_calories: 120,
                base_protein_g: 1.5,
                base_carbs_g: 6,
                base_fat_g: 11,
                base_fiber_g: 5,
                estimated: true,
                confidence: 0.8,
                assumptions: ["חצי אבוקדו"],
                nutrition_source: "ai_estimate",
                needs_review: false,
              }],
            }),
          }],
        },
      }],
      usageMetadata: { promptTokenCount: 12, candidatesTokenCount: 20 },
    }), { status: 200 })) as typeof fetch,
  });
  assertEquals(filled.items[0].quantity, 1);
  assertEquals(filled.items[0].serving_amount, 0.5);
});

Deno.test("disabled gemini leaves the unresolved item", async () => {
  const result = await estimateMealWithGemini("חביתה", readGeminiConfig({
    get(name: string) {
      if (name === "GEMINI_ENABLED") return "false";
      return undefined;
    },
  }));
  assertEquals(result.ok, false);
  assertEquals(result.error, "gemini_disabled");
});
