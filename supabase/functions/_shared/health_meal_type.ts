export type MealTypeSource = "user" | "package" | "time_suggestion";

const MEAL_TYPES = new Set(["breakfast", "snack", "lunch", "dinner", "other"]);

export function isMealType(value: string | null | undefined): value is string {
  return value != null && MEAL_TYPES.has(value);
}

export function jerusalemClockMinutes(eatenAt: Date): number {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Jerusalem",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(eatenAt);
  const hour = Number(parts.find((part) => part.type === "hour")?.value ?? "0");
  const minute = Number(parts.find((part) => part.type === "minute")?.value ?? "0");
  return hour * 60 + minute;
}

export function suggestMealTypeByTime(eatenAt: Date): string {
  const minutes = jerusalemClockMinutes(eatenAt);
  if (minutes >= 5 * 60 && minutes < 10 * 60 + 30) return "breakfast";
  if (minutes >= 10 * 60 + 30 && minutes < 12 * 60) return "snack";
  if (minutes >= 12 * 60 && minutes < 16 * 60) return "lunch";
  if (minutes >= 16 * 60 && minutes < 17 * 60 + 30) return "snack";
  if (minutes >= 17 * 60 + 30 && minutes < 21 * 60 + 30) return "dinner";
  return "snack";
}

export function resolveMealType(input: {
  userMealType?: string | null;
  packageMealType?: string | null;
  eatenAt: Date;
}): { mealType: string; mealTypeSource: MealTypeSource } {
  if (isMealType(input.userMealType)) {
    return { mealType: input.userMealType, mealTypeSource: "user" };
  }
  if (isMealType(input.packageMealType)) {
    return { mealType: input.packageMealType, mealTypeSource: "package" };
  }
  return {
    mealType: suggestMealTypeByTime(input.eatenAt),
    mealTypeSource: "time_suggestion",
  };
}
