import { assertEquals } from "jsr:@std/assert@1";
import { nutritionFactor, nutrientsComplete, scaleNutrients } from "./health_nutrition.ts";

Deno.test("one egg from a base serving of two eggs", () => {
  const factor = nutritionFactor({
    quantity: 1,
    servingAmount: 1,
    servingUnit: "unit",
    baseAmount: 2,
    baseUnit: "unit",
  });
  assertEquals(factor, 0.5);
  assertEquals(scaleNutrients({
    calories: 180,
    protein_g: 12,
    carbs_g: 1,
    fat_g: 14,
    fiber_g: 0,
  }, factor).calories, 90);
});

Deno.test("150 grams from values per 100 grams", () => {
  const factor = nutritionFactor({
    quantity: 150,
    servingAmount: 1,
    servingUnit: "gram",
    baseAmount: 100,
    baseUnit: "gram",
  });
  assertEquals(factor, 1.5);
  assertEquals(scaleNutrients({
    calories: 120,
    protein_g: 4,
    carbs_g: 20,
    fat_g: 2,
    fiber_g: 1,
  }, factor).calories, 180);
});

Deno.test("half serving scales every nutrient", () => {
  const factor = nutritionFactor({
    quantity: 0.5,
    servingAmount: 1,
    servingUnit: "unit",
    baseAmount: 1,
    baseUnit: "unit",
  });
  assertEquals(factor, 0.5);
});

Deno.test("unit change needs a positive conversion factor", () => {
  assertEquals(nutritionFactor({
    quantity: 1,
    servingAmount: 1,
    servingUnit: "unit",
    baseAmount: 100,
    baseUnit: "gram",
  }), null);
  assertEquals(nutritionFactor({
    quantity: 1,
    servingAmount: 1,
    servingUnit: "unit",
    baseAmount: 100,
    baseUnit: "gram",
    conversionFactor: 120,
  }), 1.2);
});

Deno.test("missing nutrients stay missing", () => {
  const scaled = scaleNutrients({
    calories: null,
    protein_g: 4,
    carbs_g: 20,
    fat_g: 2,
    fiber_g: 1,
  }, 1.5);
  assertEquals(scaled.calories, null);
  assertEquals(nutrientsComplete(scaled), false);
});
