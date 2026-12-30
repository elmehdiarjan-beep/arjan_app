"""
massar_cdp_sync.py - التعبئة الآمنة للغياب في نافذة Microsoft Edge المفتوحة على مسار
================================================================================
المتطلبات (مرة واحدة فقط في موجه الأوامر CMD / PowerShell):
    pip install playwright

أمر تشغيل Microsoft Edge بوضع التصحيح (CDP Port 9222):
    "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe" --remote-debugging-port=9222 --user-data-dir="C:\\EdgeMassarDebug"

طريقة إنشاء اختصار على سطح المكتب (Desktop Shortcut):
    1. اضغط بزر الفأرة الأيمن على سطح المكتب -> Nouveau (جديد) -> Raccourci (اختصار).
    2. في خانة المسار (Cible)، ألصق الأمر التالي كما هو:
       "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe" --remote-debugging-port=9222 --user-data-dir="C:\\EdgeMassarDebug"
    3. اضغط Suivant، ثم سمّه: مسار - وضع التعبئة التلقائية، ثم Terminer.
    4. افتح مسار من هذا الاختصار، سجّل الدخول، وافتح جدول الغياب اليومي للقسم والتاريخ.
    5. ارجع إلى تطبيق التدبير الإداري واضغط "تعبئة في مسار (Edge)".
    6. يقوم السكربت بتحديد مربعات الساعات الموافقة بـ .click() وتحديد النوع والمبرر وتلوين الصفوف بالأخضر لمراجعتها ثم الضغط على "حفظ" يدوياً.
================================================================================
"""

import json
import os
import sys

from playwright.sync_api import sync_playwright

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")
if hasattr(sys.stderr, "reconfigure"):
    sys.stderr.reconfigure(encoding="utf-8")

EXE_DIR = (
    os.path.dirname(sys.executable)
    if getattr(sys, "frozen", False)
    else (
        os.path.dirname(os.path.abspath(__file__))
        if "__file__" in globals()
        else os.getcwd()
    )
)


def resolve_queue_file():
    if len(sys.argv) > 1 and os.path.exists(sys.argv[1]):
        return sys.argv[1]
    candidates = [
        os.path.join(os.getcwd(), "massar_absence_queue.json"),
        os.path.join(EXE_DIR, "massar_absence_queue.json"),
        os.path.join(os.environ.get("TEMP", ""), "massar_absence_queue.json"),
    ]
    for path in candidates:
        if path and os.path.exists(path):
            return path
    return candidates[1]


def find_massar_table_scope(page):
    """البحث عن جدول التلاميذ في الصفحة الرئيسية أو داخل أي iframe مفتوح"""
    try:
        if page.locator("table tbody tr").count() > 0:
            return page
    except Exception:
        pass
    for frame in page.frames:
        try:
            if frame.locator("table tbody tr").count() > 0:
                return frame
        except Exception:
            continue
    return None


def set_select_value_if_exists(select_loc, value):
    if not value:
        return False
    try:
        has_opt = select_loc.evaluate(
            "(el, val) => Array.from(el.options).some(o => o.value === val || o.text.trim() === val)",
            value,
        )
        if has_opt:
            select_loc.select_option(value=value)
            return True
    except Exception:
        pass
    return False


def select_target_session(payload):
    """استخراج لائحة التلاميذ المتغيبين من بنية اليوم الواحد أو بنية الأسبوع"""
    if isinstance(payload, dict) and isinstance(payload.get("students"), list):
        label = f"{payload.get('classe', '')} ({payload.get('date', '')})"
        return payload["students"], label

    sessions = (
        payload.get("week_sessions", payload) if isinstance(payload, dict) else {}
    )
    if isinstance(sessions, dict):
        for session in sessions.values():
            if isinstance(session, dict) and session.get("students"):
                label = f"{session.get('classe', '')} ({session.get('date', '')})"
                return session["students"], label
    return [], ""


