import { fillUnresolvedItems } from "../_shared/health_gemini_fill.ts";
import { readGeminiConfig } from "../_shared/health_gemini.ts";
import { resolveMealType } from "../_shared/health_meal_type.ts";
import {
  bodyHasUserId,
  callHealthRpc,
  jsonResponse,
  readJson,
  serviceClient,
} from "../_shared/health_http.ts";
import {
  resolveHealthText,
  type ResolvedItem,
  type ResolverCatalog,
} from "../_shared/health_resolver.ts";
import {
  blockLabel,
  correctionKind,
  correctionTarget,
  extractMealContext,
  formatDraftMessage,
  helpText,
  parseTelegramIntent,
  secretsMatch,
} from "../_shared/health_telegram.ts";
import { normalizeHealthText } from "../_shared/health_normalize.ts";

const localPort = Number(Deno.env.get("HEALTH_FUNCTION_PORT") ?? "");

type Reply = {
  chat_id: string;
  text: string;
  reply_markup?: { inline_keyboard: Array<Array<{ text: string; callback_data: string }>> };
  callback_query_id?: string;
};

type Draft = Record<string, unknown>;

Deno.serve(localPort ? { port: localPort } : {}, async (req) => {
  if (req.method !== "POST") return jsonResponse({ error: "method_not_allowed" }, 405);

  const expected = Deno.env.get("HEALTH_TELEGRAM_WEBHOOK_SECRET") ?? "";
  const botId = Deno.env.get("HEALTH_TELEGRAM_BOT_ID") ?? "";
  if (!expected || !botId) return jsonResponse({ error: "telegram_not_configured" }, 503);
  if (!secretsMatch(expected, req.headers.get("x-life-health-secret"))) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }
  const telegramSecret = Deno.env.get("HEALTH_TELEGRAM_SECRET_TOKEN") ?? "";
  const telegramHeader = req.headers.get("x-telegram-bot-api-secret-token");
  if (telegramSecret && telegramHeader && !secretsMatch(telegramSecret, telegramHeader)) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  let body: Record<string, unknown>;
  try {
    body = await readJson(req);
  } catch {
    return jsonResponse({ error: "invalid_json" }, 400);
  }
  if (bodyHasUserId(body)) return jsonResponse({ error: "user_id_not_allowed" }, 400);
  if (typeof body.bot_id === "string" && body.bot_id !== botId) {
    return jsonResponse({ error: "wrong_bot" }, 403);
  }

  const update = (body.update && typeof body.update === "object"
    ? body.update
    : body) as Record<string, unknown>;
  const updateId = Number(update.update_id);
  if (!Number.isFinite(updateId)) return jsonResponse({ error: "update_id_required" }, 400);

  const message = asRecord(update.message);
  const callback = asRecord(update.callback_query);
  const chat = asRecord(message?.chat) ?? asRecord(asRecord(callback?.message)?.chat);
  const from = asRecord(message?.from) ?? asRecord(callback?.from);
  const chatId = chat?.id == null ? "" : String(chat.id);
  const telegramUserId = from?.id == null ? "" : String(from.id);
  const messageId = message?.message_id != null
    ? String(message.message_id)
    : callback?.id != null
    ? String(callback.id)
    : null;

  const admin = serviceClient();
  let claimed = false;
  try {
    const claim = await callHealthRpc<Record<string, unknown>>(admin, "health_claim_telegram_update", {
      p_bot_id: botId,
      p_update_id: updateId,
      p_chat_id: chatId || null,
      p_message_id: messageId,
    });
    if (claim.state === "replay") {
      return jsonResponse({ ok: true, replay: true, reply: claim.reply });
    }
    if (claim.state === "busy") {
      return jsonResponse({ error: "update_in_progress" }, 503);
    }
    claimed = true;

    const reply = await handleUpdate({
      admin,
      botId,
      chat,
      chatId,
      telegramUserId,
      message,
      callback,
      messageId,
    });
    await callHealthRpc(admin, "health_finish_telegram_update", {
      p_bot_id: botId,
      p_update_id: updateId,
      p_status: "done",
      p_reply: reply,
    });
    console.log(JSON.stringify({ event: "health_telegram", update_id: updateId, replied: reply != null }));
    return jsonResponse({ ok: true, replay: false, reply });
  } catch (error) {
    if (claimed) {
      await callHealthRpc(admin, "health_finish_telegram_update", {
        p_bot_id: botId,
        p_update_id: updateId,
        p_status: "failed",
        p_reply: null,
      }).catch(() => undefined);
    }
    const messageText = error instanceof Error ? error.message : "telegram_failed";
    console.log(JSON.stringify({ event: "health_telegram_error", update_id: updateId, error: messageText }));
    return jsonResponse({ error: "telegram_failed" }, 500);
  }
});

