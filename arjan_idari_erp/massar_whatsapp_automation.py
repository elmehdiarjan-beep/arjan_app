# -*- coding: utf-8 -*-
# massar_whatsapp_automation.py
import os
import sys
import json
import time
import argparse
import urllib.parse
from datetime import datetime
import pandas as pd

from selenium import webdriver
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.chrome.service import Service
from selenium.webdriver.common.by import By
from selenium.webdriver.common.keys import Keys
from selenium.webdriver.support.ui import Select, WebDriverWait
from selenium.webdriver.support import expected_conditions as EC
from webdriver_manager.chrome import ChromeDriverManager

# ==========================================================
# 1. مطابقة الحصص الزمنية مع أعمدة جدول مسار
# الساعات: 8-9 (0), 9-10 (1), 10-11 (2), 11-12 (3), 14-15 (6), 15-16 (7), 16-17 (8), 17-18 (9)
# ==========================================================
HOUR_MAP = {
    "8-9": 0, "1": 0,
    "9-10": 1, "2": 1,
    "10-11": 2, "3": 2,
    "11-12": 3, "4": 3,
    "14-15": 6, "15-16": 7, "16-17": 8, "17-18": 9,
    "1-2": [0, 1],
    "3-4": [2, 3],
    "5-6": [6, 7],
    "7-8": [8, 9]
}

def setup_driver():
    profile_dir = os.path.abspath("brave_massar_session")
    if not os.path.exists(profile_dir):
        os.makedirs(profile_dir)

    options = Options()
    brave_path = r"C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe"
    if not os.path.exists(brave_path):
        brave_path = os.path.expanduser(r"~\AppData\Local\BraveSoftware\Brave-Browser\Application\brave.exe")

    if os.path.exists(brave_path):
        options.binary_location = brave_path

    options.add_argument(f"--user-data-dir={profile_dir}")
    options.add_argument("--remote-allow-origins=*")
    options.add_argument("--no-sandbox")
    options.add_argument("--disable-dev-shm-usage")
    options.add_argument("--disable-blink-features=AutomationControlled")
    options.add_experimental_option("excludeSwitches", ["enable-automation"])

    try:
        driver = webdriver.Chrome(service=Service(ChromeDriverManager().install()), options=options)
        return driver
    except Exception as e:
        print(f"[!] خطأ في تشغيل المتصفح: {e}")
        sys.exit(1)

def load_absences_payload(json_file="absences_data.json"):
    if os.path.exists(json_file):
        try:
            with open(json_file, "r", encoding="utf-8") as f:
                data = json.load(f)
                return data.get("absences", [])
        except Exception as e:
            print(f"[!] خطأ في قراءة ملف JSON: {e}")
    return []

# ==========================================================
# 2. أتمتة التأشير التلقائي في منظومة مسار
# ==========================================================
def run_massar_automation(driver, absences_list):
    print("\n---> فتح صفحة تسجيل الغياب اليومي حسب القسم...")
    driver.get("https://massar.men.gov.ma/Evaluation/Absence/AbsenceJournaliereParClasse")

    print("\n[i] يرجى تحديد القسم واليوم والضغط على [بحث] في مسار لتأكيد الجدول.")
    print(">>> جاري البحث المباشر للتلاميذ الغائبين وتأشير الخانات...")

    for item in absences_list:
        student_code = item.get("code") or item.get("massar_id")
        student_name = item.get("name", "")
        hours = item.get("hours", [])

        if not student_code and not student_name:
            continue

        try:
            xpath_selector = f"//tr[contains(., '{student_code}')]" if student_code else f"//tr[contains(., '{student_name}')]"
            row_elem = driver.find_element(By.XPATH, xpath_selector)

            # 1. اختيار "غير مبرر"
            try:
                select_elem = row_elem.find_element(By.TAG_NAME, "select")
                select_obj = Select(select_elem)
                try:
                    select_obj.select_by_visible_text("غير مبرر")
                except:
                    select_obj.select_by_index(1)
            except Exception as e:
                print(f"[!] تنبيه نوع الغياب لـ {student_name}: {e}")

            # 2. التأشير على الحصص المحددة
            checkboxes = row_elem.find_elements(By.XPATH, ".//input[@type='checkbox']")

            for h in hours:
                h_str = str(h).strip()
                if "(" in h_str and ")" in h_str:
                    h_str = h_str.split("(")[1].replace(")", "").strip()

                indices = HOUR_MAP.get(h_str)

                if indices is not None:
                    if isinstance(indices, list):
                        for idx in indices:
                            cb_idx = idx + 1
                            if cb_idx < len(checkboxes):
                                cb = checkboxes[cb_idx]
                                if not cb.is_selected():
                                    driver.execute_script("arguments[0].click();", cb)
                    else:
                        cb_idx = indices + 1
                        if cb_idx < len(checkboxes):
                            cb = checkboxes[cb_idx]
                            if not cb.is_selected():
                                driver.execute_script("arguments[0].click();", cb)

            print(f"[OK] تم تأشير غياب التلميذ(ة): {student_name} ({student_code})")

        except Exception as e:
            print(f"[ERR] تعذر العثور على التلميذ(ة) {student_name} ({student_code}): {e}")

    print("\n✨ اكتملت العملية! اضغط على زر [حفظ] في مسار لتأكيد تسجيل الغياب.")

