# -*- coding: utf-8 -*-
"""
admission_permit.py
-------------------
توليد "ورقة الإذن بالدخول" (10 قطع فكل صفحة A4) طبق الأصل.

كيستعمل الـ PDF الأصلي (permit_template.pdf) كقالب، وكيبدل غير:
    - أعلى اليمين : المؤسسة   (سطرين، فالوسط)
    - أعلى اليسار : المديرية  (سطرين، فالوسط)
    - وسط الترويسة: اسم الجهة
    - أسفل اليسار : "توقيع الحارس العام :"  (مرسوم بخط Tahoma باش ما يتعلقش بخط ناقص)

الاستعمال من generate_pdf_word.py:
    from admission_permit import generate_admission_permit_pdf
    generate_admission_permit_pdf(output_pdf_path, school_name, directorate, academy, excel_file)

المكتبات: pypdf, reportlab, arabic-reshaper, python-bidi, openpyxl
"""
import io
import os
import re
import sys

import arabic_reshaper
from bidi.algorithm import get_display
from pypdf import PdfReader, PdfWriter
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

# ----------------------------------------------------------------------------
# القيم الافتراضية (كيتستعملو إلا ما لقينا شي حاجة فالتطبيق ولا Excel)
# ----------------------------------------------------------------------------
DEFAULT_SCHOOL = "الثانوية التأهيلية أحمد بن محمد الراشدي"
DEFAULT_DIRECTORATE = "بوجدور"
DEFAULT_ACADEMY = "العيون الساقية الحمراء"
PLACEHOLDER_SCHOOL = "مؤسسة تعليمية"        # القيمة اللي كيحط التطبيق إلا ما كاينش اسم

TEMPLATE_NAME = "permit_template.pdf"

# ----------------------------------------------------------------------------
# هندسة القالب (مقاسة من الـ PDF الأصلي) - الوحدة pt
# كل قطعة: (x0 ديال مستطيل العنوان، top ديالو، حد الإطار اليسار، حد الإطار اليمين)
# ----------------------------------------------------------------------------
PAGE_W, PAGE_H = 595.276, 841.89
_L = (14.42, 287.42)      # إطار العمود الأيسر
_R = (308.98, 581.97)     # إطار العمود الأيمن
ANCHORS = [
    (99.21, 45.04, *_L), (394.17, 46.25, *_R),
    (100.54, 211.43, *_L), (395.41, 212.32, *_R),
    (100.02, 379.27, *_L), (395.03, 378.52, *_R),
    (102.27, 545.47, *_L), (396.16, 545.10, *_R),
    (101.90, 711.67, *_L), (396.53, 711.67, *_R),
]

# مواضع نسبية لمستطيل العنوان:  cx = مركز النص ، base = خط القاعدة (y) ، whiteout = (x0, top, x1, bottom)
BLOCKS = {
    "institution": dict(cx=141.5, base=(-20.0, -9.4), size=7.0, maxw=76,
                        whiteout=(100.5, -29.6, 185.5, -6.0)),
    "directorate": dict(cx=-45.3, base=(-20.0, -9.4), size=7.0, maxw=68,
                        whiteout=(-80.0, -29.6, -3.5, -6.0)),
    "region":      dict(cx=48.9, base=(-4.2,), size=5.1, maxw=88,
                        whiteout=(0.8, -9.3, 95.8, -2.3)),
    # "توقيع الحارس العام :" - كيتكتب مضبوط على اليمين ديال المنطقة
    "signature":   dict(right=-1.0, base=86.2, size=10.0, maxw=79,
                        whiteout=(-80.5, 70.0, -0.3, 92.0)),
}

SIGNATURE_TEXT = "توقيع الحارس العام :"