async function handleUpdate(input: {
  admin: ReturnType<typeof serviceClient>;
  botId: string;
  chat: Record<string, unknown> | null;
  chatId: string;
  telegramUserId: string;
  message: Record<string, unknown> | null;
  callback: Record<string, unknown> | null;
  messageId: string | null;
}): Promise<Reply | null> {
  const { admin, botId, chatId, telegramUserId } = input;
  if (!chatId || !telegramUserId) return null;
  if (input.chat?.type !== "private" || chatId !== telegramUserId) {
    return { chat_id: chatId, text: "Life Health עובד רק בשיחה פרטית עם הבוט." };
  }

  if (input.callback) {
    return await handleCallback(input);
  }

  const text = typeof input.message?.text === "string" ? input.message.text.trim() : "";
  if (!text) {
    return { chat_id: chatId, text: "אפשר לשלוח טקסט בלבד. תמונות עדיין לא נתמכות." };
  }

  const intent = parseTelegramIntent(text);
  if (intent.kind === "link") {
    const consumed = await callHealthRpc<Record<string, unknown>>(admin, "health_consume_telegram_link", {
      p_code: intent.code,
      p_telegram_user_id: telegramUserId,
      p_chat_id: chatId,
      p_bot_id: botId,
    });
    if (consumed.ok === true) {
      return { chat_id: chatId, text: "החשבון קושר. אפשר לכתוב ארוחה, או /help." };
    }
    if (consumed.error === "link_locked") {
      return { chat_id: chatId, text: "יותר מדי ניסיונות. נסה שוב בעוד רבע שעה." };
    }
    if (consumed.error === "already_linked") {
      return { chat_id: chatId, text: "החשבון או הצ׳אט כבר מקושרים. נתק קודם מהאפליקציה." };
    }
    return { chat_id: chatId, text: "קוד הקישור לא תקף. צור קוד חדש באפליקציה." };
  }

  const link = await callHealthRpc<Record<string, unknown> | null>(admin, "health_lookup_telegram_link", {
    p_telegram_user_id: telegramUserId,
    p_chat_id: chatId,
    p_bot_id: botId,
  });
  if (!link?.user_id) {
    return {
      chat_id: chatId,
      text: "כדי לקשר את החשבון, פתח את Life Health באפליקציה ושלח לכאן את קוד הקישור.",
    };
  }
  if (link.enabled !== true) {
    return { chat_id: chatId, text: "האינטגרציה כבויה. אפשר להפעיל אותה שוב באפליקציה." };
  }

  const userId = String(link.user_id);
  if (intent.kind === "help") return { chat_id: chatId, text: helpText() };
  if (intent.kind === "today") return { chat_id: chatId, text: await daySummary(admin, userId) };
  if (intent.kind === "week") return { chat_id: chatId, text: await weekSummary(admin, userId) };
  if (intent.kind === "packages") return { chat_id: chatId, text: await packageList(admin, userId) };

  if (intent.kind === "add_package") {
    const draft = await createPackageDraft(admin, userId, botId, chatId, input.messageId, intent.name);
    if (!draft) return { chat_id: chatId, text: "לא מצאתי חבילה בשם הזה." };
    return await draftReply(admin, userId, botId, telegramUserId, chatId, draft);
  }

  if (intent.kind === "confirm" || intent.kind === "discard") {
    const drafts = await openTelegramDrafts(admin, userId, botId, chatId);
    if (drafts.length === 0) return { chat_id: chatId, text: "אין טיוטה פתוחה." };
    if (drafts.length > 1) {
      return await chooseDraftReply(admin, userId, botId, telegramUserId, chatId, drafts, {
        kind: intent.kind,
      });
    }
    return intent.kind === "confirm"
      ? await confirmDraft(admin, userId, String(drafts[0].id))
      : await discardDraft(admin, userId, chatId, String(drafts[0].id));
  }

  if (intent.kind === "correct") {
    const drafts = await openTelegramDrafts(admin, userId, botId, chatId);
    if (drafts.length === 0) return { chat_id: chatId, text: "אין טיוטה פתוחה לתיקון." };
    if (drafts.length > 1) {
      return await chooseDraftReply(admin, userId, botId, telegramUserId, chatId, drafts, {
        kind: "correct",
        text: intent.text,
      });
    }
    try {
      const updated = await applyCorrection(admin, userId, drafts[0], intent.text);
      return await draftReply(admin, userId, botId, telegramUserId, chatId, updated);
    } catch (error) {
      if (error instanceof Error && error.message === "correction_removed_all") {
        return { chat_id: chatId, text: "התיקון היה מוחק את כל הפריטים. הטיוטה נשארה כמו שהיא." };
      }
      throw error;
    }
  }

  const existing = input.messageId
    ? await findDraftByMessage(admin, userId, botId, chatId, input.messageId)
    : null;
  if (existing?.status === "confirmed") {
    return { chat_id: chatId, text: "ההודעה הזו כבר נשמרה כארוחה." };
  }
  if (existing?.status === "open") {
    return await draftReply(admin, userId, botId, telegramUserId, chatId, existing);
  }

  const draft = await createMealDraft(admin, userId, botId, chatId, input.messageId, text);
  return await draftReply(admin, userId, botId, telegramUserId, chatId, draft);
}

