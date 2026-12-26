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
