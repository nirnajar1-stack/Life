// Prepared live Gemini check. Default mode prints the plan and does not call Gemini.
// Run only after a paid test key is set, with HEALTH_GEMINI_LIVE=1.
const meals = [
  "בננה וחביתה",
  "קפה הפוך בינוני",
  "150 גרם אורז ו־200 גרם חזה עוף",
  "מעדן חלבון ובננה",
  "שווארמה בצלחת עם אורז וסלט",
];

const live = (Deno.env.get("HEALTH_GEMINI_LIVE") ?? "") === "1";
const base = Deno.env.get("HEALTH_EDGE_URL") ?? "";
const apiKey = Deno.env.get("GEMINI_API_KEY") ?? "";

if (!live) {
  console.log(JSON.stringify({
    prepared: true,
    ran: false,
    reason: "live Gemini calls stay off until HEALTH_GEMINI_LIVE=1 and a paid test key are set",
    model: Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite",
    meals,
    checks: [
      "identification",
      "quantities",
      "estimated values",
      "latency_ms",
      "prompt_tokens",
      "output_tokens",
      "cost_usd",
    ],
    pricing_usd_per_million: { input: 0.3, output: 2.5 },
  }, null, 2));
  Deno.exit(0);
}

if (!base || base.includes("supabase.co")) {
  throw new Error("live Gemini check must use the local edge URL");
}
if (!apiKey) {
  throw new Error("GEMINI_API_KEY is required for the live check");
}
if ((Deno.env.get("HEALTH_GEMINI_MOCK") ?? "") === "1") {
  throw new Error("live check cannot run while HEALTH_GEMINI_MOCK=1");
}

const anon = Deno.env.get("HEALTH_ANON_KEY") ?? "";
const email = Deno.env.get("HEALTH_USER_A_EMAIL") ?? "";
const password = Deno.env.get("HEALTH_USER_A_PASSWORD") ?? "";
if (!anon || !email || !password) {
  throw new Error("local live-test env is incomplete");
}

const login = await fetch(`${base}/auth/v1/token?grant_type=password`, {
  method: "POST",
  headers: { apikey: anon, "Content-Type": "application/json" },
  body: JSON.stringify({ email, password }),
});
const session = await login.json();
if (!login.ok || typeof session.access_token !== "string") {
  throw new Error(`login failed: ${login.status}`);
}

const results = [];
for (const meal of meals) {
  const started = Date.now();
  const response = await fetch(`${base}/functions/v1/health-intake`, {
    method: "POST",
    headers: {
      apikey: anon,
      Authorization: `Bearer ${session.access_token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ raw_text: meal }),
  });
  const payload = await response.json();
  const draft = payload.draft as Record<string, unknown> | undefined;
  results.push({
    meal,
    status: response.status,
    latency_ms: Date.now() - started,
    gemini: payload.gemini ?? null,
    items: draft?.items ?? null,
  });
  if (typeof draft?.id === "string") {
    await fetch(`${base}/functions/v1/health-draft`, {
      method: "POST",
      headers: {
        apikey: anon,
        Authorization: `Bearer ${session.access_token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ action: "discard", draft_id: draft.id }),
    });
  }
}

console.log(JSON.stringify({
  ran: true,
  model: Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite",
  note: "token counts and cost are read from health_ai_calls after this run",
  pricing_usd_per_million: { input: 0.3, output: 2.5 },
  results,
}, null, 2));