async function handleCallback(input: {
  admin: ReturnType<typeof serviceClient>;
  botId: string;
  chatId: string;
  telegramUserId: string;
  callback: Record<string, unknown> | null;
}): Promise<Reply> {
  const callbackId = String(input.callback?.id ?? "");
  const data = typeof input.callback?.data === "string" ? input.callback.data : "";
  const base = { chat_id: input.chatId, callback_query_id: callbackId };
  const link = await callHealthRpc<Record<string, unknown> | null>(input.admin, "health_lookup_telegram_link", {
    p_telegram_user_id: input.telegramUserId,
    p_chat_id: input.chatId,
    p_bot_id: input.botId,
  });
  if (!link?.user_id || link.enabled !== true) {
    return { ...base, text: "החשבון לא מקושר או שהאינטגרציה כבויה." };
  }
  const userId = String(link.user_id);
  const consumed = await callHealthRpc<Record<string, unknown>>(input.admin, "health_consume_telegram_action", {
    p_action_id: data,
    p_user_id: userId,
    p_bot_id: input.botId,
    p_telegram_user_id: input.telegramUserId,
    p_chat_id: input.chatId,
  });
  if (consumed.error === "stale_action") {
    const draft = await callHealthRpc<Draft | null>(input.admin, "health_read_draft", {
      p_user_id: userId,
      p_draft_id: consumed.draft_id,
    });
    if (!draft || draft.status !== "open") {
      return { ...base, text: "הכפתור כבר לא בתוקף. הטיוטה השתנתה או נסגרה." };
    }
    const fresh = await draftReply(
      input.admin,
      userId,
      input.botId,
      input.telegramUserId,
      input.chatId,
      draft,
    );
    return { ...fresh, callback_query_id: callbackId, text: `הטיוטה השתנתה מאז הכפתור.\n${fresh.text}` };
  }
  if (consumed.ok !== true) {
    return { ...base, text: "הכפתור כבר לא בתוקף." };
  }

  const draftId = String(consumed.draft_id);
  if (consumed.action === "confirm") {
    const reply = await confirmDraft(input.admin, userId, draftId);
    return { ...reply, callback_query_id: callbackId };
  }
  if (consumed.action === "discard") {
    const reply = await discardDraft(input.admin, userId, input.chatId, draftId);
    return { ...reply, callback_query_id: callbackId };
  }

  const payload = asRecord(consumed.payload) ?? {};
  const draft = await ownedDraft(input.admin, userId, input.botId, input.chatId, draftId);
  if (!draft) return { ...base, text: "הטיוטה לא נמצאה." };
  if (payload.kind === "confirm") {
    const reply = await confirmDraft(input.admin, userId, draftId);
    return { ...reply, callback_query_id: callbackId };
  }
  if (payload.kind === "discard") {
    const reply = await discardDraft(input.admin, userId, input.chatId, draftId);
    return { ...reply, callback_query_id: callbackId };
  }
  if (payload.kind === "correct" && typeof payload.text === "string") {
    let updated: Draft;
    try {
      updated = await applyCorrection(input.admin, userId, draft, payload.text);
    } catch (error) {
      if (error instanceof Error && error.message === "correction_removed_all") {
        return { ...base, text: "התיקון היה מוחק את כל הפריטים. הטיוטה נשארה כמו שהיא." };
      }
      throw error;
    }
    const reply = await draftReply(
      input.admin,
      userId,
      input.botId,
      input.telegramUserId,
      input.chatId,
      updated,
    );
    return { ...reply, callback_query_id: callbackId };
  }
  return { ...base, text: "הפעולה לא הושלמה." };
}