# ----------------------------------------------------------------------------
# الخطوط
# ----------------------------------------------------------------------------
_FONT_BOLD = [
    r"C:\Windows\Fonts\tahomabd.ttf",
    r"C:\Windows\Fonts\arialbd.ttf",
    "/usr/share/fonts/truetype/msttcorefonts/Tahoma_Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]
_FONT_REG = [
    r"C:\Windows\Fonts\tahoma.ttf",
    r"C:\Windows\Fonts\arial.ttf",
    "/usr/share/fonts/truetype/msttcorefonts/Tahoma.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
]


def _first_existing(paths):
    for p in paths:
        if p and os.path.exists(p):
            return p
    return None


def _register_fonts():
    bold = _first_existing(_FONT_BOLD)
    reg = _first_existing(_FONT_REG)
    if not bold or not reg:
        raise RuntimeError("لم يتم العثور على خط عربي (Tahoma/Arial) في النظام")
    if "PERMIT-Bold" not in pdfmetrics.getRegisteredFontNames():
        pdfmetrics.registerFont(TTFont("PERMIT-Bold", bold))
        pdfmetrics.registerFont(TTFont("PERMIT-Reg", reg))
    return "PERMIT-Bold", "PERMIT-Reg"


# ----------------------------------------------------------------------------
# القالب
# ----------------------------------------------------------------------------
def _find_template(explicit=None):
    candidates = []
    if explicit:
        candidates.append(explicit)
    if getattr(sys, "_MEIPASS", None):                       # داخل exe (onefile)
        candidates.append(os.path.join(sys._MEIPASS, TEMPLATE_NAME))
    here = os.path.dirname(os.path.abspath(__file__))
    exe_dir = os.path.dirname(os.path.abspath(sys.executable))
    cwd = os.getcwd()
    for base in (exe_dir, here, cwd,
                 os.path.join(cwd, "assets", "bin"), os.path.join(cwd, "assets")):
        candidates.append(os.path.join(base, TEMPLATE_NAME))
    found = _first_existing(candidates)
    if not found:
        raise FileNotFoundError(f"ما لقيتش القالب {TEMPLATE_NAME}")
    return found


# ----------------------------------------------------------------------------
# قراءة الأسماء من Excel (اختياري)
# ----------------------------------------------------------------------------
def _clean(s):
    return re.sub(r"\s+", " ", str(s or "").replace("\u200f", "").replace("\u200e", "")).strip()


def _find_value(ws, label, max_rows=15, max_cols=14):
    for row in ws.iter_rows(min_row=1, max_row=max_rows, max_col=max_cols):
        for cell in row:
            if cell.value and label in _clean(cell.value):
                for nxt in ws.iter_cols(min_col=cell.column + 1, max_col=max_cols,
                                        min_row=cell.row, max_row=cell.row):
                    v = _clean(nxt[0].value)
                    if v and not v.endswith(":"):
                        return v
    return ""


def read_names_from_excel(excel_path):
    """كيرجع (school, directorate, academy) من أول شيت. قيم فارغة إلا ما لقاهاش."""
    try:
        import openpyxl
        wb = openpyxl.load_workbook(excel_path, data_only=True, read_only=False)
        ws = wb.worksheets[0]
        return (_find_value(ws, "المؤسسة"),
                _find_value(ws, "المديرية الإقليمية"),
                _find_value(ws, "الأكاديمية"))
    except Exception:
        return "", "", ""


def _resolve_excel(excel_file):
    if not excel_file:
        return None
    here = os.path.dirname(os.path.abspath(__file__))
    for p in (excel_file, os.path.join(here, excel_file), os.path.join(os.getcwd(), excel_file)):
        if os.path.exists(p):
            return p
    return None


def _normalize(school, directorate, academy):
    school = _clean(school).replace("التاهيلية", "التأهيلية")
    if school == PLACEHOLDER_SCHOOL:
        school = ""
    # "إقليم: بوجدور" / "المديرية الإقليمية بوجدور" -> "بوجدور"
    directorate = _clean(re.sub(r"^(المديرية الإقليمية|إقليم)\s*(ب|:)?\s*:?", "", _clean(directorate)))
    # "العيون - الساقية الحمراء" -> "العيون الساقية الحمراء"
    academy = _clean(re.sub(r"\s*[-–—]\s*", " ", _clean(academy)))
    academy = _clean(re.sub(r"^الأكاديمية الجهوية للتربية والتكوين( لجهة)?", "", academy))
    return school, directorate, academy


# ----------------------------------------------------------------------------
# الرسم
# ----------------------------------------------------------------------------
def _shape(text):
    return get_display(arabic_reshaper.reshape(text))


def _fit_size(text, font, size, maxw):
    t = _shape(text)
    while pdfmetrics.stringWidth(t, font, size) > maxw and size > 3:
        size -= 0.2
    return t, size


def _draw_center(c, text, cx, y, font, size, maxw):
    t, size = _fit_size(text, font, size, maxw)
    c.setFont(font, size)
    c.drawCentredString(cx, y, t)


def _draw_right(c, text, x_right, y, font, size, maxw):
    t, size = _fit_size(text, font, size, maxw)
    c.setFont(font, size)
    c.drawRightString(x_right, y, t)


def _wrap_center(c, text, cx, y1, y2, font, size, maxw):
    """يقسم النص على سطرين كيفما أمكن، وكل سطر فالوسط."""
    words = text.split()
    while True:
        lines, cur = [], ""
        for w in words:
            trial = (cur + " " + w).strip()
            if cur and pdfmetrics.stringWidth(_shape(trial), font, size) > maxw:
                lines.append(cur)
                cur = w
            else:
                cur = trial
        lines.append(cur)
        if len(lines) <= 2 or size <= 4:
            break
        size -= 0.2
    for line, y in zip(lines, (y1, y2)):
        _draw_center(c, line, cx, y, font, size, maxw)


def _build_overlay(school, directorate, academy, fb, fr):
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=(PAGE_W, PAGE_H))
    H = PAGE_H

    for ax, atop, left_b, right_b in ANCHORS:
        # 1) مسح القديم (بدون ما نتعداو الإطار)
        c.setFillColorRGB(1, 1, 1)
        for b in BLOCKS.values():
            x0, t0, x1, t1 = b["whiteout"]
            X0 = max(ax + x0, left_b + 2.0)
            X1 = min(ax + x1, right_b - 2.0)
            c.rect(X0, H - (atop + t1), X1 - X0, t1 - t0, stroke=0, fill=1)

        # 2) كتابة الجديد
        c.setFillColorRGB(0, 0, 0)

        b = BLOCKS["institution"]
        _wrap_center(c, school, ax + b["cx"], H - (atop + b["base"][0]),
                     H - (atop + b["base"][1]), fb, b["size"], b["maxw"])

        b = BLOCKS["directorate"]
        _draw_center(c, "المديرية الإقليمية", ax + b["cx"], H - (atop + b["base"][0]),
                     fb, b["size"], b["maxw"])
        _draw_center(c, directorate, ax + b["cx"], H - (atop + b["base"][1]),
                     fb, b["size"], b["maxw"])

        b = BLOCKS["region"]
        _draw_center(c, academy, ax + b["cx"], H - (atop + b["base"][0]),
                     fr, b["size"], b["maxw"])

        b = BLOCKS["signature"]
        _draw_right(c, SIGNATURE_TEXT, ax + b["right"], H - (atop + b["base"]),
                    fb, b["size"], b["maxw"])
    c.save()
    buf.seek(0)
    return buf


