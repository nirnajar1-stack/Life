// Local Telegram checks. Do not point this file at Production.
const base = Deno.env.get("HEALTH_EDGE_URL") ?? "";
const anon = Deno.env.get("HEALTH_ANON_KEY") ?? "";
const emailA = Deno.env.get("HEALTH_USER_A_EMAIL") ?? "";
const passwordA = Deno.env.get("HEALTH_USER_A_PASSWORD") ?? "";
const emailB = Deno.env.get("HEALTH_USER_B_EMAIL") ?? "";
const passwordB = Deno.env.get("HEALTH_USER_B_PASSWORD") ?? "";
const secret = Deno.env.get("HEALTH_TELEGRAM_WEBHOOK_SECRET") ?? "";
const botId = Deno.env.get("HEALTH_TELEGRAM_BOT_ID") ?? "";

if (!base || !anon || !emailA || !passwordA || !emailB || !passwordB || !secret || !botId) {
  throw new Error("local telegram test env is incomplete");
}
if (base.includes("supabase.co")) {
  throw new Error("refusing to run telegram tests against a hosted project");
}

function assert(condition: unknown, message: string): void {
  if (!condition) throw new Error(message);
}

async function login(email: string, password: string): Promise<string> {
  const response = await fetch(`${base}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: anon, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password }),
  });
  const payload = await response.json();
  if (!response.ok || typeof payload.access_token !== "string") {
    throw new Error(`login failed for ${email}: ${response.status}`);
  }
  return payload.access_token;
}

async function rpc(token: string, name: string, body: Record<string, unknown> = {}) {
  const response = await fetch(`${base}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      apikey: anon,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });
  const payload = await response.json();
  if (!response.ok) throw new Error(`${name} failed: ${response.status} ${JSON.stringify(payload)}`);
  return payload as Record<string, unknown>;
}

async function telegram(
  update: Record<string, unknown>,
  headerSecret = secret,
): Promise<{ status: number; payload: Record<string, unknown> }> {
  const response = await fetch(`${base}/functions/v1/health-telegram`, {
    method: "POST",
    headers: {
      apikey: anon,
      "Content-Type": "application/json",
      "x-life-health-secret": headerSecret,
    },
    body: JSON.stringify({ bot_id: botId, update }),
  });
  return { status: response.status, payload: await response.json() };
}

function message(updateId: number, messageId: number, chatId: number, text: string) {
  return {
    update_id: updateId,
    message: {
      message_id: messageId,
      text,
      chat: { id: chatId, type: "private" },
      from: { id: chatId },
    },
  };
}

const run = Date.now();
// Fresh chats per run, so drafts left open by an earlier run do not interfere.
const chatA = run % 1e9;
const chatB = chatA + 1;
const tokenA = await login(emailA, passwordA);
const tokenB = await login(emailB, passwordB);
await rpc(tokenA, "health_unlink_telegram");
await rpc(tokenB, "health_unlink_telegram");

const denied = await telegram(message(run + 1, run + 1, chatA, "בננה"), "wrong-secret");
assert(denied.status === 401, `bad secret should be 401, got ${denied.status}`);

const created = await rpc(tokenA, "health_create_telegram_link_code");
const code = String(created.code);
const linked = await telegram(message(run + 10, run + 10, chatA, code));
assert(linked.status === 200, `link failed: ${JSON.stringify(linked.payload)}`);
assert(String((linked.payload.reply as Record<string, unknown>).text).includes("קושר"), "link reply");

const reused = await telegram(message(run + 11, run + 11, chatB, code));
assert(
  String((reused.payload.reply as Record<string, unknown>).text).includes("לא תקף"),
  "reused code must fail",
);