async function createMealDraft(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  botId: string,
  chatId: string,
  messageId: string | null,
  rawText: string,
): Promise<Draft> {
  const context = extractMealContext(rawText);
  const catalog = await callHealthRpc<ResolverCatalog>(admin, "health_load_catalog", { p_user_id: userId });
  const resolved = resolveHealthText(context.foodText || rawText, catalog);
  const filled = await fillItems(admin, userId, resolved.items, catalog);
  const meal = resolveMealType({
    packageMealType: resolved.packageMealType,
    eatenAt: context.eatenAt,
  });
  return await callHealthRpc<Draft>(admin, "health_create_draft", {
    p_user_id: userId,
    p_name: resolved.name || context.foodText || rawText,
    p_meal_type: meal.mealType,
    p_meal_type_source: meal.mealTypeSource,
    p_eaten_at: context.eatenAt.toISOString(),
    p_raw_text: rawText,
    p_matched_package_id: resolved.matchedPackageId,
    p_confidence: resolved.confidence,
    p_items: filled,
    p_source: "telegram_text",
    p_telegram_bot_id: botId,
    p_telegram_chat_id: chatId,
    p_telegram_message_id: messageId,
  });
}

async function createPackageDraft(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  botId: string,
  chatId: string,
  messageId: string | null,
  name: string,
): Promise<Draft | null> {
  const catalog = await callHealthRpc<ResolverCatalog>(admin, "health_load_catalog", { p_user_id: userId });
  const wanted = normalizeHealthText(name.replace(/[.?!,;:]+/g, " "));
  const matches = catalog.packages.filter((mealPackage) =>
    !mealPackage.archived && normalizeHealthText(mealPackage.name) === wanted
  );
  if (matches.length !== 1) return null;
  const resolved = resolveHealthText(matches[0].name, catalog);
  const meal = resolveMealType({
    packageMealType: resolved.packageMealType,
    eatenAt: new Date(),
  });
  return await callHealthRpc<Draft>(admin, "health_create_draft", {
    p_user_id: userId,
    p_name: matches[0].name,
    p_meal_type: meal.mealType,
    p_meal_type_source: meal.mealTypeSource,
    p_eaten_at: new Date().toISOString(),
    p_raw_text: name,
    p_matched_package_id: matches[0].id,
    p_confidence: 1,
    p_items: resolved.items,
    p_source: "telegram_text",
    p_telegram_bot_id: botId,
    p_telegram_chat_id: chatId,
    p_telegram_message_id: messageId,
  });
}

async function fillItems(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  items: ResolvedItem[],
  catalog: ResolverCatalog,
): Promise<unknown[]> {
  const config = readGeminiConfig();
  const filled = await fillUnresolvedItems(items, catalog, {
    config,
    reserve: async () => {
      const reserved = await callHealthRpc<{ allowed?: boolean }>(admin, "health_reserve_ai_call", {
        p_user_id: userId,
        p_daily_limit: config.dailyLimit,
        p_monthly_limit: config.monthlyLimit,
      });
      return reserved.allowed === true;
    },
  });
  for (const call of filled.calls) {
    await callHealthRpc(admin, "health_log_ai_call", {
      p_user_id: userId,
      p_model: call.model,
      p_latency_ms: call.latencyMs,
      p_prompt_tokens: call.promptTokens,
      p_output_tokens: call.outputTokens,
      p_status: call.ok ? "ok" : "error",
      p_error_code: call.error,
    });
  }
  return filled.items;
}

