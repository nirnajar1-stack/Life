# Life Health Telegram

בוט נפרד בשם Life Health. אין לגעת בבוטים או ב־workflows של היומן, ההוצאות והמשימות.

ה־workflow מיובא כבוי. אין להפעיל webhook חי ואין לפרוס ל־Production בלי אישור נוסף.

## BotFather

1. ב־Telegram פתח את BotFather.
2. שלח `/newbot`.
3. שם: `Life Health`.
4. username שמסתיים ב־`bot`, למשל `LifeHealthBot` אם פנוי.
5. שמור את ה־token במקום סגור. אל תדביק אותו בלוג, בצ׳אט או ב־workflow.
6. שלח `/setprivacy` והשאר את הבוט במצב פרטי, או ודא שהוא מקבל רק הודעות שנשלחות אליו ישירות.

## Secrets

בפרויקט Supabase, רק אחרי אישור פריסה:

- `HEALTH_TELEGRAM_BOT_ID` — המזהה המספרי של הבוט, החלק שלפני הנקודתיים בטוקן.
- `HEALTH_TELEGRAM_WEBHOOK_SECRET` — מחרוזת אקראית ארוכה. n8n שולח אותה בכותרת `x-life-health-secret`.
- `HEALTH_TELEGRAM_SECRET_TOKEN` — אופציונלי. אם מגדירים secret token ב־webhook של Telegram, אותה מחרוזת נבדקת גם כאן.
- `HEALTH_TELEGRAM_BOT_TOKEN` — אופציונלי. נדרש כדי להוריד הקלטות קוליות ותמונות. בלעדיו הבוט מבקש טקסט. לחלופין, גורם מעביר שמחזיק את הסוד יכול לצרף `media: { mime_type, data }` (base64) לגוף הבקשה.

ב־n8n, בלי `service_role`:

- Credential חדש בשם `Life Health Telegram` עם הטוקן של הבוט החדש בלבד.
- `LIFE_HEALTH_TELEGRAM_URL` — כתובת ה־Edge Function `health-telegram`.
- `HEALTH_TELEGRAM_WEBHOOK_SECRET`
- `HEALTH_TELEGRAM_BOT_ID`

הפונקציה רצה עם `verify_jwt` כבוי, כי n8n לא מחזיק JWT של משתמש. הזהות נקבעת רק ממיפוי החשבון בשרת. אסור להעביר `service_role` ל־n8n ואסור ליצור JWT מזויף.

## ייבוא

1. ייבא את `integrations/n8n/health-telegram.json`.
2. חבר את ה־credential החדש בלבד.
3. השאר את ה־workflow כבוי עד אישור.
4. הגדרות השמירה של ה־workflow כבר מכבות שמירת הצלחות, שגיאות והרצות ידניות, כדי שהודעות תזונה לא יישמרו בלוג של n8n.

## קישור

באפליקציה: בריאות → Telegram → צור קוד קישור → שלח את הקוד לבוט.
אפשר לכבות את האינטגרציה או לנתק את החשבון מאותו מסך.

## יכולות

טקסט, הקלטה קולית ותמונה יוצרים טיוטה דרך אותה לוגיקה של האפליקציה (`supabase/functions/_shared/health_service.ts`).
שאלות, שחזור ארוחה ותיקון ארוחה שמורה עוברים דרך אותו עוזר תזונה (`health_agent_run.ts`). כל שמירה דורשת אישור.