# ----------------------------------------------------------------------------
# الدالة الرئيسية
# ----------------------------------------------------------------------------
def generate_admission_permit_pdf(output_pdf_path,
                                  school_name=None,
                                  directorate=None,
                                  academy=None,
                                  excel_file="ListEleve_FINAL.xlsx",
                                  template_path=None):
    """
    كتولد PDF ديال 10 أوراق إذن بالدخول.
    القيم اللي ما تعطاتش كتتجلب من Excel، وإلا ما لقاهاش كتستعمل القيم الافتراضية.
    """
    school, directorate, academy = _normalize(school_name, directorate, academy)

    if not (school and directorate and academy):
        xl = _resolve_excel(excel_file)
        if xl:
            x_school, x_dir, x_acad = _normalize(*read_names_from_excel(xl))
            school = school or x_school
            directorate = directorate or x_dir
            academy = academy or x_acad

    school = school or DEFAULT_SCHOOL
    directorate = directorate or DEFAULT_DIRECTORATE
    academy = academy or DEFAULT_ACADEMY

    fb, fr = _register_fonts()
    template = _find_template(template_path)

    overlay = PdfReader(_build_overlay(school, directorate, academy, fb, fr))

    writer = PdfWriter(clone_from=template)      # pypdf >= 3.17 (يشتغل مع 7.x)
    writer.pages[0].merge_page(overlay.pages[0])

    out_dir = os.path.dirname(os.path.abspath(output_pdf_path))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(output_pdf_path, "wb") as f:
        writer.write(f)
    return output_pdf_path