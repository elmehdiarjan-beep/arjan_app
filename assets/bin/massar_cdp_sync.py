# -*- coding: utf-8 -*-
"""
massar_cdp_sync.py - التعبئة الآمنة للغياب في نافذة Microsoft Edge المفتوحة على مسار
================================================================================
المتطلبات (مرة واحدة فقط في CMD / PowerShell):
    pip install playwright

طريقة تشغيل Edge بوضع التصحيح (CDP Port 9222):
    "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe" --remote-debugging-port=9222

طريقة إنشاء اختصار على سطح المكتب (Shortcut):
    1. اضغط بزر الفأرة الأيمن على سطح المكتب -> Nouveau -> Raccourci
    2. ألصق في المسار (Cible):
       "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe" --remote-debugging-port=9222 --user-data-dir="C:\\EdgeMassarDebug"
    3. سمّه: "مسار - وضع التعبئة التلقائية"
    4. افتح مسار من هاد الاختصار، سجّل الدخول وافتح صفحة الغياب اليومي للقسم والتاريخ.
    5. ارجع لتطبيق التدبير الإداري واضغط "تعبئة في مسار (Edge)".
    6. السكربت كيعلّم مربعات الساعات ويلوّن الصفوف المعبأة بالأخضر باش تراجعها وتضغط "حفظ" بيدك.
================================================================================
"""

import json
import os
import sys
from playwright.sync_api import sync_playwright

sys.stdout.reconfigure(encoding='utf-8')
sys.stderr.reconfigure(encoding='utf-8')

EXE_DIR = os.path.dirname(sys.executable) if getattr(sys, 'frozen', False) else (
    os.path.dirname(os.path.abspath(__file__)) if '__file__' in globals() else os.getcwd()
)
QUEUE_FILE = sys.argv[1] if len(sys.argv) > 1 else (
    os.path.join(os.getcwd(), "massar_absence_queue.json")
    if os.path.exists(os.path.join(os.getcwd(), "massar_absence_queue.json"))
    else os.path.join(EXE_DIR, "massar_absence_queue.json")
)



def sync_to_open_edge():
    if not os.path.exists(QUEUE_FILE):
        print(f"❌ لم يتم العثور على الملف: {QUEUE_FILE}")
        sys.exit(1)

    with open(QUEUE_FILE, "r", encoding="utf-8") as f:
        payload = json.load(f)

    # يدعم بنية القسم الواحد (students) أو بنية الأسبوع ({key: {classe, date, students}})
    if "students" in payload and isinstance(payload["students"], list):
        target_students = payload["students"]
        label = f"{payload.get('classe', '')} ({payload.get('date', '')})"
    else:
        first_session = next(iter(payload.values()), {})
        target_students = first_session.get("students", []) if isinstance(first_session, dict) else []
        label = f"{first_session.get('classe', '')} ({first_session.get('date', '')})" if isinstance(first_session, dict) else ""

    if not target_students:
        print("ℹ️ لا يوجد متغيبون لتعبئتهم في الصفحة المفتوحة.")
        return

    with sync_playwright() as p:
        try:
            browser = p.chromium.connect_over_cdp("http://localhost:9222")
        except Exception as e:
            print("❌ تعذر الاتصال بمتصفح Edge على المنفذ 9222.")
            print("   تأكد من فتح Edge عبر الاختصار (--remote-debugging-port=9222).")
            print(f"   التفاصيل: {e}")
            sys.exit(1)

        if not browser.contexts:
            print("❌ لا توجد نافذة Edge مفتوحة.")
            sys.exit(1)

        context = browser.contexts[0]
        page = next((pg for pg in context.pages if "massar" in pg.url.lower()), context.pages[0])
        page.bring_to_front()

        try:
            page.wait_for_selector("table tbody tr", timeout=7000)
        except Exception:
            print("❌ افتح صفحة جدول الغياب في مسار أولاً ثم أعد الضغط على الزر.")
            sys.exit(1)

        print(f"🔄 جاري تعبئة غياب {label} ({len(target_students)} تلميذ)...")
        filled_count = 0
        not_found = []

        for st in target_students:
            code = str(st.get("code", "")).strip()
            name = str(st.get("name", "")).strip()
            if not code:
                continue

            row = page.locator(f"table tbody tr:has-text('{code}')").first
            if row.count() == 0:
                not_found.append(f"{name} ({code})")
                continue

            chks = row.locator("input[type='checkbox']")
            hours = st.get("hours") or []
            for idx in range(min(8, len(hours))):
                should_be_checked = bool(hours[idx])
                if chks.count() > idx and chks.nth(idx).is_checked() != should_be_checked:
                    chks.nth(idx).click()  # click() لتفعيل أحداث JS الخاصة بمسار

            # تفعيل مربع "مبرر" إذا كان محدداً (غالباً المربع التاسع index 8)
            if st.get("justifie") and chks.count() > 8 and not chks.nth(8).is_checked():
                chks.nth(8).click()

            # تحديد نوع الغياب ('A' للغياب افتراضياً - تم حذف التأخرات)
            selects = row.locator("select")
            abs_type = str(st.get("type") or "A").strip()
            jour_val = str(st.get("jour") or "").strip()

            if selects.count() >= 1 and jour_val:
                try:
                    selects.nth(0).select_option(value=jour_val)
                except Exception:
                    pass
            if selects.count() >= 2 and abs_type:
                try:
                    selects.nth(1).select_option(value=abs_type)
                except Exception:
                    pass

            # تلوين الصف المعبأ بالأخضر ليراجعه المستخدم قبل الضغط على حفظ
            row.evaluate(
                """el => {
                    el.style.backgroundColor = '#bbf7d0';
                    el.style.outline = '2px solid #16a34a';
                    el.scrollIntoView({ behavior: 'smooth', block: 'center' });
                }"""
            )
            filled_count += 1

        print(f"✅ تمت تعبئة {filled_count} من أصل {len(target_students)} تلميذ وتلوينهم بالأخضر.")
        if not_found:
            print("⚠️ لم يُعثر على التلاميذ التاليين في الصفحة الحالية:")
            for nf in not_found:
                print(f"   - {nf}")
        print("👀 راجع الصفوف الخضراء في Edge ثم اضغط على زر «حفظ» داخل مسار يدوياً.")


if __name__ == "__main__":
    sync_to_open_edge()