def sync_to_open_edge():
    queue_file = resolve_queue_file()
    if not os.path.exists(queue_file):
        print(f"❌ لم يتم العثور على ملف الانتظار: {queue_file}")
        sys.exit(1)

    with open(queue_file, "r", encoding="utf-8") as f:
        payload = json.load(f)

    target_students, label = select_target_session(payload)
    if not target_students:
        print("ℹ️ لا يوجد متغيبون لتعبئتهم في الصفحة المفتوحة.")
        return

    with sync_playwright() as p:
        try:
            browser = p.chromium.connect_over_cdp("http://localhost:9222")
        except Exception as e:
            print("❌ تعذر الاتصال بمتصفح Microsoft Edge على المنفذ 9222.")
            print(
                "   تأكد من إغلاق نوافذ Edge القديمة وتشغيل المتصفح عبر اختصار وضع التصحيح (--remote-debugging-port=9222)."
            )
            print(f"   التفاصيل: {e}")
            sys.exit(1)

        if not browser.contexts:
            print("❌ لا توجد نافذة Microsoft Edge مفتوحة.")
            sys.exit(1)

        context = browser.contexts[0]
        if not context.pages:
            print("❌ لا يوجد أي تبويب مفتوح داخل Microsoft Edge.")
            sys.exit(1)

        page = next(
            (pg for pg in context.pages if "massar" in pg.url.lower()),
            context.pages[0],
        )
        page.bring_to_front()

        scope = find_massar_table_scope(page)
        if scope is None:
            for pg in context.pages:
                candidate = find_massar_table_scope(pg)
                if candidate is not None:
                    page = pg
                    page.bring_to_front()
                    scope = candidate
                    break

        if scope is None:
            try:
                page.wait_for_selector("table tbody tr", timeout=6000)
                scope = page
            except Exception:
                print(
                    "❌ لم يتم العثور على جدول الغياب في مسار. افتح صفحة تسجيل الغياب اليومي ثم أعد المحاولة."
                )
                sys.exit(1)

        print(f"🔄 جاري تعبئة غياب {label} ({len(target_students)} تلميذ)...")
        filled_count = 0
        not_found = []

        for st in target_students:
            code = str(st.get("code", "")).strip()
            name = str(st.get("name", "")).strip()
            if not code and not name:
                continue

            row = None
            if code:
                cand = scope.locator(f"table tbody tr:has-text('{code}')").first
                if cand.count() > 0:
                    row = cand
                else:
                    cand_upper = scope.locator(
                        f"table tbody tr:has-text('{code.upper()}')"
                    ).first
                    if cand_upper.count() > 0:
                        row = cand_upper

            if row is None and name:
                cand_name = scope.locator(f"table tbody tr:has-text('{name}')").first
                if cand_name.count() > 0:
                    row = cand_name

            if row is None or row.count() == 0:
                not_found.append(f"{name} ({code})")
                continue

            chks = row.locator("input[type='checkbox']")
            chk_total = chks.count()
            hours = st.get("hours") or []
            hour_limit = min(8, len(hours), chk_total)

            for idx in range(hour_limit):
                should_be_checked = bool(hours[idx])
                try:
                    if chks.nth(idx).is_checked() != should_be_checked:
                        chks.nth(idx).click()
                except Exception:
                    pass

            # تفعيل مربع "مبرر" عند تحديده (الخانة التاسعة index 8 أو الأخيرة إذا كانت الصفحة تعرض حصصاً أقل)
            is_justified = bool(st.get("justifie", False))
            if chk_total > 8:
                just_idx = 8
            elif chk_total > hour_limit:
                just_idx = chk_total - 1
            else:
                just_idx = -1

            if just_idx >= 0:
                try:
                    if chks.nth(just_idx).is_checked() != is_justified:
                        chks.nth(just_idx).click()
                except Exception:
                    pass

            # تحديد الفترة (M / S / J) ونوع التغيب ('A' للغياب أو 'R' للتأخر)
            selects = row.locator("select")
            sel_count = selects.count()
            jour_val = str(st.get("jour") or "").strip()
            abs_type = str(st.get("type") or "A").strip()
            if abs_type not in ("A", "R"):
                abs_type = "A"

            if sel_count >= 1:
                if not set_select_value_if_exists(selects.nth(0), abs_type):
                    set_select_value_if_exists(selects.nth(0), jour_val)
            if sel_count >= 2:
                if not set_select_value_if_exists(selects.nth(1), abs_type):
                    set_select_value_if_exists(selects.nth(1), jour_val)

            # تلوين الصف المعبأ بالأخضر الفاتح للمراجعة البصرية قبل الضغط على حفظ
            row.evaluate(
                """el => {
                    el.style.backgroundColor = '#bbf7d0';
                    el.style.outline = '2px solid #16a34a';
                    el.scrollIntoView({ behavior: 'smooth', block: 'center' });
                }"""
            )
            filled_count += 1

        print(
            f"✅ تمت تعبئة {filled_count} من أصل {len(target_students)} تلميذ وتلوينهم بالأخضر."
        )
        if not_found:
            print("⚠️ لم يُعثر على التلاميذ التاليين في الصفحة الحالية:")
            for nf in not_found:
                print(f"   - {nf}")
        print(
            "👀 راجع الصفوف الخضراء في Microsoft Edge ثم اضغط على زر «حفظ» داخل مسار يدوياً."
        )


if __name__ == "__main__":
    sync_to_open_edge()