const meal = await telegram(message(run + 12, run + 12, chatA, "אכלתי בננה"));
const mealReply = meal.payload.reply as Record<string, unknown>;
assert(meal.status === 200, `meal failed: ${JSON.stringify(meal.payload)}`);
assert(String(mealReply.text).includes("בננה"), `meal reply missing banana: ${mealReply.text}`);
assert(String(mealReply.text).includes("מנה") || String(mealReply.text).includes("יחידה"), "quantity wording");
const markup = mealReply.reply_markup as { inline_keyboard: Array<Array<{ callback_data: string }>> };
const confirmId = markup.inline_keyboard[0][0].callback_data;

const replay = await telegram(message(run + 12, run + 12, chatA, "אכלתי בננה"));
assert(replay.payload.replay === true, "same update must replay");

const added = await telegram(message(run + 13, run + 13, chatA, "תוסיף עוד בננה"));
const addedReply = added.payload.reply as Record<string, unknown>;
assert(
  String(addedReply.text).split("• בננה").length >= 3,
  `add should keep a second banana line: ${addedReply.text}`,
);

const stale = await telegram({
  update_id: run + 14,
  callback_query: {
    id: "cb-stale",
    data: confirmId,
    from: { id: chatA },
    message: { chat: { id: chatA, type: "private" } },
  },
});
assert(
  String((stale.payload.reply as Record<string, unknown>).text).includes("השתנתה"),
  `stale button must not confirm: ${JSON.stringify(stale.payload)}`,
);

const half = await telegram(message(run + 15, run + 15, chatA, "בעצם אכלתי חצי מנה"));
assert(
  String((half.payload.reply as Record<string, unknown>).text).includes("0.5"),
  `half serving reply: ${(half.payload.reply as Record<string, unknown>).text}`,
);

const freshMarkup = (half.payload.reply as Record<string, unknown>).reply_markup as {
  inline_keyboard: Array<Array<{ callback_data: string }>>;
};
const freshConfirm = freshMarkup.inline_keyboard[0][0].callback_data;
const confirmed = await telegram({
  update_id: run + 16,
  callback_query: {
    id: "cb-ok",
    data: freshConfirm,
    from: { id: chatA },
    message: { chat: { id: chatA, type: "private" } },
  },
});
assert(
  String((confirmed.payload.reply as Record<string, unknown>).text).includes("נשמר"),
  `confirm failed: ${JSON.stringify(confirmed.payload)}`,
);

const second = await telegram(message(run + 17, run + 17, chatA, "שתיתי חלב"));
const third = await telegram(message(run + 18, run + 18, chatA, "אכלתי בננה"));
assert(second.status === 200 && third.status === 200, "two drafts should open");
const choice = await telegram(message(run + 19, run + 19, chatA, "תוסיף עוד בננה"));
assert(
  String((choice.payload.reply as Record<string, unknown>).text).includes("יותר מטיוטה"),
  `multiple drafts must ask: ${JSON.stringify(choice.payload)}`,
);

const stranger = await telegram(message(run + 20, run + 20, chatB, "מה אכלתי היום?"));
assert(
  String((stranger.payload.reply as Record<string, unknown>).text).includes("לקשר"),
  "unlinked chat must not read meals",
);

const today = await telegram(message(run + 21, run + 21, chatA, "/today"));
assert(today.status === 200, "today command");
const week = await telegram(message(run + 22, run + 22, chatA, "כמה חלבון אכלתי השבוע?"));
assert(String((week.payload.reply as Record<string, unknown>).text).includes("חלבון"), "week protein");

await rpc(tokenA, "health_set_telegram_enabled", { p_enabled: false });
const disabled = await telegram(message(run + 23, run + 23, chatA, "/help"));
assert(
  String((disabled.payload.reply as Record<string, unknown>).text).includes("כבויה"),
  "disabled integration must stop",
);
await rpc(tokenA, "health_unlink_telegram");
const unlinked = await telegram(message(run + 24, run + 24, chatA, "/today"));
assert(
  String((unlinked.payload.reply as Record<string, unknown>).text).includes("לקשר"),
  "unlink must drop the mapping",
);

console.log(JSON.stringify({ ok: true, linked_chat: chatA }));