async function applyCorrection(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  draft: Draft,
  text: string,
): Promise<Draft> {
  const items = Array.isArray(draft.items) ? [...draft.items as Array<Record<string, unknown>>] : [];
  const kind = correctionKind(text);
  let next = items;
  if (kind === "half") {
    next = items.map((item) => ({ ...item, quantity: Number(item.quantity ?? 1) * 0.5 }));
  } else if (kind === "remove") {
    const target = normalizeHealthText(correctionTarget(text));
    next = items.filter((item) => !normalizeHealthText(String(item.name ?? "")).includes(target));
    if (next.length === 0) throw new Error("correction_removed_all");
  } else if (kind === "add") {
    const catalog = await callHealthRpc<ResolverCatalog>(admin, "health_load_catalog", { p_user_id: userId });
    const resolved = resolveHealthText(correctionTarget(text), catalog);
    const filled = await fillItems(admin, userId, resolved.items, catalog);
    next = [...items, ...filled as Array<Record<string, unknown>>];
  }
  return await callHealthRpc<Draft>(admin, "health_update_draft", {
    p_user_id: userId,
    p_draft_id: draft.id,
    p_name: draft.name,
    p_meal_type: null,
    p_meal_type_source: null,
    p_eaten_at: null,
    p_matched_package_id: draft.matched_package_id ?? null,
    p_confidence: draft.confidence ?? null,
    p_items: next,
  });
}

async function draftReply(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  botId: string,
  telegramUserId: string,
  chatId: string,
  draft: Draft,
): Promise<Reply> {
  const revision = Number(draft.revision ?? 1);
  const confirmId = await callHealthRpc<string>(admin, "health_create_telegram_action", {
    p_user_id: userId,
    p_bot_id: botId,
    p_telegram_user_id: telegramUserId,
    p_chat_id: chatId,
    p_draft_id: draft.id,
    p_revision: revision,
    p_action: "confirm",
    p_payload: {},
  });
  const discardId = await callHealthRpc<string>(admin, "health_create_telegram_action", {
    p_user_id: userId,
    p_bot_id: botId,
    p_telegram_user_id: telegramUserId,
    p_chat_id: chatId,
    p_draft_id: draft.id,
    p_revision: revision,
    p_action: "discard",
    p_payload: {},
  });
  return {
    chat_id: chatId,
    text: formatDraftMessage(draft),
    reply_markup: {
      inline_keyboard: [[
        { text: "אשר שמירה", callback_data: confirmId },
        { text: "בטל", callback_data: discardId },
      ]],
    },
  };
}

async function chooseDraftReply(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  botId: string,
  telegramUserId: string,
  chatId: string,
  drafts: Draft[],
  payload: Record<string, unknown>,
): Promise<Reply> {
  const rows = [];
  for (const draft of drafts) {
    const actionId = await callHealthRpc<string>(admin, "health_create_telegram_action", {
      p_user_id: userId,
      p_bot_id: botId,
      p_telegram_user_id: telegramUserId,
      p_chat_id: chatId,
      p_draft_id: draft.id,
      p_revision: Number(draft.revision ?? 1),
      p_action: "apply",
      p_payload: payload,
    });
    rows.push([{ text: String(draft.name), callback_data: actionId }]);
  }
  return {
    chat_id: chatId,
    text: "יש יותר מטיוטה אחת. בחר את הטיוטה הנכונה.",
    reply_markup: { inline_keyboard: rows },
  };
}

async function confirmDraft(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  draftId: string,
): Promise<Reply> {
  const draft = await callHealthRpc<Draft | null>(admin, "health_read_draft", {
    p_user_id: userId,
    p_draft_id: draftId,
  });
  const chatId = String(draft?.telegram_chat_id ?? "");
  if (!draft || draft.status !== "open") {
    return { chat_id: chatId, text: "הטיוטה כבר לא פתוחה." };
  }
  if (draft.can_commit !== true) {
    return { chat_id: chatId, text: `אי אפשר לשמור עדיין: ${blockLabel(String(draft.block_reason ?? ""))}` };
  }
  const result = await callHealthRpc<Record<string, unknown>>(admin, "health_commit_telegram_draft", {
    p_user_id: userId,
    p_draft_id: draftId,
  });
  if (result.ok !== true) {
    return { chat_id: chatId, text: "השמירה לא בוצעה. הטיוטה השתנתה או שעדיין חסרים ערכים." };
  }
  const meal = asRecord(result.meal_log);
  const replay = result.idempotent_replay === true ? " הארוחה כבר הייתה שמורה." : "";
  return {
    chat_id: chatId,
    text: `נשמר: ${meal?.name ?? draft.name}.${replay}`,
  };
}

async function discardDraft(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  chatId: string,
  draftId: string,
): Promise<Reply> {
  await callHealthRpc(admin, "health_discard_draft", { p_user_id: userId, p_draft_id: draftId });
  return { chat_id: chatId, text: "הטיוטה בוטלה. לא נשמרה ארוחה." };
}

