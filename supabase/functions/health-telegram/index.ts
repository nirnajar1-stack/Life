import { answer, type Intent, metricIn, parseAgentIntent } from "../_shared/health_agent.ts";
import { applyCorrection as correctDraft, followUp, loadAgentData, runAgent } from "../_shared/health_agent_run.ts";
import { downloadTelegramMedia, readMedia, telegramMedia } from "../_shared/health_media.ts";
import { type Channel, draftFromPhoto, draftFromText, transcribe } from "../_shared/health_service.ts";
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
  type ResolverCatalog,
} from "../_shared/health_resolver.ts";
import {
  blockLabel,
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
      media: body.update ? asRecord(body.media) : null,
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
  media: Record<string, unknown> | null;
}): Promise<Reply | null> {
  const { admin, botId, chatId, telegramUserId } = input;
  if (!chatId || !telegramUserId) return null;
  if (input.chat?.type !== "private" || chatId !== telegramUserId) {
    return { chat_id: chatId, text: "Life Health עובד רק בשיחה פרטית עם הבוט." };
  }

  if (input.callback) {
    return await handleCallback(input);
  }

  let text = typeof input.message?.text === "string" ? input.message.text.trim() : "";
  const file = text ? null : telegramMedia(input.message);
  if (!text && !file) {
    return { chat_id: chatId, text: "אפשר לשלוח טקסט, הקלטה קולית או תמונה של ארוחה." };
  }

  let intent = parseTelegramIntent(text);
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
  const ch: Channel = {
    admin,
    userId,
    source: "telegram_text",
    telegram: { botId, chatId, messageId: input.messageId },
  };

  if (file) {
    const token = Deno.env.get("HEALTH_TELEGRAM_BOT_TOKEN") ?? "";
    if (!input.media && !token) {
      return { chat_id: chatId, text: "קליטת הקלטות ותמונות עדיין לא הוגדרה. אפשר לכתוב מה אכלת." };
    }
    try {
      const media = input.media ? readMedia(input.media, file.kind) : await downloadTelegramMedia(token, file);
      if (file.kind === "image") {
        const caption = typeof input.message?.caption === "string" ? input.message.caption.trim() : "";
        const context = extractMealContext(caption);
        const draft = await draftFromPhoto(ch, { media, hint: context.foodText, eatenAt: context.eatenAt });
        return await draftReply(admin, userId, botId, telegramUserId, chatId, draft);
      }
      text = await transcribe(ch, media);
      intent = parseTelegramIntent(text);
      if (intent.kind === "link") return { chat_id: chatId, text: helpText() };
    } catch (error) {
      return { chat_id: chatId, text: mediaError(error) };
    }
  }

  if (intent.kind === "meal" || intent.kind === "correct") {
    const previous = intent.kind === "meal" && text.length <= 40 ? await agentContext(admin, userId) : null;
    const asked = followUp(text, previous, metricIn(text)) ?? parseAgentIntent(text);
    const forAgent = asked.kind !== "log" && asked.kind !== "correct" &&
      (asked.kind !== "unknown" || text.endsWith("?"));
    if (forAgent) {
      const open = asked.kind === "set_amount" ? await openTelegramDrafts(admin, userId, botId, chatId) : [];
      if (asked.kind === "set_amount" && !asked.last && open.length > 1) {
        return { chat_id: chatId, text: "יש כמה טיוטות פתוחות. אשר או בטל את האחרות, או תקן את הכמות באפליקציה." };
      }
      const result = await runAgent(ch, text, {
        intent: asked.kind === "unknown" ? undefined : asked,
        previous,
        draftId: open.length ? String(open[0].id) : null,
      });
      if (result.intent) await rememberIntent(admin, userId, result.intent);
      if (!result.draft) return { chat_id: chatId, text: result.reply };
      const reply = await draftReply(admin, userId, botId, telegramUserId, chatId, result.draft);
      return { ...reply, text: `${result.reply}\n${reply.text}` };
    }
  }

  if (intent.kind === "help") return { chat_id: chatId, text: helpText() };
  if (intent.kind === "today") await rememberIntent(admin, userId, { kind: "status", metric: null, offset: 0 });
  if (intent.kind === "week") await rememberIntent(admin, userId, { kind: "summary", days: 7, metric: null });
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
      if (error instanceof Error && error.message === "correction_not_found") {
        return { chat_id: chatId, text: "לא מצאתי את הפריט הזה בטיוטה." };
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

  const context = extractMealContext(text);
  const { draft } = await draftFromText(ch, { text: context.foodText || text, rawText: text, eatenAt: context.eatenAt });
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
      if (error instanceof Error && error.message === "correction_not_found") {
        return { ...base, text: "לא מצאתי את הפריט הזה בטיוטה." };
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

async function applyCorrection(
  admin: ReturnType<typeof serviceClient>,
  userId: string,
  draft: Draft,
  text: string,
): Promise<Draft> {
  return await correctDraft({ admin, userId }, draft, text);
}

function mediaError(error: unknown): string {
  const code = error instanceof Error ? error.message : "";
  if (code === "no_food_found") return "לא זיהיתי מזון בתמונה. אפשר לכתוב מה אכלת.";
  if (code === "no_speech") return "לא שמעתי דיבור ברור בהקלטה.";
  if (code === "gemini_rate_limited") return "הגעת למגבלת הניתוח היומית. אפשר לכתוב מה אכלת.";
  if (/^(gemini|media_|unsupported_media|invalid_media)/.test(code)) return "לא הצלחתי לנתח את הקובץ. אפשר לכתוב מה אכלת.";
  throw error;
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
    .in("source", ["telegram_text", "telegram_image"])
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

async function agentContext(admin: ReturnType<typeof serviceClient>, userId: string): Promise<Intent | null> {
  const { data } = await admin.from("health_telegram_links").select("agent_context")
    .eq("user_id", userId).gte("agent_context_at", new Date(Date.now() - 30 * 60_000).toISOString()).maybeSingle();
  return (data?.agent_context as Intent | null) ?? null;
}

async function rememberIntent(admin: ReturnType<typeof serviceClient>, userId: string, intent: Intent) {
  await admin.from("health_telegram_links")
    .update({ agent_context: intent, agent_context_at: new Date().toISOString() }).eq("user_id", userId);
}

async function daySummary(admin: ReturnType<typeof serviceClient>, userId: string): Promise<string> {
  return answer({ kind: "status", metric: null, offset: 0 }, await loadAgentData({ admin, userId }));
}

async function weekSummary(admin: ReturnType<typeof serviceClient>, userId: string): Promise<string> {
  return answer({ kind: "summary", days: 7, metric: null }, await loadAgentData({ admin, userId }));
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

function asRecord(value: unknown): Record<string, unknown> | null {
  if (value == null || typeof value !== "object" || Array.isArray(value)) return null;
  return value as Record<string, unknown>;
}
