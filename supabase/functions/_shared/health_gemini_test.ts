import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  estimateMealWithGemini,
  mockGeminiItems,
  readGeminiConfig,
  validateGeminiItems,
} from "./health_gemini.ts";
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
