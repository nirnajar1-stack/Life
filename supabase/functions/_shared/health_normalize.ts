const FINAL_LETTERS: Record<string, string> = {
  "ך": "כ",
  "ם": "מ",
  "ן": "נ",
  "ף": "פ",
  "ץ": "צ",
};

export function normalizeHealthText(input: string): string {
  const withoutMarks = input.normalize("NFKD").replace(/\p{M}/gu, "");
  const lowered = withoutMarks.toLowerCase();
  const finals = lowered.replace(/[ךםןףץ]/g, (letter) => FINAL_LETTERS[letter] ?? letter);
  const cleaned = finals.replace(/[^\p{L}\p{N}.\s]/gu, " ");
  return cleaned.replace(/\s+/g, " ").trim();
}

export function singularFallback(normalized: string): string | null {
  if (normalized.endsWith("ים") && normalized.length > 2) {
    return normalized.slice(0, -2);
  }
  if (normalized.endsWith("ות") && normalized.length > 2) {
    return normalized.slice(0, -2);
  }
  return null;
}
