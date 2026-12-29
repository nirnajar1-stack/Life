# תוכנית פריסה: שדרוג מודול הבריאות (PR #25 ו-PR #26)

כל שלב שנוגע ב-Production דורש אישור מפורש. נכון ל-29.12.2026 ב-Production מותקנות מיגרציות עד `health_phase3_library_estimate`, ופרוסות הפונקציות `health-intake`, `health-draft` ו-`health-commit` בגרסה 4.

## 1. סדר העבודה

הלקוח החדש תלוי בטבלה `health_preferences`, ב-RPC `health_write_once` ובפעולות החדשות של פונקציות השרת. מיזוג ל-`master` עשוי להפעיל פריסה אוטומטית ב-Vercel, ולכן השרת נפרס לפני מיזוג PR #26.

1. גיבוי (סעיף 2).
2. החלת `20261226221110_health_phase4_telegram.sql`.
3. פריסת `health-telegram` מ-PR #25 (אופציונלי, אם רוצים לבדוק את שלב 4 בנפרד).
4. מיזוג PR #25 ל-`master` ובדיקת עשן קצרה.
5. וידוא שבסיס PR #26 הוחלף ל-`master`. אם PR #25 מוזג ב-squash, מבצעים rebase ל-PR #26.
6. החלת `20261229140000_health_upgrade.sql` בטרנזקציה אחת. המיגרציה אינה ניתנת להרצה חוזרת.
7. פריסת פונקציות השרת מ-PR #26 ובדיקת תאימות מול הלקוח הישן.
8. מיזוג PR #26 ל-`master` ופריסת הלקוח.
9. הפעלת ה-workflow של n8n לפי `integrations/n8n/health-telegram.md`.

אין להשתמש ב-Preview של Vercel לבדיקות כתיבה לפני שלב 7. הוא מחובר ל-Production.

## 2. גיבוי לפני מיגרציה

- לוודא שקיים גיבוי יומי עדכני ב-Supabase (Database → Backups).
- לייצא גיבוי לוגי: `supabase db dump --linked -f schema.sql` ו-`supabase db dump --linked --data-only -f data.sql`. לשמור במקום מוצפן.
- לשמור את הגדרות הפונקציות שמוחלפות, לצורך שחזור:

```sql
select pg_get_functiondef(p.oid) || ';'
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'private')
  and p.proname in ('health_draft_payload', 'health_load_catalog', 'health_commit_items',
                    'health_commit_draft', 'health_commit_telegram_draft');
```

- לרשום ספירות של `food_items`, `meal_packages`, `meal_logs`, `meal_log_items`, `nutrition_targets` וסכום `total_calories`.
- להוריד את הפונקציות הפרוסות: `supabase functions download <name>`.
- לרשום את מזהה פריסת ה-Production הנוכחית ב-Vercel ואת ה-commit של `master`.

## 3. פריסת פונקציות השרת

סודות ב-Supabase: `GEMINI_API_KEY`, `GEMINI_ENABLED`, `GEMINI_MODEL`, `HEALTH_TELEGRAM_BOT_ID`, `HEALTH_TELEGRAM_WEBHOOK_SECRET`, ואופציונלית `HEALTH_TELEGRAM_BOT_TOKEN`. יש לוודא ש-`HEALTH_GEMINI_MOCK` אינו מוגדר.

```bash
supabase functions deploy health-commit
supabase functions deploy health-draft
supabase functions deploy health-intake
supabase functions deploy health-telegram --no-verify-jwt
```

`health-commit` נפרסת שוב כי הקוד המשותף ב-`_shared` השתנה.

## 4. תאימות לגרסה הקודמת

- המיגרציה מוסיפה עמודות, טבלאות ופונקציות בלבד. חתימות ה-RPC הקיימות נשמרות, כולל `health_quick_add_food`, `health_quick_add_package` ו-`health_save_package`.
- נבדק מקומית: שתי המיגרציות הוחלו על סכמת שלב 3; פונקציות השרת של `master` עברו את בדיקות שלב 2 ו-3 מול הסכמה החדשה; אותן בדיקות עברו גם מול הפונקציות החדשות.
- אחרי שלב 7, בלקוח הישן: פתיחת מסך הבריאות, הוספה מהירה וביטולה, תיעוד בטקסט וביטול הטיוטה.
- הכיוון ההפוך אינו נתמך: לקוח חדש מול שרת ישן לא יעבוד.

## 5. Smoke Tests

1. הספירות וסכום הקלוריות זהים לאלה שנרשמו לפני המיגרציה.
2. קריאה אנונימית ל-`health_preferences` ול-`health_write_once` נדחית. `health-telegram` בלי סוד מחזירה 401.
3. `health-intake` עם `{"action":"capabilities"}` מחזירה את מצב ה-AI הצפוי.
4. בלקוח, במחשב ובמובייל: חמשת האזורים נטענים, והסיכום היומי תואם לנתונים.
5. הוספה מהירה בלחיצה כפולה יוצרת רשומה אחת. "ביטול" מסיר אותה.
6. תיעוד ארוחה מרובת רכיבים, עריכה, ומחיקה.
7. שינוי יעד: יעד של אתמול נשאר ללא שינוי.
8. עוזר התזונה עונה על שאלה ועל שאלת המשך.
9. עם Gemini פעיל: מזון שאינו בספרייה, צילום ארוחה וצילום תווית.
10. בטלפון אמיתי: הקלטה קולית, צילום במצלמה וסריקת ברקוד.
11. Telegram: קישור, יצירת טיוטה, אישור באפליקציה, ואישור חוזר בבוט שאינו יוצר כפילות.
12. בדיקת לוגים של הפונקציות ושל Postgres במשך השעה הראשונה.

## 6. Rollback

עוצרים בשלב הראשון שפותר את התקלה.

1. **לקוח:** Instant Rollback ב-Vercel לפריסה שנרשמה, ואחר כך revert למיזוג ב-`master`.
2. **Telegram:** כיבוי ה-workflow ב-n8n.
3. **AI:** `GEMINI_ENABLED=false`.
4. **פונקציות שרת:** פריסה מחדש מה-commit הקודם של `master`.
5. **פונקציות SQL:** לפני שחזור `health_commit_draft` סוגרים טיוטות עריכה פתוחות, אחרת הגרסה הישנה תשמור אותן כארוחה נוספת:

```sql
update public.meal_drafts set status = 'discarded'
where status = 'open' and replaces_meal_log_id is not null;
```

   לאחר מכן מריצים את ההגדרות שנשמרו בסעיף 2. העמודות והטבלאות החדשות נשארות, כי הלקוח הישן מתעלם מהן.
6. **שחזור מלא מגיבוי:** רק במקרה של פגיעה בנתונים. שחזור מוחק כל מה שנכתב אחרי הגיבוי בכל מודולי האפליקציה.