# ==========================================================
# 3. أتمتة إرسال إشعارات الواتساب
# ==========================================================
def run_whatsapp_automation(driver, absences_list):
    print("\n---> جاري تجهيز إشعارات الواتساب لأولياء الأمور...")
    driver.get("https://web.whatsapp.com")
    time.sleep(5)

    failed_students = []
    
    # محاولة قراءة أرقام الهواتف من TH1.xlsx إذا كان موجوداً
    phones_db = {}
    if os.path.exists("TH1.xlsx"):
        try:
            df = pd.read_excel("TH1.xlsx")
            for _, r in df.iterrows():
                code = str(r.get("رقم مسار", "")).strip()
                phone = str(r.get("الهاتف", "")).strip()
                if code and phone:
                    phones_db[code] = phone
        except Exception as e:
            print(f"[!] خطأ قراءة TH1.xlsx: {e}")

    for item in absences_list:
        student_code = item.get("code") or item.get("massar_id")
        student_name = item.get("name", "")
        hours = item.get("hours", [])
        
        # استخراج الهاتف من JSON أولاً، أو من قاعدة البيانات الاحتياطية
        phone = item.get("phone") or phones_db.get(student_code, "")
        if not phone:
            print(f"[!] لم يتم العثور على رقم هاتف لـ: {student_name} ({student_code})")
            failed_students.append(f"{student_name} ({student_code}): رقم الهاتف غير متوفر")
            continue

        msg = f"تنبيه إداري: نُحيطكم علماً بغياب التلميذ(ة) {student_name} خلال الحصص التالية: {', '.join(hours)}. المرجو الاتصال بالإدارة لتبرير الغياب."
        encoded_msg = urllib.parse.quote(msg)
        
        try:
            driver.get(f"https://web.whatsapp.com/send?phone={phone}&text={encoded_msg}")
            time.sleep(8)
            
            try:
                send_btn = driver.find_element(By.XPATH, "//span[@data-icon='send'] | //button[@aria-label='Send']")
                send_btn.click()
                time.sleep(3)
                print(f"[OK] تم إرسال إشعار الغياب لولي أمر: {student_name}")
            except Exception:
                # تجربة إرسال بديلة عبر مفتاح Enter
                msg_box = driver.find_element(By.XPATH, '//div[@contenteditable="true"][@data-tab="10"]')
                msg_box.send_keys(Keys.ENTER)
                time.sleep(3)
                print(f"[OK] تم إرسال إشعار الغياب (Enter) لولي أمر: {student_name}")
        except Exception as e:
            print(f"[ERR] فشل إرسال الرسالة لـ {student_name}: {e}")
            failed_students.append(f"{student_name} ({student_code}): {e}")

    # كتابة تقرير الحالات الفاشلة
    with open("failed_report.txt", "w", encoding="utf-8") as f:
        f.write(f"تقرير الإشعارات غير المرسلة - {datetime.now().strftime('%Y-%m-%d %H:%M')}\n")
        f.write("="*50 + "\n")
        for f_item in failed_students:
            f.write(f"- {f_item}\n")
            
    print("\n[OK] اكتملت عملية الإرسال! تم تحديث التقرير في failed_report.txt")

if __name__ == "__main__":
    # استقبال المعلمات بذكاء (سواء عبر argparse أو الوسائط المباشرة sys.argv)
    mode = "massar"
    json_file = "absences_data.json"

    if len(sys.argv) > 1:
        if sys.argv[1].endswith(".json"):
            json_file = sys.argv[1]
            if len(sys.argv) > 2:
                mode = sys.argv[2]
        elif sys.argv[1] in ["massar", "whatsapp"]:
            mode = sys.argv[1]
        elif "--mode" in sys.argv:
            idx = sys.argv.index("--mode")
            if idx + 1 < len(sys.argv):
                mode = sys.argv[idx + 1]

    absences = load_absences_payload(json_file)
    driver = setup_driver()

    if mode == "massar":
        run_massar_automation(driver, absences)
    elif mode == "whatsapp":
        run_whatsapp_automation(driver, absences)

    time.sleep(3)
    driver.quit()