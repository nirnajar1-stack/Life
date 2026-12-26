export type NutrientSet = {
  calories: number | null;
  protein_g: number | null;
  carbs_g: number | null;
  fat_g: number | null;
  fiber_g: number | null;
};

export type ScaleInput = {
  quantity: number;
  servingAmount: number;
  servingUnit: string;
  baseAmount: number;
  baseUnit: string;
  conversionFactor?: number | null;
};

// Eaten amount is quantity * servingAmount, in servingUnit.
// Base nutrients describe baseAmount of baseUnit.
// factor = eaten amount converted into the base unit, divided by baseAmount.
// A unit change is allowed only when servingUnit equals baseUnit, or a positive conversion factor is supplied.
export function nutritionFactor(input: ScaleInput): number | null {
  if (!(input.quantity > 0) || !(input.servingAmount > 0) || !(input.baseAmount > 0)) {
    return null;
  }
  const eaten = input.quantity * input.servingAmount;
  if (input.servingUnit === input.baseUnit) {
    return eaten / input.baseAmount;
  }
  const conversion = input.conversionFactor;
  if (conversion == null || !(conversion > 0)) return null;
  return (eaten * conversion) / input.baseAmount;
}

export function scaleNutrients(base: NutrientSet, factor: number | null): NutrientSet {
  const scale = (value: number | null): number | null => {
    if (value == null || factor == null) return null;
    return Math.round(value * factor * 10000) / 10000;
  };
  return {
    calories: scale(base.calories),
    protein_g: scale(base.protein_g),
    carbs_g: scale(base.carbs_g),
    fat_g: scale(base.fat_g),
    fiber_g: scale(base.fiber_g),
  };
}

export function nutrientsComplete(values: NutrientSet): boolean {
  return values.calories != null &&
    values.protein_g != null &&
    values.carbs_g != null &&
    values.fat_g != null &&
    values.fiber_g != null;
}