async function openTelegramDrafts(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  botId: string,
  chatId: string,
): Promise<Draft[]> {
  const { data, error } = await admin
    .from("meal_drafts")
    .select("id")
    .eq("user_id", userId)
    .eq("status", "open")
    .eq("source", "telegram_text")
    .eq("telegram_bot_id", botId)
    .eq("telegram_chat_id", chatId)
    .order("created_at", { ascending: true });
  if (error) throw new Error(error.message);
  const drafts: Draft[] = [];
  for (const row of data ?? []) {
    const draft = await callHealthRpc<Draft | null>(admin, "health_read_draft", {
      p_user_id: userId,
      p_draft_id: row.id,
    });
    if (draft) drafts.push(draft);
  }
  return drafts;
}

async function ownedDraft(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  botId: string,
  chatId: string,
  draftId: string,
): Promise<Draft | null> {
  const draft = await callHealthRpc<Draft | null>(admin, "health_read_draft", {
    p_user_id: userId,
    p_draft_id: draftId,
  });
  if (!draft) return null;
  if (draft.telegram_bot_id !== botId || draft.telegram_chat_id !== chatId) return null;
  if (draft.status !== "open") return null;
  return draft;
}

async function findDraftByMessage(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  botId: string,
  chatId: string,
  messageId: string,
): Promise<Draft | null> {
  const { data, error } = await admin
    .from("meal_drafts")
    .select("id")
    .eq("user_id", userId)
    .eq("telegram_bot_id", botId)
    .eq("telegram_chat_id", chatId)
    .eq("telegram_message_id", messageId)
    .maybeSingle();
  if (error) throw new Error(error.message);
  if (!data?.id) return null;
  return await callHealthRpc<Draft | null>(admin, "health_read_draft", {
    p_user_id: userId,
    p_draft_id: data.id,
  });
}

async function daySummary(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
): Promise<string> {
  const day = jerusalemDay(new Date());
  const { data, error } = await admin
    .from("meal_logs")
    .select("name, total_calories, total_protein_g")
    .eq("user_id", userId)
    .eq("eaten_on", day)
    .order("eaten_at");
  if (error) throw new Error(error.message);
  const meals = data ?? [];
  if (meals.length === 0) return "עדיין לא נשמרו ארוחות היום.";
  const calories = meals.reduce((sum, meal) => sum + Number(meal.total_calories ?? 0), 0);
  const protein = meals.reduce((sum, meal) => sum + Number(meal.total_protein_g ?? 0), 0);
  return [
    "היום:",
    ...meals.map((meal) => `• ${meal.name}`),
    `${Math.round(calories)} קק״ל, ${Math.round(protein)} ג׳ חלבון`,
  ].join("\n");
}

async function weekSummary(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
): Promise<string> {
  const today = jerusalemDay(new Date());
  const start = weekStart(today);
  const { data, error } = await admin
    .from("meal_logs")
    .select("total_calories, total_protein_g")
    .eq("user_id", userId)
    .gte("eaten_on", start)
    .lte("eaten_on", today);
  if (error) throw new Error(error.message);
  const meals = data ?? [];
  const calories = meals.reduce((sum, meal) => sum + Number(meal.total_calories ?? 0), 0);
  const protein = meals.reduce((sum, meal) => sum + Number(meal.total_protein_g ?? 0), 0);
  return `השבוע מ־${start}: ${Math.round(calories)} קק״ל, ${Math.round(protein * 10) / 10} ג׳ חלבון, ${meals.length} ארוחות.`;
}

async function packageList(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
): Promise<string> {
  const { data, error } = await admin
    .from("meal_packages")
    .select("name")
    .eq("user_id", userId)
    .eq("archived", false)
    .order("name");
  if (error) throw new Error(error.message);
  if (!data || data.length === 0) return "אין חבילות שמורות.";
  return ["חבילות שמורות:", ...data.map((row) => `• ${row.name}`)].join("\n");
}

function jerusalemDay(date: Date): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Jerusalem",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(date);
}

function weekStart(day: string): string {
  const date = new Date(`${day}T12:00:00Z`);
  const weekday = date.getUTCDay();
  date.setUTCDate(date.getUTCDate() - weekday);
  return date.toISOString().slice(0, 10);
}

function asRecord(value: unknown): Record<string, unknown> | null {
  if (value == null || typeof value !== "object" || Array.isArray(value)) return null;
  return value as Record<string, unknown>;
}
