import base64
import json
import math
import os
import re
import sys
import tempfile
from datetime import datetime, timedelta

import pandas as pd
import pythoncom
import win32com.client
from docx import Document
from docx.enum.section import WD_ORIENT, WD_SECTION
from docx.enum.table import WD_ALIGN_VERTICAL, WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_LINE_SPACING
from docx.oxml import OxmlElement, parse_xml
from docx.oxml.ns import nsdecls, qn
from docx.shared import Cm, Pt, RGBColor

_SCRIPT_DIR = (
    os.path.dirname(os.path.abspath(__file__))
    if "__file__" in globals()
    else os.getcwd()
)
if _SCRIPT_DIR not in sys.path:
    sys.path.insert(0, _SCRIPT_DIR)

for gtk_candidate in (
    r"C:\Program Files\GTK3-Runtime-Win64\bin",
    os.path.dirname(sys.executable) if getattr(sys, "frozen", False) else _SCRIPT_DIR,
):
    if os.path.exists(gtk_candidate) and gtk_candidate not in os.environ.get(
        "PATH", ""
    ):
        try:
            os.add_dll_directory(gtk_candidate)
        except Exception:
            pass
        os.environ["PATH"] = gtk_candidate + os.pathsep + os.environ.get("PATH", "")

import weasyprint

try:
    from admission_permit import generate_admission_permit_pdf
except Exception:
    generate_admission_permit_pdf = None

if getattr(sys.stdout, "reconfigure", None):
    sys.stdout.reconfigure(encoding="utf-8")
if getattr(sys.stderr, "reconfigure", None):
    sys.stderr.reconfigure(encoding="utf-8")


_CACHE = {
    "excel_path": None,
    "excel_mtime": None,
    "xl_obj": None,
    "global_inst": None,
    "global_dir": None,
    "global_year": None,
    "timetable_path": None,
    "timetable_mtime": None,
    "df_time": None,
    "cache_db_path": None,
    "cache_db_mtime": None,
    "cache_db_data": None,
}

_CURRENT_LOGO_PREFS = {}


def get_current_school_year(date_str=None):
    """حساب الموسم الدراسي تلقائياً حسب التاريخ (ينطلق الموسم في شهر شتنبر 9)"""
    dt = None
    if date_str:
        clean_d = str(date_str).strip().replace("-", "/")
        for fmt in ("%d/%m/%Y", "%Y/%m/%d"):
            try:
                dt = datetime.strptime(clean_d[:10], fmt)
                break
            except Exception:
                pass
    if dt is None:
        dt = datetime.now()
    if dt.month >= 9:
        return f"{dt.year}/{dt.year + 1}"
    return f"{dt.year - 1}/{dt.year}"


def kill_blocking_processes():
    """إغلاق أي عملية معلقة لبرنامج Word لتسريع التوليد ومنع التجميد"""
    try:
        if sys.platform == "win32":
            os.system("taskkill /f /im WINWORD.EXE >nul 2>&1")
    except Exception:
        pass


day_eng_to_ar = {
    "Lundi": "الإثنين",
    "Mardi": "الثلاثاء",
    "Mercredi": "الأربعاء",
    "Jeudi": "الخميس",
    "Vendredi": "الجمعة",
    "Samedi": "السبت",
}

arabic_months = {
    1: "يناير",
    2: "فبراير",
    3: "مارس",
    4: "أبريل",
    5: "ماي",
    6: "يونيو",
    7: "يوليوز",
    8: "غشت",
    9: "شتنبر",
    10: "أكتوبر",
    11: "نونبر",
    12: "دجنبر",
}

daily_8_slots = [
    ("H1_M", "9-8"),
    ("H2_M", "10-9"),
    ("H3_M", "11-10"),
    ("H4_M", "12-11"),
    ("H1_S", "15-14"),
    ("H2_S", "16-15"),
    ("H3_S", "17-16"),
    ("H4_S", "18-17"),
]

FEMALE_NAMES = {
    "فاطمة",
    "زهراء",
    "الزهراء",
    "مريم",
    "سارة",
    "حفصة",
    "عائشة",
    "أمينة",
    "خديجة",
    "عبلة",
    "سلمى",
    "هدى",
    "زينب",
    "أسماء",
    "آسيا",
    "حنان",
    "مليكة",
    "نعيمة",
    "حياة",
    "إحسان",
    "دعاء",
    "أميمة",
    "سناء",
    "نهيلة",
    "كوثر",
    "ابتسام",
    "سمية",
    "رقية",
    "صفاء",
    "مروة",
    "إيمان",
    "هاجر",
    "وفاء",
    "نورة",
    "لبنى",
    "شيماء",
    "سعاد",
    "نادية",
    "كريمة",
    "سميرة",
    "رشيدة",
    "لطيفة",
    "فتيحة",
    "جميلة",
    "سهام",
    "إلهام",
    "بشرى",
    "حليمة",
    "زهرة",
    "سعيدة",
    "نجاة",
    "رجاء",
    "لمياء",
    "يسرى",
    "إكرام",
    "وئام",
    "آية",
    "ملاك",
    "جنان",
    "نور",
    "غيثة",
    "هبة",
    "هديل",
    "رانية",
    "دنيا",
    "سكينة",
    "أمال",
    "آمال",
    "بثينة",
    "فردوس",
    "سلسبيل",
    "تسنيم",
    "رحمة",
    "راضية",
    "سليمة",
    "حسناء",
    "نهى",
    "ندى",
    "ريم",
    "لينا",
    "سيرين",
    "وصال",
    "منال",
}


def fix_bidi_parentheses(html_text):
    """منع انعكاس الأقواس مثل الأستاذ(ة) أو (أ) أو (a) في محرك العرض العربي مع تجاهل CSS و JS"""
    if not html_text:
        return html_text

    def _wrap_paren(match):
        inner = match.group(1)
        if re.search(r"[A-Za-z0-9✓]", inner) and not re.search(
            r"[\u0600-\u06FF]", inner
        ):
            return f'<span dir="ltr" style="unicode-bidi: embed; direction: ltr; display: inline;">({inner})</span>'
        return f'<span dir="rtl" style="unicode-bidi: embed; direction: rtl; display: inline;">&rlm;(&rlm;{inner}&rlm;)&rlm;</span>'

    blocks = re.split(
        r"(<style\b[^>]*>.*?</style>|<script\b[^>]*>.*?</script>)",
        html_text,
        flags=re.IGNORECASE | re.DOTALL,
    )
    for b_idx in range(0, len(blocks), 2):
        parts = re.split(r"(<[^>]+>)", blocks[b_idx])
        for i in range(0, len(parts), 2):
            if parts[i]:
                parts[i] = re.sub(r"\(([^()\n]{1,40})\)", _wrap_paren, parts[i])
        blocks[b_idx] = "".join(parts)
    return "".join(blocks)


def get_level_from_code(code):
    """استنتاج اسم المستوى والمسلك بالعربية بدقة لكل المسالك الثانوية بالمغرب"""
    if not code:
        return ""
    raw = str(code).strip().upper()

    if "2BAC" in raw or "2-BAC" in raw:
        prefix = "الثانية بكالوريا "
        if "SMAF" in raw:
            return prefix + "علوم رياضية (أ) – خيار فرنسية"
        if "SMBF" in raw:
            return prefix + "علوم رياضية (ب) – خيار فرنسية"
        if "SMA" in raw:
            return prefix + "علوم رياضية (أ)"
        if "SMB" in raw:
            return prefix + "علوم رياضية (ب)"
        if "SMF" in raw or "SM" in raw:
            return prefix + "علوم رياضية – خيار فرنسية"
        if "PCF" in raw or "PC" in raw:
            return prefix + "علوم فيزيائية – خيار فرنسية"
        if "SVTF" in raw or "SVT" in raw:
            return prefix + "علوم الحياة والأرض"
        if "SEF" in raw or "SE" in raw:
            return prefix + "علوم تجريبية"
        if "SHF" in raw or "SH" in raw:
            return prefix + "علوم إنسانية – خيار فرنسية"
        if "SAF" in raw or "SA" in raw or "LAF" in raw or "LF" in raw or "LSH" in raw:
            return prefix + "آداب وعلوم إنسانية"
        if "STE" in raw:
            return prefix + "علوم وتكنولوجيا كهربائية"
        if "STM" in raw:
            return prefix + "علوم وتكنولوجيا ميكانيكية"
        return prefix + raw

    if "1BAC" in raw or "1-BAC" in raw:
        prefix = "الأولى بكالوريا "
        if "SMAF" in raw:
            return prefix + "علوم رياضية (أ) – خيار فرنسية"
        if "SMBF" in raw:
            return prefix + "علوم رياضية (ب) – خيار فرنسية"
        if "SMA" in raw:
            return prefix + "علوم رياضية (أ)"
        if "SMB" in raw:
            return prefix + "علوم رياضية (ب)"
        if "SMF" in raw or "SM" in raw or "MATH" in raw:
            return prefix + "علوم رياضية – خيار فرنسية"
        if "SEF" in raw or "SE" in raw:
            return prefix + "علوم تجريبية – خيار فرنسية"
        if "SE" in raw:
            return prefix + "علوم تجريبية"
        if "SHF" in raw or "SH" in raw:
            return prefix + "علوم إنسانية – خيار فرنسية"
        if "SAF" in raw or "SA" in raw or "LAF" in raw or "LF" in raw or "LSH" in raw:
            return prefix + "آداب وعلوم إنسانية"
        if "STE" in raw:
            return prefix + "علوم وتكنولوجيا كهربائية"
        if "STM" in raw:
            return prefix + "علوم وتكنولوجيا ميكانيكية"
        return prefix + raw

    if "TC" in raw or "T" in raw:
        prefix = "الجذع المشترك "
        if "CSF" in raw or "SF" in raw or "SEF" in raw:
            return prefix + "العلمي – خيار فرنسية"
        if "CS" in raw or "S" in raw:
            return prefix + "العلمي"
        if "LSHF" in raw or "CAF" in raw or "LAF" in raw or "LF" in raw or "AF" in raw:
            return prefix + "آداب وعلوم إنسانية – خيار فرنسية"
        if "LSH" in raw or "CA" in raw or "A" in raw:
            return prefix + "آداب وعلوم إنسانية"
        return prefix + raw

    return str(code)


def set_cell_margins(cell, top=0, bottom=0, left=1, right=1):
    tcPr = cell._tc.get_or_add_tcPr()
    existing_tcMar = tcPr.find(qn("w:tcMar"))
    if existing_tcMar is not None:
        tcPr.remove(existing_tcMar)
    tcMar = OxmlElement("w:tcMar")
    for m_name, m_val in (
        ("top", top),
        ("bottom", bottom),
        ("left", left),
        ("right", right),
    ):
        node = OxmlElement(f"w:{m_name}")
        node.set(qn("w:w"), str(m_val))
        node.set(qn("w:type"), "dxa")
        tcMar.append(node)
    tcPr.append(tcMar)


def set_cell_vertical_direction(cell, direction="btLr"):
    tcPr = cell._tc.get_or_add_tcPr()
    for child in list(tcPr):
        if child.tag.endswith("textDirection"):
            tcPr.remove(child)
    text_dir = OxmlElement("w:textDirection")
    text_dir.set(qn("w:val"), direction)
    tcPr.append(text_dir)


def remove_all_borders(cell):
    tcPr = cell._tc.get_or_add_tcPr()
    tcBorders = tcPr.find(qn("w:tcBorders"))
    if tcBorders is None:
        tcBorders = OxmlElement("w:tcBorders")
        tcPr.append(tcBorders)
    for border_name in ("top", "bottom", "left", "right", "insideH", "insideV"):
        existing = tcBorders.find(qn(f"w:{border_name}"))
        if existing is not None:
            tcBorders.remove(existing)
        border = OxmlElement(f"w:{border_name}")
        border.set(qn("w:val"), "nil")
        tcBorders.append(border)


def remove_bottom_border(cell):
    tcPr = cell._tc.get_or_add_tcPr()
    tcBorders = tcPr.find(qn("w:tcBorders"))
    if tcBorders is None:
        tcBorders = OxmlElement("w:tcBorders")
        tcPr.append(tcBorders)
    existing_bottom = tcBorders.find(qn("w:bottom"))
    if existing_bottom is not None:
        tcBorders.remove(existing_bottom)
    border = OxmlElement("w:bottom")
    border.set(qn("w:val"), "nil")
    tcBorders.append(border)


def set_thick_left_border(cell):
    tcPr = cell._tc.get_or_add_tcPr()
    tcBorders = tcPr.find(qn("w:tcBorders"))
    if tcBorders is None:
        tcBorders = OxmlElement("w:tcBorders")
        tcPr.append(tcBorders)
    left_border = tcBorders.find(qn("w:left"))
    if left_border is not None:
        tcBorders.remove(left_border)
    border = OxmlElement("w:left")
    border.set(qn("w:val"), "single")
    border.set(qn("w:sz"), "8")
    border.set(qn("w:space"), "0")
    border.set(qn("w:color"), "000000")
    tcBorders.append(border)


def format_teacher_name(raw_teacher):
    if not raw_teacher or pd.isna(raw_teacher) or raw_teacher == "-":
        return ""
    cleaned = re.sub(r"\([^)]*\)", "", str(raw_teacher)).replace("()", "").strip()
    if not cleaned:
        return ""
    parts = cleaned.split()
    if len(parts) == 1:
        surname = cleaned
    elif len(parts) == 2:
        surname = parts[1]
    elif parts[0] in ("أيت", "ايت", "بن", "ولد", "آيت"):
        surname = f"{parts[0]} {parts[1]}"
    elif parts[-2] in ("بن", "أيت", "ايت"):
        surname = f"{parts[-2]} {parts[-1]}"
    else:
        surname = f"{parts[-2]} {parts[-1]}"
    return "ذ." + surname


def fix_word_bidi_text(text):
    """منع انعكاس الأقواس مثل الأستاذ(ة) أو (أ) أو (ب) داخل ملفات Word"""
    if not text:
        return text
    s = str(text)
    if re.search(r"[\u0600-\u06FF]", s):

        def _repl(m):
            inner = m.group(1)
            if re.search(r"[A-Za-z0-9]", inner) and not re.search(
                r"[\u0600-\u06FF]", inner
            ):
                return f"\u200e({inner})\u200e"
            return f"\u200f(\u200f{inner}\u200f)\u200f"

        s = re.sub(r"\(([^()\n]+)\)", _repl, s)
    return s


def format_cell(
    cell,
    text,
    bold=False,
    font_size=9.0,
    bg_color=None,
    font_color=None,
    align=WD_ALIGN_PARAGRAPH.CENTER,
    line_spacing=0.85,
    nowrap=False,
    pad_left=1,
    pad_right=1,
    text_bg_color=None,
):
    text = fix_word_bidi_text(text)
    has_arabic = bool(re.search(r"[\u0600-\u06FF]", str(text or "")))
    cell.text = text
    cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
    tcPr = cell._tc.get_or_add_tcPr()
    if bg_color:
        shd = OxmlElement("w:shd")
        shd.set(qn("w:val"), "clear")
        shd.set(qn("w:color"), "auto")
        shd.set(qn("w:fill"), bg_color)
        tcPr.append(shd)
    if nowrap:
        noWrap = OxmlElement("w:noWrap")
        tcPr.append(noWrap)
    set_cell_margins(cell, top=0, bottom=0, left=pad_left, right=pad_right)

    eff_line_spacing = max(line_spacing, 1.25) if text_bg_color else line_spacing

    for p in cell.paragraphs:
        p.alignment = align
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing = eff_line_spacing
        for run in p.runs:
            run.font.name = "Times New Roman"
            run.font.size = Pt(font_size)
            run.bold = bold
            if font_color:
                run.font.color.rgb = font_color
            rPr = run._element.get_or_add_rPr()
            if text_bg_color:
                shd = OxmlElement("w:shd")
                shd.set(qn("w:val"), "clear")
                shd.set(qn("w:color"), "auto")
                shd.set(qn("w:fill"), text_bg_color)
                rPr.append(shd)
            rPr.rFonts.set(qn("w:cs"), "Times New Roman")


def convert_docx_to_pdf_safe(docx_path, pdf_path):
    pythoncom.CoInitialize()
    word = None
    try:
        abs_docx = os.path.abspath(docx_path)
        abs_pdf = os.path.abspath(pdf_path)
        os.makedirs(os.path.dirname(abs_pdf), exist_ok=True)
        if os.path.exists(abs_pdf):
            try:
                os.remove(abs_pdf)
            except Exception:
                pass
        word = win32com.client.DispatchEx("Word.Application")
        word.Visible = False
        word.DisplayAlerts = 0
        try:
            word.ScreenUpdating = False
            word.Options.CheckSpellingAsYouType = False
            word.Options.CheckGrammarAsYouType = False
            word.Options.SuggestSpellingCorrections = False
            word.Options.EnableBackgroundPrinting = False
            word.Options.ConfirmConversions = False
            word.Options.WarnBeforeSavingPrintingSending = False
        except Exception:
            pass
        wb = word.Documents.Open(
            abs_docx,
            ConfirmConversions=False,
            ReadOnly=True,
            AddToRecentFiles=False,
            NoEncodingDialog=True,
        )
        wb.ExportAsFixedFormat(
            OutputFileName=abs_pdf, ExportFormat=17, OpenAfterExport=False
        )
        wb.Close(False)

    except Exception as e:
        raise e
    finally:
        if word:
            try:
                word.Quit(False)
            except Exception:
                pass
        pythoncom.CoUninitialize()


def extract_global_metadata(xl_obj):
    institution, directorate, year = "", "", ""
    default_year = get_current_school_year()
    if not xl_obj or not xl_obj.sheet_names:
        return (
            "الثانوية التأهيلية أحمد بن محمد الراشدي",
            "إقليم: بوجدور",
            default_year,
        )
    try:
        df = xl_obj.parse(xl_obj.sheet_names[0], nrows=10, header=None)
        for r in range(min(10, len(df))):
            row = df.iloc[r]
            for c in range(len(row)):
                val = str(row.iloc[c]).strip() if pd.notna(row.iloc[c]) else ""
                if (
                    "المؤسسة" in val or "etablissement" in val.lower()
                ) and not institution:
                    for nc in range(c + 1, len(row)):
                        v = str(row.iloc[nc]).strip() if pd.notna(row.iloc[nc]) else ""
                        if (
                            v
                            and v.lower() != "nan"
                            and not v.endswith(":")
                            and "المؤسسة" not in v
                        ):
                            institution = v
                            break
                if (
                    "المديرية الإقليمية" in val
                    or "إقليم" in val
                    or "delegation" in val.lower()
                ) and not directorate:
                    for nc in range(c + 1, len(row)):
                        v = str(row.iloc[nc]).strip() if pd.notna(row.iloc[nc]) else ""
                        if (
                            v
                            and v.lower() != "nan"
                            and not v.endswith(":")
                            and "المديرية" not in v
                            and "الأكاديمية" not in v
                        ):
                            directorate = v
                            break
                if ("السنة" in val or "annee" in val.lower()) and not year:
                    for nc in range(c + 1, len(row)):
                        v = str(row.iloc[nc]).strip() if pd.notna(row.iloc[nc]) else ""
                        if (
                            v
                            and v.lower() != "nan"
                            and not v.endswith(":")
                            and "السنة" not in v
                        ):
                            year = v
                            break
    except Exception:
        pass
    if not institution:
        institution = "الثانوية التأهيلية أحمد بن محمد الراشدي"
    if not directorate:
        directorate = "إقليم: بوجدور"
    if not year:
        year = default_year
    return (institution, directorate, year)


def get_cached_excel(excel_path):
    if not os.path.exists(excel_path):
        return (
            None,
            "الثانوية التأهيلية أحمد بن محمد الراشدي",
            "إقليم: بوجدور",
            get_current_school_year(),
        )
    current_mtime = os.path.getmtime(excel_path)
    if _CACHE["excel_path"] != excel_path or _CACHE["excel_mtime"] != current_mtime:
        xl_obj = pd.ExcelFile(excel_path)
        inst, directorate, year = extract_global_metadata(xl_obj)
        _CACHE["excel_path"] = excel_path
        _CACHE["excel_mtime"] = current_mtime
        _CACHE["xl_obj"] = xl_obj
        _CACHE["global_inst"] = inst
        _CACHE["global_dir"] = directorate
        _CACHE["global_year"] = year
    return (
        _CACHE["xl_obj"],
        _CACHE["global_inst"],
        _CACHE["global_dir"],
        _CACHE["global_year"],
    )


def get_cached_timetable(timetable_file, timetable_data):
    if timetable_data:
        return pd.DataFrame(timetable_data)
    if os.path.exists(timetable_file):
        current_mtime = os.path.getmtime(timetable_file)
        if (
            _CACHE["timetable_path"] != timetable_file
            or _CACHE["timetable_mtime"] != current_mtime
        ):
            df_time = pd.read_csv(timetable_file)
            _CACHE["timetable_path"] = timetable_file
            _CACHE["timetable_mtime"] = current_mtime
            _CACHE["df_time"] = df_time
        return _CACHE["df_time"]
    return pd.DataFrame()


def get_cached_flutter_db(cache_db_path):
    """قراءة قاعدة البيانات المخزنة مؤقتاً من طرف تطبيق Flutter"""
    if not cache_db_path or not os.path.exists(cache_db_path):
        return {}
    mtime = os.path.getmtime(cache_db_path)
    if _CACHE["cache_db_path"] != cache_db_path or _CACHE["cache_db_mtime"] != mtime:
        with open(cache_db_path, "r", encoding="utf-8") as f:
            _CACHE["cache_db_data"] = json.load(f)
        _CACHE["cache_db_path"] = cache_db_path
        _CACHE["cache_db_mtime"] = mtime
    return _CACHE["cache_db_data"] or {}


WEEKLY_LEGAL_NOTE = (
    "ملاحظة هامة: التلاميذ المشار إليهم أعلاه، موضوع مسطرة تتبع إداري وتربوي جارية "
    "(مواظبة / سلوك / تسوية وضعية)؛ يُمنع السماح لهم بولوج القسم إلا بعد الإدلاء ببطاقة الدخول "
    "المؤشر عليها من الإدارة. كما نُذكّر بأن جميع التقارير وساعات التغيب والملاحظات المسجلة "
    "تُضمَّن رسمياً وبصفة دائمة في الملف المدرسي للتلميذ، وتُحال على مجلس القسم لترتيب كافة "
    "الآثار التربوية والتقويمية والتأديبية الجاري بها العمل طبقاً للنظام الداخلي والمذكرات الوزارية المنظمة."
)


def _append_weekly_legal_note(doc, students_count):
    note_fs = (
        6.2
        if students_count <= 28
        else (5.6 if students_count <= 36 else (5.1 if students_count <= 44 else 4.7))
    )
    p_note = doc.add_paragraph()
    p_note.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
    p_note.paragraph_format.space_before = Pt(2)
    p_note.paragraph_format.space_after = Pt(0)
    p_note.paragraph_format.line_spacing = 0.88
    p_note._p.get_or_add_pPr().append(parse_xml(f"<w:bidi {nsdecls('w')}/>"))
    pPr = p_note._p.get_or_add_pPr()
    pBdr = parse_xml(
        f"<w:pBdr {nsdecls('w')}>"
        f'<w:top w:val="single" w:sz="4" w:space="2" w:color="444444"/>'
        f"</w:pBdr>"
    )
    pPr.append(pBdr)
    run = p_note.add_run(fix_word_bidi_text(WEEKLY_LEGAL_NOTE))
    run.font.name = "Times New Roman"
    run.font.size = Pt(note_fs)
    run.bold = True
    rPr = run._element.get_or_add_rPr()
    rPr.rFonts.set(qn("w:cs"), "Times New Roman")
    rPr.append(OxmlElement("w:rtl"))


def generate_custom_weekly_pdf(
    start_date_str,
    selected_classes,
    output_pdf_path,
    action="generate",
    students_data=None,
    timetable_data=None,
    excel_file="ListEleve_FINAL.xlsx",
    timetable_file="LUNDI_timetable - pc.csv",
    suspended_names=None,
):
    suspended_set = {
        str(x).strip().lower() for x in (suspended_names or []) if str(x).strip()
    }
    kill_blocking_processes()
    start_date = datetime.strptime(start_date_str, "%Y-%m-%d")

    possible_paths = [
        excel_file,
        os.path.join(_SCRIPT_DIR, excel_file),
        os.path.join(os.getcwd(), excel_file),
    ]
    resolved_excel_path = next(
        (p for p in possible_paths if os.path.exists(p)), excel_file
    )

    xl_obj, global_inst, global_dir, global_year = get_cached_excel(resolved_excel_path)
    df_time = get_cached_timetable(timetable_file, timetable_data)

    has_students_json = bool(students_data)
    df_all_students = (
        pd.DataFrame(students_data) if has_students_json else pd.DataFrame()
    )
    sheet_map = (
        {str(s).strip().upper(): s for s in xl_obj.sheet_names} if xl_obj else {}
    )

    days_ar_names = ["الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
    day_title_map = {}
    for i in range(6):
        d = start_date + timedelta(days=i)
        m_ar = arabic_months.get(d.month, "")
        day_str_full = f"{days_ar_names[i]} {d.day} {m_ar}"
        short_m = m_ar[:3] if len(m_ar) > 3 else m_ar
        day_str_short = f"{days_ar_names[i]} {d.day} {short_m}"
        day_title_map[days_ar_names[i]] = {"full": day_str_full, "short": day_str_short}

    doc = Document()
    section = doc.sections[0]
    section.orientation = WD_ORIENT.LANDSCAPE
    section.page_width = Cm(29.7)
    section.page_height = Cm(21.0)
    section.top_margin = Cm(0.28)
    section.bottom_margin = Cm(0.28)
    section.left_margin = Cm(1.8)
    section.right_margin = Cm(1.8)

    for idx_sheet, target_sheet in enumerate(selected_classes):
        students = []
        actual_sheet = sheet_map.get(str(target_sheet).strip().upper())
        level = ""
        class_code = target_sheet

        if has_students_json and not df_all_students.empty:
            cls_col = next(
                (
                    c
                    for c in ["class", "Students Sets", "قسم", "القسم", "classe"]
                    if c in df_all_students.columns
                ),
                None,
            )
            df_cls = (
                df_all_students[
                    df_all_students[cls_col].astype(str).str.upper()
                    == target_sheet.upper()
                ]
                if cls_col
                else df_all_students
            )
            for _, r in df_cls.iterrows():
                n = str(r.get("full_name", r.get("name", ""))).strip()
                if not n:
                    last = str(
                        r.get("val_nasab", r.get("nasab", r.get("last_name", "")))
                    ).strip()
                    first = str(
                        r.get("val_ism", r.get("ism", r.get("first_name", "")))
                    ).strip()
                    n = f"{last} {first}".strip()
                if n and "النسب" not in n:
                    students.append(n)
        elif xl_obj and actual_sheet:
            df_class = xl_obj.parse(actual_sheet)
            for idx, row in df_class.iterrows():
                if idx < 9:
                    row_vals = [
                        str(row.iloc[c]).strip() if pd.notna(row.iloc[c]) else ""
                        for c in range(len(row))
                    ]
                    for c, val in enumerate(row_vals):
                        if "المستوى" in val and not level:
                            for nc in range(c + 1, len(row_vals)):
                                v = row_vals[nc]
                                if (
                                    v
                                    and v.lower() != "nan"
                                    and not v.endswith(":")
                                    and "المستوى" not in v
                                ):
                                    level = v
                                    break
                    continue
                val_id = row.iloc[1]
                val_nasab = str(row.iloc[2]).strip() if pd.notna(row.iloc[2]) else ""
                val_ism = str(row.iloc[3]).strip() if pd.notna(row.iloc[3]) else ""
                if (
                    pd.notna(val_id)
                    and val_nasab
                    and val_nasab != "nan"
                    and "النسب" not in val_nasab
                ):
                    students.append(f"{val_nasab} {val_ism}")

        students.append("")
        institution, directorate, year = global_inst, global_dir, global_year
        if (
            not level
            or level == "nan"
            or level.strip().upper() == str(target_sheet).strip().upper()
        ):
            level = get_level_from_code(target_sheet)

        cls_t_col = next(
            (
                c
                for c in ["Students Sets", "class", "قسم", "القسم"]
                if c in df_time.columns
            ),
            None,
        )
        class_timetable = (
            df_time[df_time[cls_t_col].astype(str).str.upper() == target_sheet.upper()]
            if cls_t_col
            else pd.DataFrame()
        )
        teachers_grid = {d: {} for d in day_eng_to_ar.values()}

        for _, r in class_timetable.iterrows():
            d_raw = str(r.get("Day", r.get("day", "")))
            h_raw = str(r.get("Hour", r.get("hour", "")))
            teacher_raw = (
                str(r.get("Teachers", r.get("teacher", "")))
                if pd.notna(r.get("Teachers", r.get("teacher", None)))
                else ""
            )
            parts = d_raw.split("_")
            d_eng = parts[0]
            period = parts[1] if len(parts) > 1 else "M"
            if d_eng not in day_eng_to_ar:
                continue
            teachers_grid[day_eng_to_ar[d_eng]][f"{h_raw}_{period}"] = teacher_raw
        active_slots_per_day = {}
        for d_ar in days_ar_names:
            slots = [
                (sk, sl) for sk, sl in daily_8_slots if teachers_grid[d_ar].get(sk)
            ]
            if d_ar == "السبت" and not slots:
                continue
            if not slots:
                slots = [("dummy", "-")]
            active_slots_per_day[d_ar] = slots

        active_days_ordered = [d for d in days_ar_names if d in active_slots_per_day]
        valid_names = [name for name in students if name]
        max_name_len = max([len(n) for n in valid_names]) if valid_names else 10
        name_width_cm = max(3.0, max_name_len * 0.135)
        total_students_count = len(valid_names)
        has_suspended_in_class = any(
            str(n).strip().lower() in suspended_set for n in valid_names
        )
        total_rows_to_fit = max(1, len(students))
        available_height_cm = 14.8 if has_suspended_in_class else 16.2
        row_h_cm = min(0.62, max(0.25, available_height_cm / total_rows_to_fit))
        row_h_twips = int(row_h_cm * 567)
        cell_font_sz = 10.0 if row_h_cm >= 0.48 else 9.0

        if idx_sheet > 0:
            doc.add_section(WD_SECTION.NEW_PAGE)
            sec = doc.sections[-1]
            sec.orientation = WD_ORIENT.LANDSCAPE
            sec.page_width = Cm(29.7)
            sec.page_height = Cm(21.0)
            sec.top_margin = Cm(0.28)
            sec.bottom_margin = Cm(0.28)
            sec.left_margin = Cm(1.8)
            sec.right_margin = Cm(1.8)

        header_table = doc.add_table(rows=1, cols=3)
        header_table.alignment = WD_TABLE_ALIGNMENT.CENTER
        header_table.autofit = False
        tblPr_h = header_table._tbl.tblPr
        tblPr_h.append(OxmlElement("w:bidiVisual"))
        tblLayout = OxmlElement("w:tblLayout")
        tblLayout.set(qn("w:type"), "fixed")
        tblPr_h.append(tblLayout)
        tblW = OxmlElement("w:tblW")
        tblW.set(qn("w:w"), "14572")
        tblW.set(qn("w:type"), "dxa")
        tblPr_h.append(tblW)

        cell_right = header_table.cell(0, 0)
        format_cell(
            cell_right,
            class_code,
            bold=True,
            font_size=9.5,
            text_bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.RIGHT,
            nowrap=True,
            pad_right=0,
        )
        cell_right.width = Cm(4.0)
        remove_all_borders(cell_right)

        cell_mid = header_table.cell(0, 1)
        title_parts = ["ورقة الغياب الأسبوعية"]
        if institution:
            title_parts.append(institution)
        if directorate:
            title_parts.append(directorate)
        if year:
            title_parts.append(year)
        format_cell(
            cell_mid,
            " - ".join(title_parts),
            bold=True,
            font_size=8.5,
            align=WD_ALIGN_PARAGRAPH.CENTER,
            nowrap=True,
        )
        cell_mid.width = Cm(13.7)
        remove_all_borders(cell_mid)

        cell_left = header_table.cell(0, 2)
        format_cell(
            cell_left,
            level,
            bold=True,
            font_size=9.5,
            text_bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.LEFT,
            nowrap=True,
            pad_left=0,
        )
        cell_left.width = Cm(8.0)
        remove_all_borders(cell_left)

        p = doc.add_paragraph()
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing_rule = WD_LINE_SPACING.EXACTLY
        p.paragraph_format.line_spacing = Pt(4.0)

        total_cols = (
            2
            + sum(1 + len(active_slots_per_day[d]) for d in active_days_ordered)
            + (len(active_days_ordered) - 1)
        )
        total_rows = len(students) + 5
        table = doc.add_table(rows=total_rows, cols=total_cols)
        table.alignment = WD_TABLE_ALIGNMENT.CENTER
        table.style = "Table Grid"
        table.autofit = False
        table._tbl.tblPr.append(OxmlElement("w:bidiVisual"))
        all_cells = [r.cells for r in table.rows]

        cell_ret = all_cells[0][0].merge(all_cells[1][0])
        format_cell(
            cell_ret, "رت", bold=True, font_size=10.0, bg_color="E0E0E0", nowrap=True
        )
        cell_ret.width = Cm(0.4)

        cell_name = table.cell(0, 1).merge(table.cell(1, 1))
        format_cell(
            cell_name,
            "اسم التلميذ",
            bold=True,
            font_size=10.0,
            bg_color="E0E0E0",
            nowrap=True,
        )
        cell_name.width = Cm(name_width_cm)

        time_row = table.rows[1]
        trHeight = OxmlElement("w:trHeight")
        trHeight.set(qn("w:val"), "450")
        trHeight.set(qn("w:hRule"), "atLeast")
        time_row._tr.get_or_add_trPr().append(trHeight)

        col_idx = 2
        thick_border_cols = []
        for i, day_ar in enumerate(active_days_ordered):
            num_slots = len(active_slots_per_day[day_ar])
            slots = active_slots_per_day[day_ar]
            if num_slots <= 2:
                day_title = day_ar
            elif num_slots == 3:
                day_title = day_title_map[day_ar]["short"]
            else:
                day_title = day_title_map[day_ar]["full"]

            for r_h in (0, 1):
                c_seq = table.cell(r_h, col_idx)
                format_cell(c_seq, "", bg_color="FFFFFF")
                remove_all_borders(c_seq)

            day_cell = table.cell(0, col_idx + 1)
            if num_slots > 1:
                day_cell.merge(table.cell(0, col_idx + num_slots))
            format_cell(
                day_cell,
                day_title,
                bold=True,
                font_size=9.0,
                bg_color="E0E0E0",
                nowrap=True,
            )

            for s_idx, (slot_key, slot_label) in enumerate(slots):
                h_cell = table.cell(1, col_idx + 1 + s_idx)
                format_cell(
                    h_cell,
                    slot_label,
                    bold=True,
                    font_size=8.5,
                    bg_color="F5F5F5",
                    nowrap=True,
                )
                set_cell_vertical_direction(h_cell, "btLr")
                h_cell.width = Cm(row_h_cm)
                if (
                    "_M" in slot_key
                    and (s_idx + 1) < len(slots)
                    and "_S" in slots[s_idx + 1][0]
                ):
                    thick_border_cols.append(col_idx + 1 + s_idx + 1)

            col_idx += 1 + num_slots
            if i < len(active_days_ordered) - 1:
                for r_h in (0, 1):
                    sp = table.cell(r_h, col_idx)
                    format_cell(sp, "", bg_color="FFFFFF")
                    remove_all_borders(sp)
                    sp.width = Cm(0.15)
                col_idx += 1

        student_counter = 1
        clear_gray_color = RGBColor(120, 120, 120)
        for idx, st_name in enumerate(students):
            r_row = table.rows[idx + 2]
            trH = OxmlElement("w:trHeight")
            trH.set(qn("w:val"), str(row_h_twips))
            trH.set(qn("w:hRule"), "exact")
            r_row._tr.get_or_add_trPr().append(trH)
            r_cells = r_row.cells
            is_suspended = bool(
                st_name and str(st_name).strip().lower() in suspended_set
            )
            susp_bg = "E5E7EB" if is_suspended else None
            if st_name:
                curr_num = str(student_counter)
                ret_display = f"{curr_num}*" if is_suspended else curr_num
                format_cell(
                    r_cells[0],
                    ret_display,
                    bold=True,
                    font_size=(
                        max(8.0, cell_font_sz - 1.0) if is_suspended else cell_font_sz
                    ),
                    bg_color=susp_bg,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    nowrap=True,
                )
                student_counter += 1
            else:
                curr_num = ""
                format_cell(
                    r_cells[0],
                    "",
                    font_size=cell_font_sz,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    nowrap=True,
                )

            format_cell(
                r_cells[1],
                st_name,
                bold=is_suspended,
                font_size=cell_font_sz,
                bg_color=susp_bg,
                align=WD_ALIGN_PARAGRAPH.RIGHT,
                nowrap=True,
                pad_right=80,
            )

            c_idx = 2
            for i, day_ar in enumerate(active_days_ordered):
                day_num_cell = r_cells[c_idx]
                format_cell(
                    day_num_cell,
                    curr_num if curr_num else "",
                    font_size=8.0,
                    font_color=clear_gray_color,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    nowrap=True,
                )
                day_num_cell.width = Cm(0.35)
                c_idx += 1
                for _ in active_slots_per_day[day_ar]:
                    slot_cell = r_cells[c_idx]
                    format_cell(slot_cell, "", font_size=9.0, nowrap=True)
                    slot_cell.width = Cm(row_h_cm)
                    c_idx += 1
                if i < len(active_days_ordered) - 1:
                    spacer_cell = r_cells[c_idx]
                    format_cell(spacer_cell, "", bg_color="FFFFFF")
                    remove_all_borders(spacer_cell)
                    c_idx += 1

        row_abs = table.rows[len(students) + 2].cells
        row_abs[0].merge(row_abs[1])
        format_cell(
            row_abs[0],
            "عدد المتغيبين",
            bold=True,
            font_size=10.0,
            bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.CENTER,
            nowrap=True,
        )
        c_idx = 2
        for i, day_ar in enumerate(active_days_ordered):
            format_cell(row_abs[c_idx], "", bg_color="FFFFFF")
            remove_all_borders(row_abs[c_idx])
            c_idx += 1
            for _ in active_slots_per_day[day_ar]:
                format_cell(row_abs[c_idx], "", font_size=9.0, nowrap=True)
                c_idx += 1
            if i < len(active_days_ordered) - 1:
                format_cell(row_abs[c_idx], "", bg_color="FFFFFF")
                remove_all_borders(row_abs[c_idx])
                c_idx += 1

        sig_row_idx = len(students) + 3
        row_sig_obj = table.rows[sig_row_idx]
        trH_sig = OxmlElement("w:trHeight")
        trH_sig.set(qn("w:val"), "700")
        trH_sig.set(qn("w:hRule"), "atLeast")
        row_sig_obj._tr.get_or_add_trPr().append(trH_sig)

        row_sig = row_sig_obj.cells
        row_sig[0].merge(row_sig[1])
        format_cell(
            row_sig[0],
            "توقيعات الأساتذة",
            bold=True,
            font_size=10.0,
            bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.CENTER,
            nowrap=True,
        )
        faded_teacher_color = RGBColor(100, 100, 100)
        c_idx = 2
        for i, day_ar in enumerate(active_days_ordered):
            format_cell(row_sig[c_idx], "", bg_color="FFFFFF")
            remove_all_borders(row_sig[c_idx])
            c_idx += 1
            for slot_key, _ in active_slots_per_day[day_ar]:
                t_name = format_teacher_name(teachers_grid[day_ar].get(slot_key, ""))
                format_cell(
                    row_sig[c_idx],
                    t_name,
                    font_size=8.0,
                    bold=True,
                    font_color=faded_teacher_color,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    nowrap=True,
                )
                set_cell_vertical_direction(row_sig[c_idx], "btLr")
                c_idx += 1
            if i < len(active_days_ordered) - 1:
                format_cell(row_sig[c_idx], "", bg_color="FFFFFF")
                remove_all_borders(row_sig[c_idx])
                c_idx += 1

        for r_idx in range(1, len(students) + 4):
            for c_sep in thick_border_cols:
                set_thick_left_border(table.rows[r_idx].cells[c_sep])

        row_admin = table.rows[len(students) + 4].cells
        row_admin[0].merge(row_admin[1])
        format_cell(
            row_admin[0],
            "يوجهون إلى الإدارة",
            bold=True,
            font_size=10.0,
            bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.CENTER,
            nowrap=True,
        )
        remove_bottom_border(row_admin[0])
        c_idx = 2
        for i, day_ar in enumerate(active_days_ordered):
            format_cell(row_admin[c_idx], "", bg_color="FFFFFF")
            remove_all_borders(row_admin[c_idx])
            c_idx += 1
            slots = active_slots_per_day[day_ar]
            m_indices = [idx for idx, (k, l) in enumerate(slots) if "_M" in k]
            a_indices = [idx for idx, (k, l) in enumerate(slots) if "_S" in k]
            if m_indices:
                st_c = row_admin[c_idx + m_indices[0]]
                if len(m_indices) > 1:
                    st_c.merge(row_admin[c_idx + m_indices[-1]])
                format_cell(st_c, "")
                remove_bottom_border(st_c)
            if a_indices:
                st_c = row_admin[c_idx + a_indices[0]]
                if len(a_indices) > 1:
                    st_c.merge(row_admin[c_idx + a_indices[-1]])
                format_cell(st_c, "")
                remove_bottom_border(st_c)
                if m_indices:
                    set_thick_left_border(st_c)
            c_idx += len(slots)
            if i < len(active_days_ordered) - 1:
                format_cell(row_admin[c_idx], "", bg_color="FFFFFF")
                remove_all_borders(row_admin[c_idx])
                c_idx += 1

        if has_suspended_in_class:
            _append_weekly_legal_note(doc, total_students_count)

    docx_path = os.path.join(tempfile.gettempdir(), f"temp_grilles_{os.getpid()}.docx")
    doc.save(docx_path)
    convert_docx_to_pdf_safe(docx_path, output_pdf_path)
    if os.path.exists(docx_path):
        os.remove(docx_path)
    if action == "print":
        try:
            os.startfile(output_pdf_path, "print")
        except Exception:
            os.startfile(output_pdf_path)


def generate_standard_weekly_pdf(
    start_date_str,
    selected_classes,
    output_pdf_path,
    action="generate",
    students_data=None,
    timetable_data=None,
    excel_file="ListEleve_FINAL.xlsx",
    timetable_file="LUNDI_timetable - pc.csv",
    suspended_names=None,
):
    suspended_set = {
        str(x).strip().lower() for x in (suspended_names or []) if str(x).strip()
    }
    kill_blocking_processes()
    try:
        start_date = datetime.strptime(start_date_str, "%Y-%m-%d")
    except Exception:
        start_date = datetime.strptime(start_date_str, "%d/%m/%Y")

    possible_paths = [
        excel_file,
        os.path.join(_SCRIPT_DIR, excel_file),
        os.path.join(os.getcwd(), excel_file),
    ]
    resolved_excel_path = next(
        (p for p in possible_paths if p and os.path.exists(p)), excel_file
    )
    xl_obj, global_inst, global_dir, global_year = get_cached_excel(resolved_excel_path)

    has_students_json = bool(students_data)
    df_all_students = (
        pd.DataFrame(students_data) if has_students_json else pd.DataFrame()
    )
    sheet_map = (
        {str(s).strip().upper(): s for s in xl_obj.sheet_names} if xl_obj else {}
    )

    days_ar_names = ["الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
    day_title_map = {}
    for i in range(6):
        d = start_date + timedelta(days=i)
        m_ar = arabic_months.get(d.month, "")
        day_title_map[days_ar_names[i]] = {"full": f"{days_ar_names[i]} {d.day} {m_ar}"}

    doc = Document()
    section = doc.sections[0]
    section.orientation = WD_ORIENT.LANDSCAPE
    section.page_width = Cm(29.7)
    section.page_height = Cm(21.0)
    section.top_margin = Cm(0.28)
    section.bottom_margin = Cm(0.28)
    section.left_margin = Cm(0.8)
    section.right_margin = Cm(0.8)

    for idx_sheet, target_sheet in enumerate(selected_classes):
        students = []
        actual_sheet = sheet_map.get(str(target_sheet).strip().upper())
        level = ""
        class_code = target_sheet

        if has_students_json and not df_all_students.empty:
            cls_col = next(
                (
                    c
                    for c in ["class", "Students Sets", "قسم", "القسم", "classe"]
                    if c in df_all_students.columns
                ),
                None,
            )
            df_cls = (
                df_all_students[
                    df_all_students[cls_col].astype(str).str.upper()
                    == target_sheet.upper()
                ]
                if cls_col
                else df_all_students
            )
            for _, r in df_cls.iterrows():
                n = str(r.get("full_name", r.get("name", ""))).strip()
                if not n:
                    last = str(
                        r.get("val_nasab", r.get("nasab", r.get("last_name", "")))
                    ).strip()
                    first = str(
                        r.get("val_ism", r.get("ism", r.get("first_name", "")))
                    ).strip()
                    n = f"{last} {first}".strip()
                if n and "النسب" not in n:
                    students.append(n)
        elif xl_obj and actual_sheet:
            df_class = xl_obj.parse(actual_sheet)
            for idx, row in df_class.iterrows():
                if idx < 9:
                    row_vals = [
                        str(row.iloc[c]).strip() if pd.notna(row.iloc[c]) else ""
                        for c in range(len(row))
                    ]
                    for c, val in enumerate(row_vals):
                        if "المستوى" in val and not level:
                            for nc in range(c + 1, len(row_vals)):
                                v = row_vals[nc]
                                if (
                                    v
                                    and v.lower() != "nan"
                                    and not v.endswith(":")
                                    and "المستوى" not in v
                                ):
                                    level = v
                                    break
                    continue
                val_id = row.iloc[1]
                val_nasab = str(row.iloc[2]).strip() if pd.notna(row.iloc[2]) else ""
                val_ism = str(row.iloc[3]).strip() if pd.notna(row.iloc[3]) else ""
                if (
                    pd.notna(val_id)
                    and val_nasab
                    and val_nasab != "nan"
                    and "النسب" not in val_nasab
                ):
                    students.append(f"{val_nasab} {val_ism}")

        students.append("")
        institution, directorate, year = global_inst, global_dir, global_year
        if (
            not level
            or level == "nan"
            or level.strip().upper() == str(target_sheet).strip().upper()
        ):
            level = get_level_from_code(target_sheet)

        active_slots_per_day = {d: daily_8_slots for d in days_ar_names}
        active_days_ordered = days_ar_names
        valid_names = [name for name in students if name]
        name_width_cm = 3.2
        total_students_count = len(valid_names)
        has_suspended_in_class = any(
            str(n).strip().lower() in suspended_set for n in valid_names
        )
        total_rows_to_fit = max(1, len(students))
        available_height_cm = 14.8 if has_suspended_in_class else 16.2
        row_h_cm = min(0.62, max(0.25, available_height_cm / total_rows_to_fit))
        row_h_twips = int(row_h_cm * 567)
        cell_font_sz = 10.0 if row_h_cm >= 0.48 else 9.0

        if idx_sheet > 0:
            doc.add_section(WD_SECTION.NEW_PAGE)
            sec = doc.sections[-1]
            sec.orientation = WD_ORIENT.LANDSCAPE
            sec.page_width = Cm(29.7)
            sec.page_height = Cm(21.0)
            sec.top_margin = Cm(0.28)
            sec.bottom_margin = Cm(0.28)
            sec.left_margin = Cm(0.8)
            sec.right_margin = Cm(0.8)

        header_table = doc.add_table(rows=1, cols=3)
        header_table.alignment = WD_TABLE_ALIGNMENT.CENTER
        header_table.autofit = False
        tblPr_h = header_table._tbl.tblPr
        tblPr_h.append(OxmlElement("w:bidiVisual"))
        tblLayout_h = OxmlElement("w:tblLayout")
        tblLayout_h.set(qn("w:type"), "fixed")
        tblPr_h.append(tblLayout_h)

        cell_right = header_table.cell(0, 0)
        format_cell(
            cell_right,
            class_code,
            bold=True,
            font_size=9.5,
            text_bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.RIGHT,
            nowrap=True,
            pad_right=0,
        )
        cell_right.width = Cm(4.0)
        remove_all_borders(cell_right)

        cell_mid = header_table.cell(0, 1)
        title_parts = ["ورقة الغياب الأسبوعية"]
        if institution:
            title_parts.append(institution)
        if directorate:
            title_parts.append(directorate)
        if year:
            title_parts.append(year)
        format_cell(
            cell_mid,
            " - ".join(title_parts),
            bold=True,
            font_size=8.5,
            align=WD_ALIGN_PARAGRAPH.CENTER,
            nowrap=True,
        )
        cell_mid.width = Cm(16.1)
        remove_all_borders(cell_mid)

        cell_left = header_table.cell(0, 2)
        format_cell(
            cell_left,
            level,
            bold=True,
            font_size=9.5,
            text_bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.LEFT,
            nowrap=True,
            pad_left=0,
        )
        cell_left.width = Cm(8.0)
        remove_all_borders(cell_left)

        p = doc.add_paragraph()
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing_rule = WD_LINE_SPACING.EXACTLY
        p.paragraph_format.line_spacing = Pt(4.0)

        total_cols = (
            2
            + sum(1 + len(active_slots_per_day[d]) for d in active_days_ordered)
            + (len(active_days_ordered) - 1)
        )
        total_rows = len(students) + 5
        table = doc.add_table(rows=total_rows, cols=total_cols)
        table.alignment = WD_TABLE_ALIGNMENT.CENTER
        table.style = "Table Grid"
        table.autofit = False
        tblPr_m = table._tbl.tblPr
        tblPr_m.append(OxmlElement("w:bidiVisual"))
        tblLayout_m = OxmlElement("w:tblLayout")
        tblLayout_m.set(qn("w:type"), "fixed")
        tblPr_m.append(tblLayout_m)
        tblW_m = OxmlElement("w:tblW")
        tblW_m.set(qn("w:w"), str(int(15932.7)))
        tblW_m.set(qn("w:type"), "dxa")
        tblPr_m.append(tblW_m)

        cell_ret = table.cell(0, 0).merge(table.cell(1, 0))
        format_cell(
            cell_ret, "رت", bold=True, font_size=10.0, bg_color="E0E0E0", nowrap=True
        )
        cell_ret.width = Cm(0.4)

        cell_name = table.cell(0, 1).merge(table.cell(1, 1))
        format_cell(
            cell_name,
            "اسم التلميذ",
            bold=True,
            font_size=10.0,
            bg_color="E0E0E0",
            nowrap=True,
        )
        cell_name.width = Cm(name_width_cm)

        time_row = table.rows[1]
        trHeight = OxmlElement("w:trHeight")
        trHeight.set(qn("w:val"), "450")
        trHeight.set(qn("w:hRule"), "atLeast")
        time_row._tr.get_or_add_trPr().append(trHeight)

        col_idx = 2
        thick_border_cols = []
        slot_w_cm = Cm(0.456)
        day_num_w_cm = Cm(0.35)

        for i, day_ar in enumerate(active_days_ordered):
            num_slots = len(active_slots_per_day[day_ar])
            slots = active_slots_per_day[day_ar]
            day_title = day_title_map[day_ar]["full"]

            for r_h in (0, 1):
                c_seq = table.cell(r_h, col_idx)
                format_cell(c_seq, "", bg_color="FFFFFF")
                remove_all_borders(c_seq)
                c_seq.width = day_num_w_cm

            day_cell = table.cell(0, col_idx + 1)
            if num_slots > 1:
                day_cell.merge(table.cell(0, col_idx + num_slots))
            format_cell(
                day_cell,
                day_title,
                bold=True,
                font_size=9.0,
                bg_color="E0E0E0",
                nowrap=True,
            )

            for s_idx, (slot_key, slot_label) in enumerate(slots):
                h_cell = table.cell(1, col_idx + 1 + s_idx)
                format_cell(
                    h_cell,
                    slot_label,
                    bold=True,
                    font_size=8.0,
                    bg_color="F5F5F5",
                    nowrap=True,
                )
                set_cell_vertical_direction(h_cell, "btLr")
                h_cell.width = slot_w_cm
                if (
                    "_M" in slot_key
                    and (s_idx + 1) < len(slots)
                    and "_S" in slots[s_idx + 1][0]
                ):
                    thick_border_cols.append(col_idx + 1 + s_idx + 1)

            col_idx += 1 + num_slots
            if i < len(active_days_ordered) - 1:
                for r_h in (0, 1):
                    sp = table.cell(r_h, col_idx)
                    format_cell(sp, "", bg_color="FFFFFF")
                    remove_all_borders(sp)
                    sp.width = Cm(0.1)
                col_idx += 1

        student_counter = 1
        clear_gray_color = RGBColor(120, 120, 120)
        for idx, st_name in enumerate(students):
            r_row = table.rows[idx + 2]
            trH = OxmlElement("w:trHeight")
            trH.set(qn("w:val"), str(row_h_twips))
            trH.set(qn("w:hRule"), "exact")
            r_row._tr.get_or_add_trPr().append(trH)
            r_cells = r_row.cells
            is_suspended = bool(
                st_name and str(st_name).strip().lower() in suspended_set
            )
            susp_bg = "E5E7EB" if is_suspended else None
            if st_name:
                curr_num = str(student_counter)
                ret_display = f"{curr_num}*" if is_suspended else curr_num
                format_cell(
                    r_cells[0],
                    ret_display,
                    bold=True,
                    font_size=(
                        max(8.0, cell_font_sz - 1.0) if is_suspended else cell_font_sz
                    ),
                    bg_color=susp_bg,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    nowrap=True,
                )
                student_counter += 1
            else:
                curr_num = ""
                format_cell(
                    r_cells[0],
                    "",
                    font_size=cell_font_sz,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    nowrap=True,
                )

            format_cell(
                r_cells[1],
                st_name,
                bold=is_suspended,
                font_size=cell_font_sz,
                bg_color=susp_bg,
                align=WD_ALIGN_PARAGRAPH.RIGHT,
                nowrap=True,
                pad_right=80,
            )

            c_idx = 2
            for i, day_ar in enumerate(active_days_ordered):
                day_num_cell = r_cells[c_idx]
                format_cell(
                    day_num_cell,
                    curr_num if curr_num else "",
                    font_size=8.0,
                    font_color=clear_gray_color,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    nowrap=True,
                )
                day_num_cell.width = day_num_w_cm
                c_idx += 1
                for _ in active_slots_per_day[day_ar]:
                    slot_cell = r_cells[c_idx]
                    format_cell(slot_cell, "", font_size=9.0, nowrap=True)
                    slot_cell.width = slot_w_cm
                    c_idx += 1
                if i < len(active_days_ordered) - 1:
                    spacer_cell = r_cells[c_idx]
                    format_cell(spacer_cell, "", bg_color="FFFFFF")
                    remove_all_borders(spacer_cell)
                    spacer_cell.width = Cm(0.1)
                    c_idx += 1

        row_abs = table.rows[len(students) + 2].cells
        row_abs[0].merge(row_abs[1])
        format_cell(
            row_abs[0],
            "عدد المتغيبين",
            bold=True,
            font_size=10.0,
            bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.CENTER,
            nowrap=True,
        )
        c_idx = 2
        for i, day_ar in enumerate(active_days_ordered):
            format_cell(row_abs[c_idx], "", bg_color="FFFFFF")
            remove_all_borders(row_abs[c_idx])
            row_abs[c_idx].width = day_num_w_cm
            c_idx += 1
            for _ in active_slots_per_day[day_ar]:
                format_cell(row_abs[c_idx], "", font_size=9.0, nowrap=True)
                row_abs[c_idx].width = slot_w_cm
                c_idx += 1
            if i < len(active_days_ordered) - 1:
                format_cell(row_abs[c_idx], "", bg_color="FFFFFF")
                remove_all_borders(row_abs[c_idx])
                row_abs[c_idx].width = Cm(0.1)
                c_idx += 1

        sig_row_idx = len(students) + 3
        row_sig_obj = table.rows[sig_row_idx]
        trH_sig = OxmlElement("w:trHeight")
        trH_sig.set(qn("w:val"), "700")
        trH_sig.set(qn("w:hRule"), "atLeast")
        row_sig_obj._tr.get_or_add_trPr().append(trH_sig)

        row_sig = row_sig_obj.cells
        row_sig[0].merge(row_sig[1])
        format_cell(
            row_sig[0],
            "توقيعات الأساتذة",
            bold=True,
            font_size=10.0,
            bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.CENTER,
            nowrap=True,
        )
        c_idx = 2
        for i, day_ar in enumerate(active_days_ordered):
            format_cell(row_sig[c_idx], "", bg_color="FFFFFF")
            remove_all_borders(row_sig[c_idx])
            row_sig[c_idx].width = day_num_w_cm
            c_idx += 1
            for slot_key, _ in active_slots_per_day[day_ar]:
                format_cell(
                    row_sig[c_idx],
                    "",
                    font_size=8.0,
                    bold=True,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    nowrap=True,
                )
                row_sig[c_idx].width = slot_w_cm
                c_idx += 1
            if i < len(active_days_ordered) - 1:
                format_cell(row_sig[c_idx], "", bg_color="FFFFFF")
                remove_all_borders(row_sig[c_idx])
                row_sig[c_idx].width = Cm(0.1)
                c_idx += 1

        for r_idx in range(1, len(students) + 4):
            for c_sep in thick_border_cols:
                set_thick_left_border(table.rows[r_idx].cells[c_sep])

        row_admin = table.rows[len(students) + 4].cells
        row_admin[0].merge(row_admin[1])
        format_cell(
            row_admin[0],
            "يوجهون إلى الإدارة",
            bold=True,
            font_size=10.0,
            bg_color="E0E0E0",
            align=WD_ALIGN_PARAGRAPH.CENTER,
            nowrap=True,
        )
        remove_bottom_border(row_admin[0])
        c_idx = 2
        for i, day_ar in enumerate(active_days_ordered):
            format_cell(row_admin[c_idx], "", bg_color="FFFFFF")
            remove_all_borders(row_admin[c_idx])
            row_admin[c_idx].width = day_num_w_cm
            c_idx += 1
            slots = active_slots_per_day[day_ar]
            m_indices = [idx for idx, (k, l) in enumerate(slots) if "_M" in k]
            a_indices = [idx for idx, (k, l) in enumerate(slots) if "_S" in k]
            if m_indices:
                st_c = row_admin[c_idx + m_indices[0]]
                if len(m_indices) > 1:
                    st_c.merge(row_admin[c_idx + m_indices[-1]])
                format_cell(st_c, "")
                remove_bottom_border(st_c)
            if a_indices:
                st_c = row_admin[c_idx + a_indices[0]]
                if len(a_indices) > 1:
                    st_c.merge(row_admin[c_idx + a_indices[-1]])
                format_cell(st_c, "")
                remove_bottom_border(st_c)
                if m_indices:
                    set_thick_left_border(st_c)
            c_idx += len(slots)
            if i < len(active_days_ordered) - 1:
                format_cell(row_admin[c_idx], "", bg_color="FFFFFF")
                remove_all_borders(row_admin[c_idx])
                row_admin[c_idx].width = Cm(0.1)
                c_idx += 1

        if has_suspended_in_class:
            _append_weekly_legal_note(doc, total_students_count)

    docx_path = os.path.join(tempfile.gettempdir(), f"temp_grilles_{os.getpid()}.docx")
    doc.save(docx_path)
    convert_docx_to_pdf_safe(docx_path, output_pdf_path)
    if os.path.exists(docx_path):
        os.remove(docx_path)
    if action == "print":
        try:
            os.startfile(output_pdf_path, "print")
        except Exception:
            os.startfile(output_pdf_path)


def generate_weekly_pdf(
    start_date_str,
    selected_classes,
    output_pdf_path,
    action="generate",
    template_type="custom",
    students_data=None,
    timetable_data=None,
    excel_file="ListEleve_FINAL.xlsx",
    timetable_file="LUNDI_timetable - pc.csv",
    suspended_names=None,
):
    try:
        if template_type == "standard":
            generate_standard_weekly_pdf(
                start_date_str,
                selected_classes,
                output_pdf_path,
                action,
                students_data,
                timetable_data,
                excel_file,
                timetable_file,
                suspended_names=suspended_names,
            )
        else:
            generate_custom_weekly_pdf(
                start_date_str,
                selected_classes,
                output_pdf_path,
                action,
                students_data,
                timetable_data,
                excel_file,
                timetable_file,
                suspended_names=suspended_names,
            )
        sys.stdout.write("SUCCESS\n")
        sys.stdout.flush()
    except Exception as e:
        sys.stderr.write(f"ERROR: {e!s}\n")
        sys.stderr.flush()
        sys.exit(1)


def generate_admission_permit(data):
    try:
        if generate_admission_permit_pdf is None:
            raise RuntimeError("ملف admission_permit.py غير موجود بجانب المحرك.")
        generate_admission_permit_pdf(
            output_pdf_path=data.get("output_path", "أوراق_السماح_بالدخول.pdf"),
            school_name=data.get("school_name"),
            directorate=data.get("directorate"),
            academy=data.get("academy"),
            excel_file=data.get("excel_file", "ListEleve_FINAL.xlsx"),
        )
        sys.stdout.write("SUCCESS\n")
        sys.stdout.flush()
    except Exception as e:
        sys.stderr.write(f"ERROR: {e!s}\n")
        sys.stderr.flush()
        sys.exit(1)


def _img_to_base64_tag(img_path, style):
    if not img_path or not os.path.exists(img_path):
        return ""
    ext = os.path.splitext(img_path)[1].lower().lstrip(".")
    if ext == "jpg":
        ext = "jpeg"
    with open(img_path, "rb") as f:
        b64 = base64.b64encode(f.read()).decode("ascii")
    return f'<img src="data:image/{ext};base64,{b64}" style="{style}" />'


def _value_to_img_tag(val, style):
    val = val.strip()
    if val.startswith("data:image/"):
        return f'<img src="{val}" style="{style}" />'
    if os.path.exists(val):
        return _img_to_base64_tag(val, style)
    if len(val) > 100:
        ext = "jpeg" if val.startswith("/9j/") else "png"
        return f'<img src="data:image/{ext};base64,{val}" style="{style}" />'
    return ""


def _resolve_logo_from_prefs(logo_prefs, kind, style):
    """استخراج الشعار المرفوع من بوابة الإعدادات فقط (بدون شعارات افتراضية)"""
    if not logo_prefs or not isinstance(logo_prefs, dict):
        return ""
    min_keywords = ("min", "wizara", "men", "gov", "royaume", "maroc", "ministere")
    sch_keywords = ("school", "lycee", "etab", "inst", "moassasa", "logo2", "second")
    keywords = min_keywords if kind == "ministry" else sch_keywords

    for k, v in logo_prefs.items():
        if not v or not isinstance(v, str):
            continue
        k_low = k.lower()
        if any(w in k_low for w in keywords):
            tag = _value_to_img_tag(v, style)
            if tag:
                return tag

    if kind == "school":
        for k, v in logo_prefs.items():
            if not v or not isinstance(v, str):
                continue
            k_low = k.lower()
            if not any(w in k_low for w in min_keywords):
                tag = _value_to_img_tag(v, style)
                if tag:
                    return tag
    return ""


def build_header_html(
    school_name,
    directorate,
    academy,
    max_h="75px",
    right_pos="right top",
    left_pos="left top",
):
    """
    إرجاع (img_min, img_sch, only_ministry_uploaded):
    - لوغو الوزارة على اليمين، ولوغو المؤسسة على اليسار.
    - إذا لم يتم تنزيل أي لوغو في الإعدادات يكون مكانه فارغاً تماماً.
    - إذا تم تحميل لوغو الوزارة فقط ولم يُحمّل لوغو المؤسسة، يوضع في وسط الورقة.
    """
    style_min = f"max-height: {max_h}; width: auto; max-width: 100%; object-fit: contain; object-position: {right_pos};"
    style_sch = f"max-height: {max_h}; width: auto; max-width: 100%; object-fit: contain; object-position: {left_pos};"

    img_min = _resolve_logo_from_prefs(_CURRENT_LOGO_PREFS, "ministry", style_min)
    img_sch = _resolve_logo_from_prefs(_CURRENT_LOGO_PREFS, "school", style_sch)

    only_min = bool(img_min) and not bool(img_sch)
    if only_min:
        style_center = f"max-height: {max_h}; width: auto; max-width: 100%; object-fit: contain; object-position: center top;"
        img_min = _resolve_logo_from_prefs(
            _CURRENT_LOGO_PREFS, "ministry", style_center
        )

    return (img_min, img_sch, only_min)


def render_standard_header_table(
    school_name, directorate, academy, max_h, margin_bottom
):
    img_min, img_sch, only_min = build_header_html(
        school_name, directorate, academy, max_h=max_h
    )
    if not img_min and not img_sch:
        return ""
    if only_min:
        return f"""
 <table class="header-table" style="width: 100%; border-collapse: collapse; margin-bottom: {margin_bottom};">
 <tr>
 <td style="width: 100%; text-align: center;">{img_min}</td>
 </tr>
 </table>
 """
    return f"""
 <table class="header-table" style="width: 100%; border-collapse: collapse; margin-bottom: {margin_bottom};">
 <tr>
 <td style="width: 65%; text-align: right; vertical-align: middle;">{img_min}</td>
 <td style="width: 35%; text-align: left; vertical-align: middle;">{img_sch}</td>
 </tr>
 </table>
 """


def translate_subject(subj):
    subj_str = str(subj).strip().upper()
    mapping = {
        "HG": "الاجتماعيات",
        "PC": "الفيزياء والكيمياء",
        "EPS": "التربية البدنية",
        "FR": "اللغة الفرنسية",
        "ANG": "اللغة الإنجليزية",
        "MTH": "الرياضيات",
        "SVT": "علوم الحياة والأرض",
        "INFO": "المعلوميات",
        "AR": "اللغة العربية",
        "عربية": "اللغة العربية",
        "فلسفة": "الفلسفة",
        "ت إسلامية": "التربية الإسلامية",
    }
    for key, val in mapping.items():
        if key == subj_str or key in subj_str:
            return val
    return subj_str


def _hour_to_minutes(day_str, hour_str):
    d = str(day_str).upper()
    h = str(hour_str).upper().strip()
    is_morning = not ("_S" in d or "SOIR" in d or "مساء" in d)
    is_friday = "VENDREDI" in d or "الجمعة" in d
    if is_morning:
        time_map = {
            "H1": (480, 540),
            "H2": (540, 600),
            "H3": (600, 660),
            "H4": (660, 720),
            "H5": (720, 780),
        }
    elif is_friday:
        time_map = {
            "H1": (900, 960),
            "H2": (960, 1020),
            "H3": (1020, 1080),
            "H4": (1080, 1140),
        }
    else:
        time_map = {
            "H1": (840, 900),
            "H2": (900, 960),
            "H3": (960, 1020),
            "H4": (1020, 1080),
            "H5": (1080, 1140),
        }
    return time_map.get(h)


def _format_minutes_range(start_m, end_m):
    return f"{start_m // 60:02d}h{start_m % 60:02d}-{end_m // 60:02d}h{end_m % 60:02d}"


def get_teachers_for_class_and_date(timetable_rows, class_name, date_str):
    """استخراج قائمة أساتذة قسم معين الذين يدرّسون في اليوم الموافق لتاريخ التحرير"""
    if not timetable_rows or not class_name or not date_str:
        return []
    try:
        clean_d = str(date_str).strip().replace("-", "/")
        dt = None
        for fmt in ("%d/%m/%Y", "%Y/%m/%d"):
            try:
                dt = datetime.strptime(clean_d[:10], fmt)
                break
            except Exception:
                continue
        if dt is None:
            return []
        days_fr = [
            "LUNDI",
            "MARDI",
            "MERCREDI",
            "JEUDI",
            "VENDREDI",
            "SAMEDI",
            "DIMANCHE",
        ]
        selected_day = days_fr[dt.weekday()]
    except Exception:
        return []

    c_target = class_name.strip().upper()
    teachers = []
    for r in timetable_rows:
        r_cls = (
            str(r.get("Students Sets", r.get("class", r.get("القسم", ""))))
            .strip()
            .upper()
        )
        r_day = str(r.get("Day", r.get("day", r.get("اليوم", "")))).strip().upper()
        r_teach = str(r.get("Teachers", r.get("teacher", r.get("الأستاذ", "")))).strip()
        if (
            r_cls == c_target
            and selected_day in r_day
            and r_teach
            and r_teach.lower() not in ("nan", "none", "-")
        ):
            if r_teach not in teachers:
                teachers.append(r_teach)
    return teachers


def lookup_timetable_session(timetable_rows, class_name, teacher_name, date_str):
    if not timetable_rows or not teacher_name:
        return ("", "")
    now_dt = datetime.now()
    now_mins = now_dt.hour * 60 + now_dt.minute
    try:
        clean_d = str(date_str).strip().replace("-", "/")
        dt = None
        for fmt in ("%d/%m/%Y", "%Y/%m/%d"):
            try:
                dt = datetime.strptime(clean_d[:10], fmt)
                break
            except Exception:
                continue
        days_fr = [
            "LUNDI",
            "MARDI",
            "MERCREDI",
            "JEUDI",
            "VENDREDI",
            "SAMEDI",
            "DIMANCHE",
        ]
        selected_day = days_fr[dt.weekday()] if dt else ""
    except Exception:
        selected_day = ""

    c_target = (class_name or "").strip().upper()
    t_target = teacher_name.strip().lower()
    fallback_subj = ""
    day_period_slots = {}

    for r in timetable_rows:
        r_cls = (
            str(r.get("Students Sets", r.get("class", r.get("القسم", ""))))
            .strip()
            .upper()
        )
        r_teach = (
            str(r.get("Teachers", r.get("teacher", r.get("الأستاذ", ""))))
            .strip()
            .lower()
        )
        r_day = str(r.get("Day", r.get("day", r.get("اليوم", "")))).strip().upper()
        r_hour = str(r.get("Hour", r.get("hour", r.get("التوقيت", "")))).strip().upper()
        r_subj = translate_subject(
            r.get("Subject", r.get("subject", r.get("المادة", "")))
        )

        if not r_teach or (t_target != r_teach and t_target not in r_teach):
            continue
        if not fallback_subj and r_subj:
            fallback_subj = r_subj
        if c_target and r_cls != c_target:
            continue
        if r_subj:
            fallback_subj = r_subj
        if selected_day and selected_day not in r_day:
            continue
        rng = _hour_to_minutes(r_day, r_hour)
        if not rng:
            continue
        day_period_slots.setdefault(r_day, []).append((rng[0], rng[1], r_subj))

    blocks = []
    for r_day, slots in day_period_slots.items():
        slots.sort(key=lambda x: x[0])
        for s_m, e_m, subj in slots:
            if blocks and blocks[-1][0] == r_day and blocks[-1][2] == s_m:
                blocks[-1] = (r_day, blocks[-1][1], e_m, blocks[-1][3] or subj)
            else:
                blocks.append((r_day, s_m, e_m, subj))

    if not blocks:
        return (fallback_subj, "")

    for r_day, s_m, e_m, subj in blocks:
        if s_m - 15 <= now_mins <= e_m + 15:
            return (subj or fallback_subj, _format_minutes_range(s_m, e_m))

    is_now_morning = now_dt.hour < 13
    same_half = [b for b in blocks if ("_S" not in b[0]) == is_now_morning]
    candidates = same_half if same_half else blocks
    best = min(
        candidates, key=lambda b: min(abs(now_mins - b[1]), abs(now_mins - b[2]))
    )
    return (best[3] or fallback_subj, _format_minutes_range(best[1], best[2]))


def detect_is_female(gender_str, full_name):
    g = str(gender_str).strip().upper()
    if g in ("F", "FEMALE", "FEMININ", "FÉMININ", "أنثى", "انثى", "إناث", "اناث", "ف"):
        return True
    if g in ("M", "MALE", "MASCULIN", "ذكر", "ذكور", "ذ"):
        return False
    if "بنت" in str(full_name):
        return True
    parts = str(full_name).strip().split()
    return any(p in FEMALE_NAMES for p in parts)


def extract_all_phones(st, t_info):
    """استخراج ودمج جميع أرقام الهواتف المتوفرة في ملف التلاميذ وملف الأولياء"""
    seen = []
    phone_keys = (
        "all_phones",
        "phone",
        "tel",
        "tel1",
        "tel2",
        "telephone",
        "gsm",
        "mobile",
        "phone_pere",
        "phone_mere",
        "father_phone",
        "mother_phone",
        "tuteur_phone",
        "parent_phone",
        "tel_pere",
        "tel_mere",
        "رقم الهاتف",
        "هاتف الولي",
        "هاتف الأب",
        "هاتف الأم",
    )
    for source in (st, t_info):
        if not isinstance(source, dict):
            continue
        for k, v in source.items():
            k_low = str(k).lower()
            if k_low in phone_keys or any(
                w in k_low for w in ("phone", "tel", "gsm", "هاتف")
            ):
                raw = str(v or "").strip()
                if not raw or raw in ("غير متوفر", "nan", "None", "-"):
                    continue
                cleaned_no_space = re.sub(r"[\s\-\.]", "", raw)
                matches = re.findall(r"(?:\+212|0)[567]\d{8}", cleaned_no_space)
                if matches:
                    for m in matches:
                        if m not in seen:
                            seen.append(m)
                else:
                    for part in re.split(r"[/,;،|]+", raw):
                        p = part.strip()
                        if p and p not in ("غير متوفر", "nan") and p not in seen:
                            seen.append(p)
    return " / ".join(seen)


def _pick_first_valid(st, t_info, keys):
    for source in (st, t_info):
        if not isinstance(source, dict):
            continue
        for k in keys:
            val = str(source.get(k) or "").strip()
            if val and val not in ("غير متوفر", "nan", "None", "-"):
                return val
    return ""


def enrich_student(st, tuteurs_map):
    massar = (
        str(st.get("code") or st.get("massar") or st.get("MASSAR") or "")
        .strip()
        .upper()
    )
    name = str(st.get("full_name") or st.get("name") or "").strip()
    if not name:
        last = str(st.get("val_nasab") or st.get("nasab") or "").strip()
        first = str(st.get("val_ism") or st.get("ism") or "").strip()
        name = f"{last} {first}".strip()

    cls = str(st.get("class") or st.get("classe") or "").strip()
    level = str(st.get("level") or st.get("niveau") or "").strip()
    if not level or level.upper() == cls.upper():
        level = get_level_from_code(cls)

    gender = str(st.get("gender") or st.get("sexe") or "").strip()
    is_female = detect_is_female(gender, name)

    dob = str(
        st.get("birth_date") or st.get("dob") or st.get("date_naissance") or ""
    ).strip()
    if dob:
        try:
            num_dob = float(dob.replace(",", "."))
            if 15000 <= num_dob <= 65000:
                dt_dob = datetime(1899, 12, 30) + timedelta(days=round(num_dob))
                dob = dt_dob.strftime("%d/%m/%Y")
        except Exception:
            pass
        dob = re.split(r"[T\s]+", dob)[0].strip()
        m_ymd = re.match(r"^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$", dob)
        m_dmy = re.match(r"^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$", dob)
        if m_ymd:
            dob = (
                f"{int(m_ymd.group(3)):02d}/{int(m_ymd.group(2)):02d}/{m_ymd.group(1)}"
            )
        elif m_dmy:
            dob = (
                f"{int(m_dmy.group(1)):02d}/{int(m_dmy.group(2)):02d}/{m_dmy.group(3)}"
            )

    t_info = tuteurs_map.get(massar, {})
    parent_name = _pick_first_valid(
        st, t_info, ("parent_name", "tuteur_name", "nom_tuteur", "اسم الولي")
    )
    cin = _pick_first_valid(
        st,
        t_info,
        ("cin", "tuteur_cin", "cin_tuteur", "ر.ب.و", "ر.ب.ت.و", "رقم البطاقة"),
    )
    address = _pick_first_valid(
        st, t_info, ("address", "adresse", "tuteur_address", "عنوان السكن", "العنوان")
    )
    phone = extract_all_phones(st, t_info)

    student_code = (
        _pick_first_valid(
            st,
            t_info,
            ("massar_pass_eleve", "student_code", "code_eleve", "pass_eleve"),
        )
        or "غير متوفر"
    )
    tuteur_code = (
        _pick_first_valid(
            st,
            t_info,
            (
                "massar_pass_tuteur",
                "tuteur_code",
                "code_tuteur",
                "secret_code",
                "pass_tuteur",
            ),
        )
        or "غير متوفر"
    )

    return {
        "massar": massar,
        "name": name,
        "class": cls,
        "level": level,
        "gender": "أنثى" if is_female else "ذكر",
        "is_female": is_female,
        "dob": dob,
        "parent_name": parent_name,
        "cin": cin,
        "address": address,
        "phone": phone,
        "student_code": student_code,
        "tuteur_code": tuteur_code,
    }


def render_disciplinary_report_html(
    students,
    teacher,
    date_str,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    timetable_rows,
    is_blank,
):
    style_min = "height: 78px; width: auto; max-width: 100%; object-fit: contain; object-position: right center;"
    style_sch = "height: 78px; width: auto; max-width: 100%; object-fit: contain; object-position: left center;"
    img_min = _resolve_logo_from_prefs(_CURRENT_LOGO_PREFS, "ministry", style_min)
    img_sch = _resolve_logo_from_prefs(_CURRENT_LOGO_PREFS, "school", style_sch)

    current_time_str = datetime.now().strftime("%Hh%M")
    items = [None] if (is_blank or not students) else students
    pages_html = ""

    def _build_slip(st):
        if is_blank or st is None:
            name, class_name, apogee, student_phone = ("", "", "", "")
            student_title, sign_word = ("التلميذ(ة)", "وتوقيعه(ا)")
            subj_blank, _ = lookup_timetable_session(
                timetable_rows, "", teacher, date_str
            )
            t_display, subj_display, slot_display, d_display, time_part = (
                teacher,
                subj_blank,
                "",
                "",
                "",
            )
        else:
            name = st["name"]
            class_name = st["class"]
            apogee = st["massar"]
            student_phone = st["phone"]
            student_title = "التلميذة" if st["is_female"] else "التلميذ"
            sign_word = "وتوقيعها" if st["is_female"] else "وتوقيعه"
            t_display = teacher
            subj_display, slot_display = lookup_timetable_session(
                timetable_rows, class_name, teacher, date_str
            )
            d_display = date_str
            time_part = f"على الساعة {current_time_str}"

        if not img_min and not img_sch:
            top_header = (
                f'\n <div style="width: 100%; text-align: center; margin-bottom: 4px;">\n'
                f' <div style="font-size: 16.5pt; font-weight: bold; text-decoration: underline; line-height: 1.15;">تقرير سلوكي</div>\n'
                f' <div style="font-size: 9.5pt; font-weight: bold; margin-top: 2px;">الموسم الدراسي : <span dir="ltr">{school_year}</span></div>\n'
                f" </div>\n "
            )
        elif img_min and not img_sch:
            style_center_disc = "height: 70px; width: auto; max-width: 100%; object-fit: contain; object-position: center center;"
            img_min_center = _resolve_logo_from_prefs(
                _CURRENT_LOGO_PREFS, "ministry", style_center_disc
            )
            top_header = (
                f'\n <div style="width: 100%; text-align: center; margin-bottom: 4px;">\n'
                f' <div style="margin-bottom: 2px;">{img_min_center}</div>\n'
                f' <div style="font-size: 15.5pt; font-weight: bold; text-decoration: underline; line-height: 1.15;">تقرير سلوكي</div>\n'
                f' <div style="font-size: 9pt; font-weight: bold; margin-top: 2px;">الموسم الدراسي : <span dir="ltr">{school_year}</span></div>\n'
                f" </div>\n "
            )
        else:
            top_header = (
                f'\n <table style="width: 100%; border-collapse: collapse; table-layout: fixed; margin-bottom: 4px;">\n'
                f" <tr>\n"
                f' <td style="width: 37%; text-align: right; vertical-align: middle; padding: 0;">{img_min}</td>\n'
                f' <td style="width: 29%; text-align: center; vertical-align: middle; padding: 0 2px;">\n'
                f' <div style="font-size: 15.5pt; font-weight: bold; text-decoration: underline; line-height: 1.15; white-space: nowrap;">تقرير سلوكي</div>\n'
                f' <div style="font-size: 9pt; font-weight: bold; margin-top: 3px; white-space: nowrap;">الموسم الدراسي : <span dir="ltr">{school_year}</span></div>\n'
                f" </td>\n"
                f' <td style="width: 34%; text-align: left; vertical-align: middle; padding: 0;">{img_sch}</td>\n'
                f" </tr>\n"
                f" </table>\n "
            )

        dots_html = "".join('<div class="dots-line"></div>' for _ in range(11))
        return (
            f'\n <div class="slip">\n {top_header}\n\n'
            f' <table style="width: 100%; margin-bottom: 2px; font-weight: bold; font-size: 10.5pt;">\n'
            f" <tr>\n"
            f' <td style="width: 35%;">الأستاذ(ة): {t_display}</td>\n'
            f' <td style="width: 32%;">المادة: {subj_display}</td>\n'
            f' <td style="width: 33%; text-align: left; white-space: nowrap;">الحصة : <span style="display: inline-block; width: 110px; text-align: center;">{slot_display}</span></td>\n'
            f" </tr>\n"
            f" </table>\n"
            f' <div style="font-weight: bold; margin-bottom: 2px;">إلى السيد(ة) الحارس العام للخارجية :<br>أحيطكم علما أن {student_title} :</div>\n\n'
            f' <table class="info-table">\n'
            f" <tr>\n"
            f' <td style="width: 42%; font-size: 11pt;">{name}</td>\n'
            f' <td style="width: 24%;">القسم: {class_name}</td>\n'
            f' <td style="width: 34%;">رقم المسار: <span dir="ltr">{apogee}</span></td>\n'
            f" </tr>\n"
            f" </table>\n\n"
            f' <div style="font-weight: bold; margin-bottom: 2px;">يرجى وضع علامة (✓) على السلوك المعني:</div>\n'
            f' <table class="beh-table">\n'
            f" <tr><td>☐ ارتكاب سلوك عدواني أو ممارسة العنف أو التلفظ بالسب.</td><td>☐ السخرية أو الاستهزاء داخل القسم.</td></tr>\n"
            f" <tr><td>☐ إتلاف أو تخريب ممتلكات المؤسسة أو تجهيزات القسم.</td><td>☐ ارتداء لباس يخالف النظام الداخلي للمؤسسة.</td></tr>\n"
            f" <tr><td>☐ غياب دائم / تأخرات متكررة.</td><td>☐ النوم أثناء الحصة رغم التنبيه.</td></tr>\n"
            f" <tr><td>☐ مغادرة المقعد دون إذن أو رفض تغيير مكان الجلوس.</td><td>☐ تناول الطعام أو مضغ العلكة أثناء الحصة.</td></tr>\n"
            f" <tr><td>☐ رفض الامتثال لتعليمات الأستاذ أو إنجاز الواجبات.</td><td>☐ رمي الأوراق أو الأشياء داخل القسم.</td></tr>\n"
            f" <tr><td>☐ التحدث أو إحداث الفوضى بما يعرقل السير العادي.</td><td>☐ عدم إحضار الأدوات والإهمال المتكرر.</td></tr>\n"
            f" <tr><td>☐ استعمال الهاتف المحمول أو أي جهاز إلكتروني.</td><td>☐ نقطة متدنية في المادة.</td></tr>\n"
            f" </table>\n\n"
            f' <div class="dots-area">\n'
            f" <b>أخرى (تفاصيل إضافية):</b>\n"
            f' <div class="dots-container">\n {dots_html}\n </div>\n'
            f" </div>\n\n"
            f' <div style="font-weight: bold; margin-top: 4px;">الإجراء المقترح:</div>\n'
            f' <table style="width: 100%; border-collapse: collapse; font-size: 8.8pt; font-weight: bold; margin-bottom: 2px;">\n'
            f" <tr>\n"
            f' <td style="width: 30%; text-align: right; white-space: nowrap;">☐ توجيه إنذار شفهي.</td>\n'
            f' <td style="width: 33%; text-align: right; white-space: nowrap;">☐ تحرير التزام {sign_word}.</td>\n'
            f' <td style="width: 37%; text-align: right;">☐ استدعاء ولي الأمر <span dir="ltr" style="font-size: 8.2pt;">{student_phone}</span></td>\n'
            f" </tr>\n"
            f" </table>\n"
            f' <div style="font-size: 9.5pt; font-weight: bold; line-height: 1.4;">\n'
            f" ☐ الإحالة على المجلس التأديبي لاتخاذ القرار المناسب.<br>\n"
            f' ☐ أخرى: <span style="border-bottom: 1.5px dotted #555; display: inline-block; width: 85%; height: 14px;"></span>\n'
            f" </div>\n\n"
            f' <table style="width: 100%; margin-top: 6px; margin-bottom: 2.0cm; font-weight: bold; text-align: center;">\n'
            f" <tr>\n"
            f' <td style="text-align: right; width: 65%;">\n'
            f" حرر في {city_name} بتاريخ : {d_display} {time_part}\n"
            f' <div style="height: 16px;"></div>\n'
            f" ختم وتوقيع الحارس العام\n"
            f" </td>\n"
            f' <td style="text-align: left; width: 35%; vertical-align: bottom;">توقيع الأستاذ(ة)</td>\n'
            f" </tr>\n"
            f" </table>\n </div>\n "
        )

    for i in range(0, len(items), 2):
        right_slip = _build_slip(items[i])
        # عند اختيار تلميذ واحد فقط، يُطبع النصف الأيسر كنموذج فارغ جاهز للأستاذ بدلاً من تركه فارغاً
        if (i + 1) < len(items):
            left_slip = _build_slip(items[i + 1])
        else:
            left_slip = _build_slip(None)
        pages_html += (
            f'\n <div class="page-wrap">\n {right_slip}\n {left_slip}\n </div>\n '
        )

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 landscape; margin: 2mm 5mm; }\n"
        " body { font-family: 'Times New Roman', serif; font-size: 11pt; direction: rtl; margin: 0; padding: 0; }\n"
        " .page-wrap { width: 100%; height: 204mm; display: flex; justify-content: space-between; page-break-after: always; }\n"
        " .page-wrap:last-child { page-break-after: auto; }\n"
        " .slip { width: 48.5%; display: flex; flex-direction: column; height: 100%; box-sizing: border-box; }\n"
        " .info-table { width: 100%; border-collapse: collapse; margin-bottom: 2px; font-weight: bold; font-size: 10.5pt; }\n"
        " .info-table td { border: 1.5px solid #000; padding: 2px 3px; }\n"
        " .beh-table { width: 100%; border-collapse: collapse; font-size: 9pt; table-layout: fixed; margin-bottom: 2px; border: 1.5px solid #000; }\n"
        " .beh-table td { border: 1px solid #555; padding: 2px 3px; width: 50%; }\n"
        " .dots-area { flex-grow: 1; display: flex; flex-direction: column; margin-top: 1px; margin-bottom: 2px; }\n"
        " .dots-container { flex-grow: 1; display: flex; flex-direction: column; justify-content: space-evenly; margin-top: 2px; }\n"
        " .dots-line { border-bottom: 1.5px dotted #555; height: 11px; width: 100%; }\n"
        " </style></head><body>"
        f"{pages_html}"
        "</body></html>"
    )


def render_collective_report_html(
    students,
    class_name,
    teacher,
    date_str,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    timetable_rows,
    is_blank,
):
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="65px", margin_bottom="2px"
    )
    current_time_str = datetime.now().strftime("%Hh%M")
    effective_class = class_name or (students[0]["class"] if students else "")
    t_display = teacher if teacher else "............................"
    c_display = effective_class if effective_class else "................"
    subj, slot_time = lookup_timetable_session(
        timetable_rows, effective_class, teacher, date_str
    )
    subj_display = subj if subj else "................"
    slot_display = slot_time if slot_time else "................"

    n = 0 if is_blank else len(students)

    if is_blank or n == 0:
        rows_count = 12
        row_h = 20
        f_size = "9.5pt"
        use_two_cols = True
        list_items = [("", "") for _ in range(24)]
    elif n <= 12:
        rows_count = n
        row_h = max(18, min(28, int(290 / rows_count)))
        f_size = "10pt"
        use_two_cols = False
        list_items = [(st["name"], st["phone"]) for st in students]
    else:
        rows_count = math.ceil(n / 2)
        row_h = max(13, min(21, int(300 / rows_count)))
        f_size = "8.2pt" if n > 44 else "9.2pt"
        use_two_cols = True
        list_items = [(st["name"], st["phone"]) for st in students]
        if len(list_items) < rows_count * 2:
            list_items.append(("", ""))

    rows_html = ""
    if not use_two_cols:
        table_head = (
            "\n <tr>\n"
            ' <th style="width: 6%;">ر.ت</th>\n'
            ' <th style="width: 42%;">الاسم الكامل للتلميذ(ة)</th>\n'
            ' <th style="width: 13%;">رمز المخالفة</th>\n'
            ' <th style="width: 13%;">إجراء ولي الأمر</th>\n'
            ' <th style="width: 26%;">رقم هاتف الولي</th>\n'
            " </tr>\n "
        )
        for i in range(rows_count):
            nm, ph = list_items[i]
            rows_html += (
                f'\n <tr style="height: {row_h}px;">\n'
                f' <td style="font-weight: bold;">{i + 1}</td>\n'
                f' <td style="text-align: right; padding-right: 6px; font-weight: bold;">{nm}</td>\n'
                f" <td></td><td></td>\n"
                f' <td dir="ltr" style="font-size: 8.5pt;">{ph}</td>\n'
                f" </tr>\n "
            )
    else:
        table_head = (
            "\n <tr>\n"
            ' <th style="width: 3%;">ر.ت</th>\n'
            ' <th style="width: 24%;">الاسم الكامل للتلميذ(ة)</th>\n'
            ' <th style="width: 5%;">المخالفة</th>\n'
            ' <th style="width: 4%;">الولي</th>\n'
            ' <th style="width: 12%;">رقم الهاتف</th>\n'
            ' <th style="width: 2%; border: none; background: transparent;"></th>\n'
            ' <th style="width: 3%;">ر.ت</th>\n'
            ' <th style="width: 24%;">الاسم الكامل للتلميذ(ة)</th>\n'
            ' <th style="width: 5%;">المخالفة</th>\n'
            ' <th style="width: 4%;">الولي</th>\n'
            ' <th style="width: 12%;">رقم الهاتف</th>\n'
            " </tr>\n "
        )
        for i in range(rows_count):
            idx1 = i + 1
            nm1, ph1 = list_items[i]
            idx2 = i + 1 + rows_count
            nm2, ph2 = list_items[i + rows_count]
            show_idx1 = idx1 if (is_blank or nm1) else "&nbsp;"
            show_idx2 = idx2 if (is_blank or nm2) else "&nbsp;"
            rows_html += (
                f'\n <tr style="height: {row_h}px;">\n'
                f' <td style="font-weight: bold;">{show_idx1}</td>\n'
                f' <td style="text-align: right; padding-right: 4px; font-weight: bold;">{nm1}</td>\n'
                f" <td></td><td></td>\n"
                f' <td style="font-size: 7.5pt;" dir="ltr">{ph1}</td>\n'
                f' <td style="border: none; background: transparent;"></td>\n'
                f' <td style="font-weight: bold;">{show_idx2}</td>\n'
                f' <td style="text-align: right; padding-right: 4px; font-weight: bold;">{nm2}</td>\n'
                f" <td></td><td></td>\n"
                f' <td style="font-size: 7.5pt;" dir="ltr">{ph2}</td>\n'
                f" </tr>\n "
            )

    dots_count = 3 if n > 40 else 6
    dots_html = "".join(
        '<div style="border-bottom: 1px dotted #000; height: 10px;"></div>'
        for _ in range(dots_count)
    )
    count_label = "......" if is_blank else n

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 portrait; margin: 3mm 6mm 6mm 6mm; }\n"
        " body { font-family: 'Times New Roman', serif; font-size: 10.2pt; direction: rtl; margin: 0; padding: 0; line-height: 1.15; }\n"
        " .title-box { text-align: center; font-size: 12pt; font-weight: bold; background-color: #f2f2f2; border: 1.3px solid #000; padding: 2px; margin-bottom: 2px; }\n"
        " .legal-text { font-size: 9.8pt; text-align: justify; margin-bottom: 2px; line-height: 1.15; }\n"
        " .info-table { width: 100%; border-collapse: collapse; margin-bottom: 2px; font-weight: bold; font-size: 10pt; }\n"
        " .info-table td { border: 1.2px solid #000; padding: 2px 4px; }\n"
        " .section-title { font-weight: bold; font-size: 10pt; margin-top: 2px; margin-bottom: 1px; text-decoration: underline; }\n"
        " .violations-table { width: 100%; border-collapse: collapse; font-size: 9pt; margin-bottom: 2px; }\n"
        " .violations-table td { border: 1px solid #444; padding: 1.5px 3px; width: 50%; }\n"
        " .actions-table { width: 100%; border-collapse: collapse; font-size: 9pt; margin-bottom: 2px; }\n"
        " .actions-table td { padding: 1.5px 3px; width: 25%; }\n"
        f" .students-table {{ width: 100%; border-collapse: collapse; font-size: {f_size}; margin-top: 2px; margin-bottom: 2px; }}\n"
        " .students-table th, .students-table td { border: 1px solid #000; padding: 0 2px; text-align: center; vertical-align: middle; }\n"
        " .students-table th { background-color: #e6e6e6; font-weight: bold; height: 20px; }\n"
        " .signatures-table { width: 100%; border-collapse: collapse; margin-top: 6px; margin-bottom: 2.2cm; font-weight: bold; font-size: 9.8pt; text-align: center; }\n"
        " .signatures-table td { width: 50%; vertical-align: top; }\n"
        " .absolute-footer { position: fixed; bottom: 0; left: 0; right: 0; width: 100%; background-color: #fff; }\n"
        " </style></head><body>\n "
        f"{header_html}"
        f'\n <div style="text-align: center; font-size: 10pt; font-weight: bold; margin-bottom: 2px;">الموسم الدراسي: <span dir="ltr">{school_year}</span></div>\n'
        ' <div class="title-box">تقرير تربوي جماعي حول عدم الالتزام بالأدوات والواجبات الدراسية</div>\n'
        ' <div class="legal-text">بناءً على مقتضيات النظام الداخلي للمؤسسات التعليمية، وخاصة البنود المتعلقة بواجب المواظبة واحترام القواعد التنظيمية والأدوات واللوازم المدرسية، واستناداً إلى المذكرات التنظيمية الصادرة عن وزارة التربية الوطنية والرامية إلى ترسيخ الانضباط داخل الفضاء المدرسي وضمان السير العادي للتعلمات.</div>\n'
        ' <table class="info-table"><tr>\n'
        f' <td style="width: 32%;">الأستاذ(ة): {t_display}</td>\n'
        f' <td style="width: 25%;">المادة: {subj_display}</td>\n'
        f' <td style="width: 21%;">الحصة: {slot_display}</td>\n'
        f' <td style="width: 22%;">القسم: {c_display}</td>\n'
        " </tr></table>\n"
        ' <div class="legal-text">حرّر هذا التقرير قصد الإشارة إلى سلوك أو وضعية غير تربوية جماعية ملاحظة لدى مجموعة من التلاميذ (ات) خلال الحصص الدراسية، كما هو مبين في اللائحة المرفقة أدناه.</div>\n'
        ' <div class="section-title">موضوع التقرير (المخالفات المرصودة):</div>\n'
        ' <table class="violations-table">\n'
        " <tr><td>☐ (a) عدم إحضار دفتر الدروس.</td><td>☐ (b) عدم إحضار الأدوات أو الآلة الحاسبة العلمية.</td></tr>\n"
        " <tr><td>☐ (c) عدم كتابة الدروس أو كتابتها بشكل غير منظم.</td><td>☐ (d) الإهمال المتكرر داخل القسم.</td></tr>\n"
        " <tr><td>☐ (e) استعمال لون واحد فقط دون تنظيم.</td><td>☐ (f) السلوك غير اللائق / عدم الانضباط.</td></tr>\n"
        ' <tr><td colspan="2">☐ (g) أخرى: ......................................................................................................................................</td></tr>\n'
        " </table>\n"
        ' <div class="section-title">وقد تم توجيه التلاميذ والتلميذات في مناسبات سابقة عبر:</div>\n'
        ' <table class="actions-table"><tr><td>☐ تنبيه شفوي</td><td>☐ تنبيه كتابي</td><td>☐ ملاحظة داخل الدفتر</td><td>☐ استدعاء ولي الأمر</td></tr></table>\n'
        ' <div class="section-title">الإجراء المقترح:</div>\n'
        ' <table class="actions-table"><tr><td>☐ توجيه إنذار شفهي</td><td>☐ توبيخ كتابي</td><td>☐ استدعاء ولي الأمر</td><td>☐ أخرى: ...................................</td></tr></table>\n\n'
        f' <div class="section-title">اللائحة المرفقة بأسماء التلاميذ المعنيين ({count_label}):</div>\n'
        ' <table class="students-table">\n'
        f" <thead>{table_head}</thead>\n"
        f" <tbody>{rows_html}</tbody>\n"
        " </table>\n\n"
        ' <div style="font-size: 9.2pt; margin-top: 2px;">\n'
        " <b>رأي الحراسة العامة:</b>\n "
        f"{dots_html}"
        "\n </div>\n\n"
        ' <table class="signatures-table">\n'
        " <tr>\n"
        ' <td style="text-align: right;">ختم وتوقيع الحارس العام</td>\n'
        ' <td style="text-align: left;">توقيع الأستاذ(ة)</td>\n'
        " </tr>\n"
        " </table>\n\n"
        ' <div class="absolute-footer">\n'
        f' <div style="text-align: left; font-size: 9pt; font-weight: bold;">حرر في {city_name} بتاريخ : {date_str} على الساعة {current_time_str}</div>\n'
        ' <div style="text-align: center; font-size: 8pt; font-weight: bold; border-top: 1px solid #ccc; padding-top: 1px;">مع الحرص على عدم حرمان التلميذ(ة) من متابعة الحصة الدراسية (المرجع: المذكرة الوزارية 94)</div>\n'
        " </div>\n"
        " </body></html>"
    )


def render_student_list_sheet_html(
    students,
    custom_title,
    date_str,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    is_blank,
):
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="75px", margin_bottom="4px"
    )
    banner_title = custom_title if custom_title else "لائحة التلاميذ"
    n = 0 if is_blank else len(students)
    avail_px = 710

    if is_blank or n == 0:
        rows_count = 32
        row_h = int(avail_px / rows_count)
        f_size = "10pt"
        use_two_cols = False
        items = [{"class": "", "name": "", "phone": ""} for _ in range(rows_count)]
    elif n <= 36:
        rows_count = n
        row_h = max(18, min(32, int(avail_px / rows_count)))
        if n <= 20:
            f_size = "10.5pt"
        elif n <= 28:
            f_size = "9.5pt"
        else:
            f_size = "9pt"
        use_two_cols = False
        items = students
    else:
        rows_count = math.ceil(n / 2)
        row_h = max(14, min(22, int(avail_px / rows_count)))
        if rows_count <= 26:
            f_size = "8.5pt"
        elif rows_count <= 35:
            f_size = "7.8pt"
        else:
            f_size = "7.2pt"
        use_two_cols = True
        items = list(students)
        if len(items) < rows_count * 2:
            items.append({"class": "", "name": "", "phone": ""})

    rows_html = ""
    if not use_two_cols:
        thead_html = (
            "\n <tr>\n"
            ' <th style="width: 5%;">ر.ت</th>\n'
            ' <th style="width: 13%;">القسم</th>\n'
            ' <th style="width: 32%;">الاسم الكامل للتلميذ(ة)</th>\n'
            ' <th style="width: 26%;">رقم الهاتف</th>\n'
            ' <th style="width: 12%;">تم الاتصال</th>\n'
            ' <th style="width: 12%;">تم الرد</th>\n'
            " </tr>\n "
        )
        for i in range(rows_count):
            st = items[i]
            rows_html += (
                f'\n <tr style="height: {row_h}px;">\n'
                f' <td style="font-weight: bold;">{i + 1}</td>\n'
                f' <td dir="ltr" style="font-weight: bold;">{st["class"]}</td>\n'
                f' <td style="text-align: right; padding-right: 6px; font-weight: bold;">{st["name"]}</td>\n'
                f' <td dir="ltr" style="font-size: 9pt; font-weight: bold;">{st["phone"]}</td>\n'
                f" <td></td>\n"
                f" <td></td>\n"
                f" </tr>\n "
            )
    else:
        thead_html = (
            "\n <tr>\n"
            ' <th style="width: 3%;">ر.ت</th>\n'
            ' <th style="width: 7%;">القسم</th>\n'
            ' <th style="width: 18%;">الاسم الكامل</th>\n'
            ' <th style="width: 13%;">رقم الهاتف</th>\n'
            ' <th style="width: 4%;">اتصال</th>\n'
            ' <th style="width: 4%;">رد</th>\n'
            ' <th style="width: 2%; border: none; background: transparent;"></th>\n'
            ' <th style="width: 3%;">ر.ت</th>\n'
            ' <th style="width: 7%;">القسم</th>\n'
            ' <th style="width: 18%;">الاسم الكامل</th>\n'
            ' <th style="width: 13%;">رقم الهاتف</th>\n'
            ' <th style="width: 4%;">اتصال</th>\n'
            ' <th style="width: 4%;">رد</th>\n'
            " </tr>\n "
        )
        for i in range(rows_count):
            st1 = items[i]
            st2 = items[i + rows_count]
            idx1 = i + 1
            idx2 = (i + 1 + rows_count) if st2["name"] else "&nbsp;"
            rows_html += (
                f'\n <tr style="height: {row_h}px;">\n'
                f' <td style="font-weight: bold;">{idx1}</td>\n'
                f' <td dir="ltr" style="font-weight: bold;">{st1["class"]}</td>\n'
                f' <td style="text-align: right; padding-right: 3px; font-weight: bold;">{st1["name"]}</td>\n'
                f' <td dir="ltr" style="font-size: 7.2pt;">{st1["phone"]}</td>\n'
                f" <td></td>\n"
                f" <td></td>\n"
                f' <td style="border: none; background: transparent;"></td>\n'
                f' <td style="font-weight: bold;">{idx2}</td>\n'
                f' <td dir="ltr" style="font-weight: bold;">{st2["class"]}</td>\n'
                f' <td style="text-align: right; padding-right: 3px; font-weight: bold;">{st2["name"]}</td>\n'
                f' <td dir="ltr" style="font-size: 7.2pt;">{st2["phone"]}</td>\n'
                f" <td></td>\n"
                f" <td></td>\n"
                f" </tr>\n "
            )

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 portrait; margin: 4mm 7mm 2.2cm 7mm; }\n"
        " body { font-family: 'Times New Roman', serif; direction: rtl; margin: 0; padding: 0; color: #000; }\n"
        " .title-banner {\n"
        " text-align: center; font-size: 14.5pt; font-weight: bold; background-color: #e5e7eb;\n"
        " border: 1.5px solid #000; padding: 5px; margin-bottom: 6px;\n"
        " }\n"
        f" .list-table {{ width: 100%; border-collapse: collapse; font-size: {f_size}; }}\n"
        " .list-table th, .list-table td { border: 1px solid #000; padding: 0 2px; text-align: center; vertical-align: middle; }\n"
        " .list-table th { background-color: #d1d5db; font-weight: bold; height: 24px; }\n"
        " .footer-bar {\n"
        " position: fixed; bottom: 0; left: 0; right: 0; display: flex; justify-content: space-between;\n"
        " font-size: 10.5pt; font-weight: bold; padding-top: 4px;\n"
        " }\n"
        " </style></head><body>\n "
        f"{header_html}"
        f'\n <div class="title-banner">{banner_title}</div>\n'
        ' <table class="list-table">\n'
        f" <thead>{thead_html}</thead>\n"
        f" <tbody>{rows_html}</tbody>\n"
        " </table>\n"
        ' <div class="footer-bar">\n'
        f" <span>حرر ب{city_name} بتاريخ: {date_str}</span>\n"
        " <span>خاتم وتوقيع الحارس العام</span>\n"
        " </div>\n"
        " </body></html>"
    )


def render_medical_check_html(
    students,
    notice_date,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    is_blank,
):
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="125px", margin_bottom="8px"
    )
    equal_dots = "..................................."
    current_time_str = datetime.now().strftime("%Hh%M")
    items = [None] if (is_blank or not students) else students
    pages_html = ""

    for st in items:
        if is_blank or st is None:
            s_name = s_dob = s_level = s_class = s_massar = equal_dots
            student_word = "التلميذ(ة)"
        else:
            s_name = st["name"] or equal_dots
            s_dob = st["dob"] or equal_dots
            s_level = st["level"] or equal_dots
            s_class = st["class"] or equal_dots
            s_massar = st["massar"] or equal_dots
            student_word = "التلميذة" if st["is_female"] else "التلميذ"

        pages_html += (
            f'\n <div class="page-wrap">\n '
            f"{header_html}"
            f'\n <div class="title-banner">طلب إجراء فحص طبي</div>\n'
            f' <div class="to-line">إلى السيد(ة) : ...................................................</div>\n'
            f' <div class="peace-line">سلام تام بوجود مولانا الإمام،</div>\n'
            f' <div class="request-line">الرجاء أن تتفضلوا بفحص {student_word} :</div>\n'
            f' <div class="center-container">\n <table class="info-table">\n'
            f' <tr><td style="padding-left: 15px;">الاسم الكامل</td><td style="width: 15px;">:</td><td>{s_name}</td></tr>\n'
            f' <tr><td style="padding-left: 15px;">تاريخ الازدياد</td><td style="width: 15px;">:</td><td dir="ltr">{s_dob}</td></tr>\n'
            f' <tr><td style="padding-left: 15px;">الرقم الوطني</td><td style="width: 15px;">:</td><td dir="ltr">{s_massar}</td></tr>\n'
            f' <tr><td style="padding-left: 15px;">المستوى</td><td style="width: 15px;">:</td><td>{s_level}</td></tr>\n'
            f' <tr><td style="padding-left: 15px;">القسم</td><td style="width: 15px;">:</td><td dir="ltr">{s_class}</td></tr>\n'
            f' <tr><td style="padding-left: 15px;">السنة الدراسية</td><td style="width: 15px;">:</td><td dir="ltr">{school_year}</td></tr>\n'
            f" </table>\n </div>\n"
            f' <div class="thanks-line">مع جزيل الشكر والتقدير.</div>\n'
            f' <div class="sign-row-1">حرر ب{city_name} بتاريخ : {notice_date} على الساعة {current_time_str}</div>\n'
            f' <div class="sign-row-2">الخاتم والتوقيع</div>\n'
            f' <div class="hospital-box"><div class="hospital-title">إطار خاص بالمستشفى</div></div>\n'
            f" </div>\n "
        )

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 portrait; margin: 1.2cm; }\n"
        " body { font-family: 'Times New Roman', serif; direction: rtl; margin: 0; padding: 0; font-size: 13pt; color: #000; font-weight: bold; line-height: 1.5; }\n"
        " .page-wrap { page-break-after: always; }\n"
        " .page-wrap:last-child { page-break-after: auto; }\n"
        " .title-banner { text-align: center; font-size: 17pt; font-weight: bold; background-color: #d3d3d3; border: 1.5px solid #000; padding: 5px; margin-bottom: 12pt; letter-spacing: 1px; }\n"
        " .to-line { font-size: 13pt; margin-bottom: 6px; }\n"
        " .peace-line { font-size: 13pt; margin-bottom: 8px; }\n"
        " .request-line { font-size: 13pt; margin-bottom: 10px; }\n"
        " .center-container { width: 100%; text-align: center; margin-bottom: 12px; }\n"
        " .info-table { margin: 0 auto; border-collapse: collapse; font-size: 13pt; text-align: right; }\n"
        " .info-table td { padding: 2px 8px; }\n"
        " .thanks-line { font-size: 13pt; margin-bottom: 10px; margin-right: 40%; }\n"
        " .sign-row-1 { font-size: 13pt; margin-bottom: 8px; margin-right: 40%; }\n"
        " .sign-row-2 { font-size: 13pt; margin-bottom: 2.0cm; margin-right: 60%; }\n"
        " .hospital-box { width: 100%; height: 165px; border-left: 1.5px solid #000; border-right: 1.5px solid #000; border-top: 1.5px solid #000; padding: 8px; }\n"
        " .hospital-title { font-size: 12pt; }\n"
        " </style></head><body>"
        f"{pages_html}"
        "</body></html>"
    )


def render_dual_section_notice_html(
    action_type,
    students,
    notice_date,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    is_blank,
):
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="125px", margin_bottom="4px"
    )
    equal_dots = "..................................."
    current_time_str = datetime.now().strftime("%Hh%M")
    items = [None] if (is_blank or not students) else students
    pages_html = ""
    banner_title = (
        "إشعار بالغياب" if action_type == "absence_notice" else "إشعار بعدم الالتحاق"
    )

    for st in items:
        if st is None:
            s_name = s_class = s_massar = parent_val = cin_val = addr_val = (
                phone_val
            ) = equal_dots
            student_word = "التلميذ(ة)"
            if action_type == "absence_notice":
                body_text = "يؤسف إدارة المؤسسة إخباركم أن ابنكم/ابنتكم يتغيب كثيراً من دون الإدلاء بأي مبرر قانوني. وعليه، نلتمس منكم اصطحابه(ا) للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم حضوركم سيتم توقيفه(ا) وبدء إجراءات التشطيب عليه(ا) من اللوائح وفق المسطرة الإدارية الجاري بها العمل."
            else:
                body_text = f"يؤسف إدارة المؤسسة إخباركم أن ابنكم/ابنتكم لم يلتحق(ت) بالدراسة منذ بداية الموسم الحالي {school_year}. لذا، يتوجب عليكم اصطحابه(ا) للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم التحاقه(ا) خلال الأجل القانوني، فسيتم التشطيب عليه(ا) من اللوائح وفق المسطرة الإدارية الجاري بها العمل."
        else:
            s_name = st["name"] or equal_dots
            s_class = st["class"] or equal_dots
            s_massar = st["massar"] or equal_dots
            if is_blank:
                parent_val = cin_val = addr_val = phone_val = equal_dots
            else:
                parent_val = st["parent_name"] or equal_dots
                cin_val = st["cin"] or equal_dots
                addr_val = st["address"] or equal_dots
                phone_val = st["phone"] or equal_dots
            is_f = st["is_female"]
            student_word = "التلميذة" if is_f else "التلميذ"
            if action_type == "absence_notice":
                if is_f:
                    body_text = "يؤسف إدارة المؤسسة إخباركم أن ابنتكم تتغيب كثيراً من دون الإدلاء بأي مبرر قانوني. وعليه، نلتمس منكم اصطحابها للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم حضوركم سيتم توقيفها وبدء إجراءات التشطيب عليها من اللوائح وفق المسطرة الإدارية الجاري بها العمل."
                else:
                    body_text = "يؤسف إدارة المؤسسة إخباركم أن ابنكم يتغيب كثيراً من دون الإدلاء بأي مبرر قانوني. وعليه، نلتمس منكم اصطحابه للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم حضوركم سيتم توقيفه وبدء إجراءات التشطيب عليه من اللوائح وفق المسطرة الإدارية الجاري بها العمل."
            else:
                if is_f:
                    body_text = f"يؤسف إدارة المؤسسة إخباركم أن ابنتكم لم تلتحق بالدراسة منذ بداية الموسم الحالي {school_year}. لذا، يتوجب عليكم اصطحابها للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم التحاقها خلال الأجل القانوني، فسيتم التشطيب عليها من اللوائح وفق المسطرة الإدارية الجاري بها العمل."
                else:
                    body_text = f"يؤسف إدارة المؤسسة إخباركم أن ابنكم لم يلتحق بالدراسة منذ بداية الموسم الحالي {school_year}. لذا، يتوجب عليكم اصطحابه للمؤسسة في أقرب وقت، مصحوبين بهذا الإشعار، وفي حالة عدم التحاقه خلال الأجل القانوني، فسيتم التشطيب عليه من اللوائح وفق المسطرة الإدارية الجاري بها العمل."

        pages_html += "".join(
            [
                '\n <div class="page-wrap">\n ',
                f"{header_html}",
                '\n <div class="title-banner">',
                f"{banner_title}",
                '</div>\n <div class="from-director">من مدير ',
                f"{school_name}",
                '</div>\n <div class="to-parent-line">إلى السيد(ة) : ',
                f"{parent_val}",
                '</div>\n\n <table class="aligned-info-table">\n <tr><td style="padding-left: 10px;">ولي أمر ',
                f"{student_word}",
                '</td><td style="width: 15px; text-align: center;">:</td><td>',
                f"{s_name}",
                '</td></tr>\n <tr><td style="padding-left: 10px;">القسم</td><td style="width: 15px; text-align: center;">:</td><td dir="ltr">',
                f"{s_class}",
                '</td></tr>\n <tr><td style="padding-left: 10px;">رقم مسار</td><td style="width: 15px; text-align: center;">:</td><td dir="ltr">',
                f"{s_massar}",
                '</td></tr>\n </table>\n\n <div class="body-paragraph">',
                f"{body_text}",
                '</div>\n <div class="closing-line">وبه وجب الإخبار والسلام.</div>\n\n <div class="sign-section">\n <table><tr>\n <td style="width: 65%; text-align: right;">حرر ب',
                f"{city_name}",
                " بتاريخ: ",
                f"{notice_date}",
                " على الساعة ",
                f"{current_time_str}",
                '</td>\n <td style="width: 35%; text-align: left; padding-left: 10%;">ختم وتوقيع المدير :</td>\n </tr></table>\n </div>\n\n <div class="bottom-container">\n <div class="double-divider"></div>\n <div class="parent-declaration">أنا الموقع(ة) أسفله، ولي أمر ',
                f"{student_word}",
                " : ",
                f"{s_name}",
                '</div>\n <div class="parent-fields-wrapper">\n <div class="field-row">\n <div class="pos-right">اسم الولي : ',
                f"{parent_val}",
                '</div>\n <div class="pos-at-60">رقم ب.ت.و : <span dir="ltr">',
                f"{cin_val}",
                '</span></div>\n </div>\n <div class="field-row">\n <div class="pos-right">مقر السكن : ',
                f"{addr_val}",
                '</div>\n <div class="pos-at-60">رقم الهاتف : <span dir="ltr">',
                f"{phone_val}",
                '</span></div>\n </div>\n </div>\n <div class="pledge-text">أشهد أنني اطلعت على موضوع الإشعار أعلاه، وأتعهد بما يلي :</div>\n ',
                "".join(
                    '<div class="dotted-line-row">. . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . </div>'
                    for _ in range(4)
                ),
                '\n <div class="footer-sign">\n <table><tr>\n <td style="width: 40%; text-align: right;">تاريخ التوقيع : ....................................</td>\n <td style="width: 60%; text-align: left; padding-left: 20%;">اسم وتوقيع ولي الأمر :</td>\n </tr></table>\n </div>\n </div>\n </div>\n ',
            ]
        )

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 portrait; margin: 0.6cm 1.5cm; }\n"
        " body { font-family: 'Times New Roman', serif; direction: rtl; margin: 0; padding: 0; line-height: 1.25; font-size: 13pt; color: #000; font-weight: bold; }\n"
        " .page-wrap { position: relative; height: 280mm; page-break-after: always; }\n"
        " .page-wrap:last-child { page-break-after: auto; }\n"
        " .title-banner { text-align: center; font-size: 16pt; font-weight: bold; background-color: #d3d3d3; border: 1.5px solid #000; padding: 4px; margin-bottom: 22pt; letter-spacing: 1px; }\n"
        " .from-director { text-align: center; font-size: 13pt; margin-bottom: 8px; }\n"
        " .to-parent-line { font-size: 13pt; margin-bottom: 8px; }\n"
        " .aligned-info-table { margin: 0 auto 8px auto; border-collapse: collapse; font-size: 13pt; line-height: 1.6; }\n"
        " .aligned-info-table td { padding: 2px 0; }\n"
        " .body-paragraph { text-align: justify; font-size: 14pt; line-height: 1.45; margin-bottom: 8px; text-indent: 20px; }\n"
        " .closing-line { text-align: left; font-size: 13pt; margin-bottom: 8px; }\n"
        " .sign-section table { width: 100%; border-collapse: collapse; }\n"
        " .bottom-container { position: absolute; bottom: 2.0cm; left: 0; right: 0; width: 100%; }\n"
        " .double-divider { border-top: 2px solid #000; border-bottom: 2px solid #000; height: 3px; margin-bottom: 18pt; margin-top: 4px; }\n"
        " .parent-declaration { font-size: 13pt; margin-bottom: 8px; text-align: right; }\n"
        " .parent-fields-wrapper { width: 100%; position: relative; margin-bottom: 10px; font-size: 13pt; }\n"
        " .field-row { width: 100%; height: 25px; position: relative; }\n"
        " .pos-right { position: absolute; right: 0; top: 0; width: 58%; text-align: right; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }\n"
        " .pos-at-60 { position: absolute; right: 60%; top: 0; width: 40%; text-align: right; white-space: nowrap; }\n"
        " .pledge-text { font-size: 13pt; margin-bottom: 4px; }\n"
        " .dotted-line-row { font-size: 11pt; letter-spacing: 1px; margin-bottom: 3px; line-height: 1.1; white-space: nowrap; overflow: hidden; }\n"
        " .footer-sign { width: 100%; margin-top: 6px; font-size: 13pt; }\n"
        " .footer-sign table { width: 100%; border-collapse: collapse; }\n"
        " </style></head><body>"
        f"{pages_html}"
        "</body></html>"
    )


def render_director_notice_html(
    action_type,
    students,
    notice_date,
    secondary_date,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    is_blank,
):
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="110px", margin_bottom="18px"
    )
    equal_dots = "..................................."
    current_time_str = datetime.now().strftime("%Hh%M")
    items = [None] if (is_blank or not students) else students
    pages_html = ""
    banner_title = (
        "إشعار بالانقطاع" if action_type == "interruption_notice" else "إشعار بالتشطيب"
    )

    for st in items:
        if st is None:
            s_name = s_level = s_class = s_massar = parent_val = phone_val = equal_dots
            child_word = "ابنكم/ابنتكم ، التلميذ(ة)"
            if action_type == "interruption_notice":
                body_bottom = "قد انقطع(ت) عن متابعة دراسته(ا) بدون أي مبرر قانوني، وذلك من يوم : ................................... إلى تاريخ كتابة هذا الإشعار. وعليه، نطلب منكم أن تصحبوه(ا) إلى المؤسسة في أقرب الآجال. وفي حالة عدم حضوركم فسيتم التشطيب على اسمه(ا) من سجلات المؤسسة."
            else:
                body_bottom = "قد تم التشطيب على اسمه(ا) من سجلات المؤسسة، بتاريخ : ................................... وذلك وفقا للمسطرة الإدارية الجاري بها العمل في شأن الانقطاع عن الدراسة."
        else:
            s_name = st["name"] or equal_dots
            s_level = st["level"] or equal_dots
            s_class = st["class"] or equal_dots
            s_massar = st["massar"] or equal_dots
            if is_blank:
                parent_val = phone_val = equal_dots
            else:
                parent_val = st["parent_name"] or equal_dots
                phone_val = st["phone"] or equal_dots
            is_f = st["is_female"]
            child_word = "ابنتكم ، التلميذة" if is_f else "ابنكم ، التلميذ"
            sec_d = secondary_date if secondary_date else equal_dots
            if action_type == "interruption_notice":
                if is_f:
                    body_bottom = f"قد انقطعت عن متابعة دراستها بدون أي مبرر قانوني، وذلك من يوم : {sec_d} إلى تاريخ كتابة هذا الإشعار. وعليه، نطلب منكم أن تصحبوها إلى المؤسسة في أقرب الآجال. وفي حالة عدم حضوركم فسيتم التشطيب على اسمها من سجلات المؤسسة."
                else:
                    body_bottom = f"قد انقطع عن متابعة دراسته بدون أي مبرر قانوني، وذلك من يوم : {sec_d} إلى تاريخ كتابة هذا الإشعار. وعليه، نطلب منكم أن تصحبوه إلى المؤسسة في أقرب الآجال. وفي حالة عدم حضوركم فسيتم التشطيب على اسمه من سجلات المؤسسة."
            else:
                pronoun_str = "اسمها" if is_f else "اسمه"
                body_bottom = f"قد تم التشطيب على {pronoun_str} من سجلات المؤسسة، بتاريخ : {sec_d}. وذلك وفقا للمسطرة الإدارية الجاري بها العمل في شأن الانقطاع عن الدراسة."

        pages_html += "".join(
            [
                '\n <div class="page-wrap">\n ',
                f"{header_html}",
                '\n <div class="title-banner">',
                f"{banner_title}",
                '</div>\n <div class="from-director">من مدير ',
                f"{school_name}",
                '</div>\n <div class="to-parent-line">إلى السيد(ة) : ',
                f"{parent_val}",
                '</div>\n <div class="body-paragraph-top">وبعد، يؤسفني أن أخبركم أن ',
                f"{child_word}",
                ' :</div>\n <div class="center-container">\n <table class="info-table">\n <tr><td style="padding-left: 15px;">الاسم الكامل</td><td style="width: 15px; text-align: center;">:</td><td>',
                f"{s_name}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">الرقم الوطني</td><td style="width: 15px; text-align: center;">:</td><td dir="ltr">',
                f"{s_massar}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">المستوى</td><td style="width: 15px; text-align: center;">:</td><td>',
                f"{s_level}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">القسم</td><td style="width: 15px; text-align: center;">:</td><td dir="ltr">',
                f"{s_class}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">السنة الدراسية</td><td style="width: 15px; text-align: center;">:</td><td dir="ltr">',
                f"{school_year}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">رقم ولي الأمر</td><td style="width: 15px; text-align: center;">:</td><td><span dir="ltr">',
                f"{phone_val}",
                '</span></td></tr>\n </table>\n </div>\n <div class="body-paragraph-bottom">',
                f"{body_bottom}",
                '</div>\n <div class="closing-line">وبه وجب الإخبار والسلام.</div>\n <div class="sign-row-1">حرر ب',
                f"{city_name}",
                " بتاريخ : ",
                f"{notice_date}",
                " على الساعة ",
                f"{current_time_str}",
                '</div>\n <div class="sign-row-2">خاتم وتوقيع المدير</div>\n </div>\n ',
            ]
        )

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 portrait; margin: 1.5cm; }\n"
        " body { font-family: 'Times New Roman', serif; direction: rtl; margin: 0; padding: 0; font-size: 14pt; color: #000; font-weight: bold; line-height: 1.7; }\n"
        " .page-wrap { page-break-after: always; }\n"
        " .page-wrap:last-child { page-break-after: auto; }\n"
        " .title-banner { text-align: center; font-size: 18pt; font-weight: bold; background-color: #d3d3d3; border: 1.5px solid #000; padding: 6px; margin-bottom: 25pt; letter-spacing: 1px; }\n"
        " .from-director { text-align: center; font-size: 14pt; margin-bottom: 15px; }\n"
        " .to-parent-line { font-size: 14pt; margin-bottom: 20px; }\n"
        " .body-paragraph-top { text-align: right; font-size: 14pt; margin-bottom: 20px; }\n"
        " .center-container { width: 100%; text-align: center; margin-bottom: 25px; }\n"
        " .info-table { margin: 0 auto; border-collapse: collapse; font-size: 14pt; text-align: right; }\n"
        " .info-table td { padding: 4px 10px; }\n"
        " .body-paragraph-bottom { text-align: justify; font-size: 14pt; line-height: 1.8; margin-bottom: 35px; text-indent: 30px; }\n"
        " .closing-line { text-align: right; margin-right: 45%; font-size: 14pt; margin-bottom: 40px; }\n"
        " .sign-row-1 { font-size: 14pt; margin-bottom: 45px; }\n"
        " .sign-row-2 { font-size: 14pt; text-align: left; padding-left: 15%; margin-bottom: 2.2cm; }\n"
        " </style></head><body>"
        f"{pages_html}"
        "</body></html>"
    )


def render_commitment_html(
    action_type,
    students,
    notice_date,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    is_blank,
):
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="120px", margin_bottom="8px"
    )
    equal_dots = "..................................."
    current_time_str = datetime.now().strftime("%Hh%M")
    items = [None] if (is_blank or not students) else students
    pages_html = ""
    banner_title = (
        "إلتزام بالمواظبة"
        if action_type == "ponctuality_notice"
        else "إلتزام بحسن السلوك"
    )

    for st in items:
        if st is None:
            s_name = s_level = s_class = s_massar = parent_val = cin_val = phone_val = (
                equal_dots
            )
            student_word = "التلميذ(ة)"
            child_word = "ابني/ابنتي"
            pronoun_ha, pronoun_anha, pronoun_fiha = "ه/ها", "عنه/عنها", "فيه/فيها"
        else:
            # في النموذج الفارغ: تبقى معلومات التلميذ مملوءة كاملة وتُترك معلومات الولي فارغة فقط
            s_name = st["name"] or equal_dots
            s_level = st["level"] or equal_dots
            s_class = st["class"] or equal_dots
            s_massar = st["massar"] or equal_dots
            if is_blank:
                parent_val = cin_val = phone_val = equal_dots
            else:
                parent_val = st["parent_name"] or equal_dots
                cin_val = st["cin"] or equal_dots
                phone_val = st["phone"] or equal_dots
            if st["is_female"]:
                student_word, child_word = "التلميذة", "ابنتي"
                pronoun_ha, pronoun_anha, pronoun_fiha = "ها", "عنها", "فيها"
            else:
                student_word, child_word = "التلميذ", "ابني"
                pronoun_ha, pronoun_anha, pronoun_fiha = "ه", "عنه", "فيه"

        if action_type == "ponctuality_notice":
            pledge_items_html = (
                f'\n <div class="pledge-item">1) مراقبة وتتبع مواظبة {child_word} على الحصص الدراسية.</div>\n'
                f' <div class="pledge-item">2) الاستجابة الفورية لكل استدعاء من طرف إدارة المؤسسة في حالة تغيب{pronoun_ha} أو تأخر{pronoun_ha} أو عدم انضباط{pronoun_ha}.</div>\n'
                f' <div class="pledge-item">3) الموافقة على كل الإجراءات الإدارية والتربوية التي قد تتخذها الإدارة في حق{pronoun_ha} في حالة عدم احترام{pronoun_ha} لمقتضيات النظام الداخلي للمؤسسة.</div>\n '
            )
        else:
            pledge_items_html = (
                f'\n <div class="pledge-item">1) مراقبة وتتبع سلوك {child_word} ومدى احترام{pronoun_ha} للقانون الداخلي للمؤسسة.</div>\n'
                f' <div class="pledge-item">2) تحمل كامل المسؤولية المترتبة {pronoun_anha} أي سلوك غير تربوي يصدر {pronoun_anha}.</div>\n'
                f' <div class="pledge-item">3) تعويض كل إتلاف أو تخريب أو ضرر يتسبب {pronoun_fiha}، بصفة فردية أو جماعية.</div>\n'
                f' <div class="pledge-item">4) الموافقة على كل الإجراءات الإدارية والتربوية التي قد تتخذها الإدارة في حق{pronoun_ha} في حالة عدم احترام{pronoun_ha} لمقتضيات القانون الداخلي للمؤسسة.</div>\n '
            )

        pages_html += "".join(
            [
                '\n <div class="page-wrap">\n ',
                f"{header_html}",
                '\n <div class="title-banner">',
                f"{banner_title}",
                '</div>\n <div class="intro-line">\n أنا الموقع(ة) أسفله، السيد(ة) : ',
                f"{parent_val}",
                '<br>\n الحامل(ة) لرقم ب.ت.و : <span dir="ltr">',
                f"{cin_val}",
                "</span><br>\n ولي أمر ",
                f"{student_word}",
                ' :\n </div>\n <table class="aligned-info-table">\n <tr><td style="padding-left: 15px;">الاسم الكامل</td><td style="width: 20px; text-align: center;">:</td><td>',
                f"{s_name}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">الرقم الوطني</td><td style="width: 20px; text-align: center;">:</td><td dir="ltr">',
                f"{s_massar}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">المستوى</td><td style="width: 20px; text-align: center;">:</td><td>',
                f"{s_level}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">القسم</td><td style="width: 20px; text-align: center;">:</td><td dir="ltr">',
                f"{s_class}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">السنة الدراسية</td><td style="width: 20px; text-align: center;">:</td><td dir="ltr">',
                f"{school_year}",
                '</td></tr>\n <tr><td style="padding-left: 15px;">رقم هاتف الولي</td><td style="width: 20px; text-align: center;">:</td><td><span dir="ltr">',
                f"{phone_val}",
                '</span></td></tr>\n </table>\n <div class="pledge-header">أتعهد بالالتزام بما يلي :</div>\n <div class="pledge-list">',
                f"{pledge_items_html}",
                '</div>\n <div class="date-sign-line">حرر ب',
                f"{city_name}",
                " بتاريخ ",
                f"{notice_date}",
                " على الساعة ",
                f"{current_time_str}",
                '</div>\n <table class="sign-table">\n <tr><td>اسم وتوقيع ولي الأمر</td><td>خاتم وتوقيع الحارس العام</td></tr>\n <tr><td class="sign-box-content"></td><td class="sign-box-content"></td></tr>\n </table>\n </div>\n ',
            ]
        )

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 portrait; margin: 1.0cm 1.5cm 1.2cm 1.5cm; }\n"
        " body { font-family: 'Times New Roman', serif; direction: rtl; margin: 0; padding: 0; line-height: 1.35; font-size: 14pt; color: #000; font-weight: bold; }\n"
        " .page-wrap { page-break-after: always; }\n"
        " .page-wrap:last-child { page-break-after: auto; }\n"
        " .title-banner { text-align: center; font-size: 18pt; font-weight: bold; background-color: #d3d3d3; border: 1.5px solid #000; padding: 6px; margin-bottom: 18pt; letter-spacing: 1px; }\n"
        " .intro-line { font-size: 14pt; margin-bottom: 10px; line-height: 1.6; }\n"
        " .aligned-info-table { margin: 0 auto 12px auto; border-collapse: collapse; font-size: 14pt; line-height: 1.7; }\n"
        " .aligned-info-table td { padding: 2px 0; }\n"
        " .pledge-header { font-size: 14pt; margin-bottom: 8px; }\n"
        " .pledge-list { font-size: 14pt; line-height: 1.55; margin-bottom: 18pt; padding-right: 15px; }\n"
        " .pledge-item { margin-bottom: 6px; }\n"
        " .date-sign-line { text-align: left; font-size: 14pt; margin-bottom: 20pt; }\n"
        " .sign-table { width: 100%; border-collapse: collapse; margin-top: 5px; }\n"
        " .sign-table td { border: 1.5px solid #000; width: 50%; text-align: center; padding: 8px; font-size: 14pt; }\n"
        " .sign-box-content { height: 130px; }\n"
        " </style></head><body>"
        f"{pages_html}"
        "</body></html>"
    )


def render_secret_codes_slips_html(action_type, students):
    is_student = action_type == "student_code_slips"
    slip_title = (
        "القن السري للتلميذ (مسار متمدرس)"
        if is_student
        else "القن السري لولي الأمر (مسار أولياء)"
    )
    code_label = "القن السري للتلميذ:" if is_student else "الرمز السري لولي الأمر:"
    footer_msg = (
        "المرجو حفظ هذا القن السري للولوج لفضاء المتمدرس"
        if is_student
        else "المرجو حفظ هذا الرمز السري للولوج لخدمة مسار أولياء"
    )

    classes_dict = {}
    for idx, st in enumerate(students):
        c = st["class"] or "غير محدد"
        classes_dict.setdefault(c, []).append((idx + 1, st))

    sections_html = ""
    for class_name, stud_list in classes_dict.items():
        for page_idx in range(0, len(stud_list), 18):
            chunk = stud_list[page_idx : page_idx + 18]
            slips_html = ""
            for seq_num, s in chunk:
                secret_val = s["student_code"] if is_student else s["tuteur_code"]
                student_label = "التلميذة:" if s["is_female"] else "التلميذ:"
                slips_html += (
                    f'\n <div class="slip">\n <div class="slip-header">{slip_title}</div>\n'
                    f' <div class="slip-body">\n <div class="slip-row"><b>القسم:</b> <span dir="ltr">{s["class"]}</span> &nbsp;|&nbsp; <b>الترتيب:</b> {seq_num} &nbsp;|&nbsp; <b>{student_label}</b> {s["name"]}</div>\n'
                    f' <div class="slip-row code-box"><b>رمز مسار:</b> <span dir="ltr">{s["massar"]}</span> &nbsp;|&nbsp; <b>{code_label}</b> <span dir="ltr" class="code-val">{secret_val}</span></div>\n'
                    f' <div class="slip-footer">{footer_msg}</div>\n </div>\n </div>\n '
                )
            sections_html += f'<div class="page-container">{slips_html}</div>'

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 portrait; margin: 0.6cm 0.4cm; }\n"
        " body { font-family: 'Times New Roman', serif; direction: rtl; margin: 0; padding: 0; font-size: 10pt; color: #000; background: #fff; }\n"
        " .page-container { page-break-after: always; box-sizing: border-box; }\n"
        " .page-container:last-child { page-break-after: auto; }\n"
        " .slip { width: 48.5%; height: 2.5cm; display: inline-block; vertical-align: top; margin-bottom: 0.4cm; margin-left: 0.5%; margin-right: 0.5%; box-sizing: border-box; page-break-inside: avoid; overflow: hidden; border: 2px solid #000; padding: 3px; background: #fff; }\n"
        " .slip-header { border-bottom: 1.5px solid #000; font-weight: bold; text-align: center; font-size: 10.5pt; padding-bottom: 2px; margin-bottom: 4px; }\n"
        " .slip-row { font-size: 9.5pt; margin-bottom: 2px; text-align: center; }\n"
        " .code-box { border: 1px solid #000; padding: 2px; font-weight: bold; margin: 2px; }\n"
        " .code-val { font-size: 11pt; font-weight: bold; }\n"
        " .slip-footer { font-size: 8pt; text-align: center; margin-top: 2px; border-top: 1px dashed #000; padding-top: 1px; }\n"
        " </style></head><body>"
        f"{sections_html}"
        "</body></html>"
    )


def render_zero_grade_report_html(
    students,
    selected_class,
    teacher,
    semester,
    notice_date,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    timetable_rows,
    is_blank,
):
    header_html = ""
    school_header_line = (
        school_name
        if (not city_name or city_name in school_name)
        else f"{school_name} - {city_name}"
    )
    items = [None] if (is_blank or not students) else students
    pages_html = ""

    for st in items:
        if is_blank or st is None:
            t_display = (
                "..................................................................."
            )
            subj_display = "........................................................................"
            sem_display = "........................"
            student_label = "للتلميذ(ة)"
            s_name = "........................................"
            s_class = "............................"
            d_display = "......................"
            date_line = f"حرر بتاريخ : {d_display}"
        else:
            effective_class = st["class"] or selected_class
            t_display = (
                teacher
                if teacher
                else "..................................................................."
            )
            subj_found, _ = lookup_timetable_session(
                timetable_rows, effective_class, teacher, notice_date
            )
            subj_display = (
                subj_found
                if subj_found
                else "........................................................................"
            )
            sem_display = semester if semester else "........................"
            student_label = "للتلميذة" if st["is_female"] else "للتلميذ"
            s_name = st["name"] or "........................................"
            s_class = effective_class or "............................"
            d_display = notice_date if notice_date else "......................"
            date_line = f"حرر ب{city_name} بتاريخ : {d_display}"

        pages_html += (
            f'\n <div class="page-wrap">\n '
            f"{header_html}"
            f'\n <div class="school-line">{school_header_line}</div>\n'
            f' <div class="main-title">\n تقرير حول نقطة الصفر في المراقبة المستمرة برسم الموسم<br>\n الدراسي : <span dir="ltr">{school_year}</span>\n </div>\n\n'
            f' <div class="declaration-intro">أنا الموقع(ة) أسفله :</div>\n\n'
            f' <div class="field-line">- الأستاذ(ة) : {t_display}</div>\n'
            f' <div class="field-line">- المادة : {subj_display}</div>\n'
            f' <div class="field-line">- الأسدوس : {sem_display}</div>\n\n'
            f' <div class="statement-line">أصرح أنني مسكت النقطة الصفر (0) بمنظومة مسار :</div>\n\n'
            f' <div class="student-line">\n <span>{student_label} : {s_name}</span>\n'
            f' <span style="margin-right: 35px;">القسم : <span dir="ltr">{s_class}</span></span>\n </div>\n\n'
            f' <div class="exam-type-box">\n <div class="exam-option">☐ &nbsp; الفرض الكتابي رقم : .......................</div>\n'
            f' <div class="exam-option">☐ &nbsp; الأنشطة المندمجة</div>\n </div>\n\n'
            f' <div class="reasons-header">وذلك بسبب :</div>\n <div class="reasons-list">\n'
            f' <div class="reason-item">- الغش أثناء إجراء الفرض</div>\n'
            f' <div class="reason-item">- رفض اجتياز الفرض</div>\n'
            f' <div class="reason-item">- مغادرة حصة الفرض وعدم تسليم ورقة التحرير</div>\n'
            f' <div class="reason-item">- غياب غير مبرر</div>\n'
            f' <div class="reason-item">- تسليم ورقة التحرير فارغة</div>\n'
            f' <div class="reason-item">- أسباب أخرى :</div>\n </div>\n\n'
            f' <div class="dots-lines">\n <div class="dot-row"></div>\n <div class="dot-row"></div>\n </div>\n\n'
            f' <div class="date-line">{date_line}</div>\n\n'
            f' <table class="signatures-table">\n <tr>\n'
            f' <td style="width: 50%; text-align: right; padding-right: 10%;">توقيع الأستاذ(ة) :</td>\n'
            f' <td style="width: 50%; text-align: left; padding-left: 15%;">توقيع الحارس العام :</td>\n'
            f" </tr>\n </table>\n </div>\n "
        )

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>\n'
        " @page { size: A4 portrait; margin: 1.0cm 1.5cm 1.2cm 1.5cm; }\n"
        " body { font-family: 'Times New Roman', serif; direction: rtl; margin: 0; padding: 0; font-size: 14pt; color: #000; font-weight: bold; line-height: 1.55; }\n"
        " .page-wrap { page-break-after: always; }\n"
        " .page-wrap:last-child { page-break-after: auto; }\n"
        " .school-line { text-align: center; font-size: 13.5pt; font-weight: bold; margin-bottom: 6px; }\n"
        " .main-title { text-align: center; font-size: 16.5pt; font-weight: bold; text-decoration: underline; line-height: 1.4; margin-bottom: 16px; }\n"
        " .declaration-intro { font-size: 14pt; margin-bottom: 8px; }\n"
        " .field-line { font-size: 14pt; margin-bottom: 8px; padding-right: 8px; }\n"
        " .statement-line { font-size: 14pt; margin-top: 8px; margin-bottom: 10px; }\n"
        " .student-line { font-size: 14pt; margin-bottom: 12px; padding-right: 8px; }\n"
        " .exam-type-box { padding-right: 28%; margin-bottom: 14px; font-size: 14pt; }\n"
        " .exam-option { margin-bottom: 6px; }\n"
        " .reasons-header { font-size: 14pt; margin-bottom: 8px; }\n"
        " .reasons-list { padding-right: 16px; font-size: 13.5pt; line-height: 1.75; }\n"
        " .reason-item { margin-bottom: 4px; }\n"
        " .dots-lines { margin-top: 8px; margin-bottom: 22px; }\n"
        " .dot-row { border-bottom: 1.5px dotted #000; height: 22px; width: 100%; margin-bottom: 6px; }\n"
        " .date-line { text-align: left; padding-left: 12%; font-size: 14pt; margin-bottom: 18px; }\n"
        " .signatures-table { width: 100%; border-collapse: collapse; font-size: 14pt; font-weight: bold; margin-bottom: 2.2cm; }\n"
        " </style></head><body>"
        f"{pages_html}"
        "</body></html>"
    )


def render_support_minutes_html(data, school_name, directorate, academy, school_year):
    # مجلد وثائق الأستاذ: بدون شعارات الوزارة/المؤسسة، عنوان في المركز
    is_blank = bool(data.get("is_blank", False))
    session_type = str(data.get("session_type") or "none")
    lesson_title = "" if is_blank else str(data.get("lesson_title") or "").strip()
    time_range = "" if is_blank else str(data.get("time_range") or "").strip()
    disp_date = "" if is_blank else str(data.get("notice_date") or "").strip()
    pages_raw = data.get("support_pages") or [
        {
            "class_name": data.get("selected_class", ""),
            "teacher": data.get("teacher", ""),
            "subject": data.get("subject", ""),
            "students": data.get("students") or [],
        }
    ]

    chk_support = "☑" if session_type == "support" else "☐"
    chk_comp = "☑" if session_type == "compensation" else "☐"
    pages_html = ""

    for pg in pages_raw:
        pg_cls = str(pg.get("class_name") or "")
        pg_teacher = str(pg.get("teacher") or data.get("teacher") or "")
        pg_subj = str(pg.get("subject") or "")
        studs = [] if is_blank else (pg.get("students") or [])
        classes_in_list = {
            str(s.get("class") or "").strip()
            for s in studs
            if isinstance(s, dict) and str(s.get("class") or "").strip()
        }
        show_cls_beside_name = len(classes_in_list) > 1
        n = len(studs)
        rows_per_col = max(15, math.ceil(n / 3))
        row_h = max(14, min(23, int(330 / rows_per_col)))

        def _fmt_st(idx):
            if idx >= n:
                return ""
            nm = str(
                studs[idx].get("full_name") or studs[idx].get("name") or ""
            ).strip()
            cl = str(studs[idx].get("class") or "").strip()
            return f"{nm} ({cl})" if (show_cls_beside_name and cl) else nm

        rows_html = ""
        for i in range(rows_per_col):
            i1, i2, i3 = i, i + rows_per_col, i + 2 * rows_per_col
            rows_html += (
                f'<tr style="height:{row_h}px;">'
                f'<td style="text-align:center;font-weight:bold;">{i1 + 1}</td><td style="padding-right:4px;font-weight:bold;">{_fmt_st(i1)}</td>'
                f'<td style="text-align:center;font-weight:bold;">{i2 + 1}</td><td style="padding-right:4px;font-weight:bold;">{_fmt_st(i2)}</td>'
                f'<td style="text-align:center;font-weight:bold;">{i3 + 1}</td><td style="padding-right:4px;font-weight:bold;">{_fmt_st(i3)}</td>'
                f"</tr>"
            )

        pages_html += f"""
        <div class="page-wrap">
          <div style="text-align:center;width:100%;margin-bottom:8px;">
            <span class="banner">محضر ساعات الدعم / التعويض</span>
          </div>
          <table class="meta">
            <tr>
              <td style="width:44%;">نشهد نحن الموقعين أسفله أن الأستاذ(ة) : {pg_teacher}</td>
              <td style="width:32%;">مادة : {pg_subj}</td>
              <td style="width:24%;">الموسم : <span dir="ltr">{school_year}</span></td>
            </tr>
            <tr>
              <td>قد أنجز حصة : &nbsp;&nbsp; {chk_support} الدعم &nbsp;&nbsp;&nbsp; {chk_comp} التعويض</td>
              <td>بتاريخ : <span dir="ltr">{disp_date}</span></td>
              <td>القسم : <span dir="ltr">{pg_cls}</span></td>
            </tr>
            <tr>
              <td colspan="2">في درس بعنوان : {lesson_title}</td>
              <td>من الساعة : <span dir="ltr">{time_range}</span></td>
            </tr>
          </table>
          <div style="font-weight:bold;margin:3px 0;">ولقد حضر التلاميذ التالية أسماؤهم :</div>
          <table class="tbl">
            <thead><tr>
              <th style="width:4%;">ر.ت</th><th style="width:29.3%;">اسم التلميذ المستفيد</th>
              <th style="width:4%;">ر.ت</th><th style="width:29.3%;">اسم التلميذ المستفيد</th>
              <th style="width:4%;">ر.ت</th><th style="width:29.3%;">اسم التلميذ المستفيد</th>
            </tr></thead>
            <tbody>{rows_html}</tbody>
          </table>
          <table class="sigs">
            <tr><td>توقيع الأستاذ(ة) :</td><td style="text-align:center;">توقيع الناظر :</td><td style="text-align:left;padding-left:40px;">توقيع المدير :</td></tr>
          </table>
        </div>"""

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>'
        "@page{size:A4 landscape;margin:8mm 10mm 16mm 10mm;}"
        'body{font-family:"Times New Roman",serif;direction:rtl;font-size:11pt;margin:0;}'
        ".page-wrap{page-break-after:always;} .page-wrap:last-child{page-break-after:auto;}"
        ".banner{display:inline-block;min-width:380px;text-align:center;font-size:16pt;font-weight:bold;background:#fbe5d6;border:1.5px solid #833c0c;border-radius:8px;padding:6px 24px;}"
        ".meta{width:100%;font-weight:bold;font-size:11pt;margin-bottom:6px;}"
        ".tbl{width:100%;border-collapse:collapse;font-size:9.5pt;} .tbl th,.tbl td{border:1px solid #000;} .tbl th{background:#f3f4f6;height:22px;}"
        ".sigs{width:100%;margin-top:14px;padding-bottom:2.0cm;font-weight:bold;font-size:11.5pt;}"
        "</style></head><body>" + pages_html + "</body></html>"
    )


def render_attendance_list_html(data, school_name, directorate, academy, school_year):
    """لائحة الحاضرون: عنوان قابل للتعديل، 3 أعمدة (الاسم الكامل | المهمة فارغة دائماً | التوقيع)، 20 صفاً تمتد لآخر الورقة"""
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="88px", margin_bottom="4px"
    )
    title = str(
        data.get("custom_list_title") or data.get("doc_title") or "لائحة الحاضرون"
    ).strip()
    is_blank = bool(data.get("is_blank", False))
    attendees = (
        [] if is_blank else (data.get("attendees") or data.get("students") or [])
    )

    total_rows = max(20, len(attendees))
    row_h_px = 36 if total_rows <= 20 else max(22, int(720 / total_rows))
    rows_html = ""
    for i in range(total_rows):
        if i < len(attendees):
            item = attendees[i]
            nm = str(item.get("full_name") or item.get("name") or "").strip()
        else:
            nm = ""
        bg = "#f9fafb" if i % 2 == 1 else "#ffffff"
        rows_html += (
            f'<tr style="background:{bg};height:{row_h_px}px;">'
            f'<td style="padding:3px 10px;font-weight:bold;text-align:right;">{nm}</td>'
            f'<td style="padding:3px 8px;"></td>'
            f'<td style="padding:3px 8px;"></td>'
            f"</tr>"
        )

    return f"""<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>
      @page {{ size: A4 portrait; margin: 0.7cm 1.1cm 1.0cm 1.1cm; }}
      body {{ font-family: "Times New Roman", serif; direction: rtl; margin: 0; color: #000; }}
      .title-box {{ text-align:center; font-size:16.5pt; font-weight:bold; background:#e5e7eb; border:1.5px solid #000; padding:6px; margin:6px 0 8px 0; }}
      table.att {{ width:100%; border-collapse:collapse; font-size:12pt; table-layout:fixed; }}
      table.att th, table.att td {{ border:1.2px solid #000; vertical-align:middle; }}
      table.att th {{ background:#dbeafe; height:32px; font-weight:bold; text-align:center; }}
      .sig {{ margin-top: 12px; margin-bottom: 2.0cm; text-align:left; font-weight:bold; font-size:12pt; padding-left: 16px; }}
    </style></head><body>
      {header_html}
      <div class="title-box">{title}</div>
      <div style="margin-bottom:6px;font-weight:bold;font-size:11pt;">المؤسسة: {school_name} &nbsp;|&nbsp; الموسم الدراسي: <span dir="ltr">{school_year}</span></div>
      <table class="att">
        <thead><tr>
          <th style="width:45%;">الاسم الكامل</th>
          <th style="width:30%;">المهمة</th>
          <th style="width:25%;">التوقيع</th>
        </tr></thead>
        <tbody>{rows_html}</tbody>
      </table>
      <div class="sig">توقيع وخاتم الإدارة</div>
    </body></html>"""


def render_dropout_parent_consent_html(
    students,
    notice_date,
    city_name,
    school_name,
    directorate,
    academy,
    school_year,
    is_blank,
):
    """قرار بالموافقة على الانقطاع عن الدراسة (مطابق للنموذج الرسمي المرفق)"""
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="110px", margin_bottom="8px"
    )
    dots = "........................................"
    items = [None] if (is_blank and not students) else (students or [None])
    pages_html = ""
    for st in items:
        if st is None:
            s_name = s_massar = s_level = s_class = parent_val = cin_val = phone_val = (
                dots
            )
            student_word = "التلميذ(ة)"
            child_word = "ابني/ابنتي"
            verb_word = "انقطع(ت)"
        else:
            s_name = st["name"] or dots
            s_massar = st["massar"] or dots
            s_level = st["level"] or dots
            s_class = st["class"] or dots
            if is_blank:
                parent_val = cin_val = phone_val = dots
            else:
                parent_val = st["parent_name"] or dots
                cin_val = st["cin"] or dots
                phone_val = st["phone"] or dots
            if st["is_female"]:
                student_word = "التلميذة"
                child_word = "ابنتي"
                verb_word = "انقطعت"
            else:
                student_word = "التلميذ"
                child_word = "ابني"
                verb_word = "انقطع"

        pages_html += f"""
        <div class="page-wrap">
          {header_html}
          <div class="title-banner">إقرار بالموافقة على الانقطاع عن الدراسة</div>
          <div class="body-txt">
            أنا الموقع(ة) أسفله السيد(ة): <b>{parent_val}</b><br>
            رقم بطاقة التعريف الوطنية: <b dir="ltr">{cin_val}</b><br>
            بصفتي ولي أمر {student_word}: <b>{s_name}</b><br>
            رقم الهاتف المحمول: <b dir="ltr">{phone_val}</b>
          </div>
          <table class="info-tbl">
            <tr><td class="lbl">الاسم الكامل</td><td class="val">{s_name}</td></tr>
            <tr><td class="lbl">الرقم الوطني (مسار)</td><td class="val" dir="ltr">{s_massar}</td></tr>
            <tr><td class="lbl">المستوى والقسم</td><td class="val">{s_level} — <span dir="ltr">{s_class}</span></td></tr>
            <tr><td class="lbl">السنة الدراسية</td><td class="val" dir="ltr">{school_year}</td></tr>
          </table>
          <div class="pledge">
            أقر أن {child_word} قد {verb_word} عن الدراسة عن رغبة،<br>
            وأتحمل كامل المسؤولية بشأن هذا القرار،<br>
            وعلى هذا أوقّع موافقاً(ة).
          </div>
          <div class="date-line">حرر في {city_name} بتاريخ: <span dir="ltr">{notice_date}</span></div>
          <table class="sig-tbl">
            <tr><th>اسم وتوقيع ولي الأمر</th><th>خاتم وتوقيع الإدارة</th></tr>
            <tr><td style="height:2.4cm;"></td><td style="height:2.4cm;"></td></tr>
          </table>
        </div>"""

    return f"""<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>
      @page {{ size: A4 portrait; margin: 1cm 1.5cm 1.8cm 1.5cm; }}
      body {{ font-family: "Times New Roman", serif; direction: rtl; font-size: 13.5pt; line-height: 1.7; color: #000; }}
      .page-wrap {{ page-break-after: always; }} .page-wrap:last-child {{ page-break-after: auto; }}
      .title-banner {{ text-align:center; font-size:17pt; font-weight:bold; background:#d9d9d9; border:1.5px solid #000; padding:6px; margin:14px 0; }}
      .body-txt {{ margin-bottom: 14px; }}
      .info-tbl {{ width:100%; border-collapse:collapse; margin: 12px 0 18px 0; font-size:13pt; }}
      .info-tbl td {{ border:1.2px solid #000; padding:6px 10px; font-weight:bold; }}
      .info-tbl .lbl {{ width:35%; background:#f3f4f6; }}
      .pledge {{ font-size:14pt; font-weight:bold; margin: 16px 0; line-height: 2.0; }}
      .date-line {{ text-align:left; font-weight:bold; margin: 18px 0 14px 0; }}
      .sig-tbl {{ width:100%; border-collapse:collapse; }}
      .sig-tbl th, .sig-tbl td {{ border:1.5px solid #000; width:50%; text-align:center; padding:8px; }}
    </style></head><body>{pages_html}</body></html>"""


def render_hospital_transfer_html(
    students, notice_date, city_name, school_name, directorate, academy, is_blank
):
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="100px", margin_bottom="6px"
    )
    dots = "..................................."
    cur_time = datetime.now().strftime("%Hh%M")
    items = [None] if (is_blank or not students) else students
    pages_html = ""
    for st in items:
        b = is_blank or st is None
        s_word = "التلميذ(ة)" if b else ("التلميذة" if st["is_female"] else "التلميذ")
        pages_html += f"""
        <div class="page-wrap">
          {header_html}
          <div class="title-banner">تقرير إخباري حول نقل {s_word} إلى المستشفى</div>
          <p style="text-align:justify;line-height:1.6;">
            بناءً على مقتضيات السلامة الصحية والوقاية داخل المؤسسات التعليمية، يشهد الموقعون أسفله أنه بتاريخ:
            {dots if b else notice_date} على الساعة: {"............" if b else cur_time}، تم نقل {s_word} الآتية بياناته(ا) إلى المستشفى الإقليمي لتلقي الإسعافات الطبية اللازمة:
          </p>
          <table class="info">
            <tr><td>الاسم الكامل لـ{s_word}</td><td>:</td><td>{dots if b else (st["name"] or dots)}</td></tr>
            <tr><td>الرقم الوطني (مسار)</td><td>:</td><td dir="ltr">{dots if b else (st["massar"] or dots)}</td></tr>
            <tr><td>تاريخ الازدياد</td><td>:</td><td dir="ltr">{dots if b else (st["dob"] or dots)}</td></tr>
            <tr><td>المستوى الدراسي</td><td>:</td><td>{dots if b else (st["level"] or dots)}</td></tr>
            <tr><td>القسم</td><td>:</td><td dir="ltr">{dots if b else (st["class"] or dots)}</td></tr>
            <tr><td>اسم ولي الأمر</td><td>:</td><td>{dots if b else (st["parent_name"] or dots)}</td></tr>
            <tr><td>هاتف ولي الأمر (للتبليغ)</td><td>:</td><td dir="ltr">{dots if b else (st["phone"] or dots)}</td></tr>
          </table>
          <div><b>أسباب النقل والحالة الصحية الملاحظة:</b></div>
          <div class="dot-line"></div><div class="dot-line"></div><div class="dot-line"></div>
          <p>صفة المرافق(ة) من المؤسسة: ........................................................................<br>
          إشعار ولي الأمر: &nbsp;&nbsp; ☐ تم الاتصال بالولي &nbsp;&nbsp;&nbsp; ☐ التحق الولي بالمستشفى</p>
          <table style="width:100%;margin-top:18px;margin-bottom:2.0cm;font-weight:bold;">
            <tr><td>توقيع المرافق(ة):</td><td style="text-align:center;">خاتم وتوقيع الحارس العام:</td><td style="text-align:left;">خاتم وتوقيع المدير:</td></tr>
          </table>
          <div class="hosp-box">إطار خاص بمصلحة المستعجلات / الطبيب المعالج (مآل الحالة):</div>
        </div>"""
    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>'
        "@page{size:A4 portrait;margin:1.2cm;}"
        'body{font-family:"Times New Roman",serif;direction:rtl;font-size:12.5pt;font-weight:bold;}'
        ".page-wrap{page-break-after:always;} .page-wrap:last-child{page-break-after:auto;}"
        ".title-banner{text-align:center;font-size:16pt;background:#d3d3d3;border:1.5px solid #000;padding:5px;margin-bottom:12px;}"
        ".info{margin:8px auto;font-size:12.5pt;} .info td{padding:3px 8px;}"
        ".dot-line{border-bottom:1.5px dotted #000;height:20px;margin-bottom:4px;}"
        ".hosp-box{border-top:1.5px solid #000;border-left:1.5px solid #000;border-right:1.5px solid #000;height:155px;padding:8px;margin-top:20px;}"
        "</style></head><body>" + pages_html + "</body></html>"
    )


def render_ai_smart_report_html(
    data, notice_date, city_name, school_name, directorate, academy, school_year
):
    header_html = render_standard_header_table(
        school_name, directorate, academy, max_h="105px", margin_bottom="10px"
    )
    report_title = str(
        data.get("ai_report_title") or data.get("doc_title") or "تقرير إداري وتربوي"
    ).strip()
    recipient = str(data.get("ai_recipient") or "السيد مدير المؤسسة").strip()
    body_text = str(data.get("ai_report_body") or "").strip().replace("\n", "<br>")
    sender_role = str(data.get("ai_sender_role") or "الحارس العام للخارجية").strip()

    return (
        '<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>'
        "@page{size:A4 portrait;margin:1.3cm 1.6cm;}"
        'body{font-family:"Times New Roman",serif;direction:rtl;font-size:13.5pt;color:#000;line-height:1.7;}'
        ".meta-row{display:flex;justify-content:space-between;font-weight:bold;font-size:12pt;margin-bottom:10px;}"
        ".title-banner{text-align:center;font-size:16pt;font-weight:bold;background:#e5e7eb;border:1.5px solid #000;padding:6px;margin:10px 0 16px 0;}"
        ".recipient{font-weight:bold;font-size:14pt;margin-bottom:12px;}"
        ".body-box{text-align:justify;font-size:13.5pt;line-height:1.85;min-height:420px;}"
        ".sign-box{margin-top:28px;margin-bottom:2.2cm;display:flex;justify-content:space-between;font-weight:bold;font-size:13pt;}"
        "</style></head><body>"
        f"{header_html}"
        f'<div class="meta-row"><span>{school_name}</span><span>الموسم الدراسي: <span dir="ltr">{school_year}</span></span></div>'
        f'<div class="title-banner">{report_title}</div>'
        f'<div class="recipient">إلى {recipient}</div>'
        f'<div class="body-box">{body_text}</div>'
        f'<div class="sign-box"><span>حرر ب{city_name} بتاريخ: {notice_date}</span><span style="padding-left:40px;">{sender_role}</span></div>'
        "</body></html>"
    )


def generate_admin_document(data):
    global _CURRENT_LOGO_PREFS
    try:
        action = data.get("action", "absence_notice")
        output_pdf_path = data.get("output_path", "document.pdf")
        is_blank = bool(data.get("is_blank", False))
        selected_class = str(data.get("selected_class") or "").strip()
        custom_list_title = str(
            data.get("custom_list_title") or data.get("doc_title") or "لائحة التلاميذ"
        ).strip()
        teacher = str(data.get("teacher") or "").strip()
        semester = str(data.get("semester") or "").strip()
        notice_date = str(
            data.get("notice_date") or datetime.now().strftime("%d/%m/%Y")
        ).strip()
        secondary_date = str(data.get("secondary_date") or "").strip()

        cached_db = get_cached_flutter_db(data.get("cache_db_path"))
        if data.get("logo_prefs"):
            _CURRENT_LOGO_PREFS = data.get("logo_prefs")
        else:
            _CURRENT_LOGO_PREFS = cached_db.get("logo_prefs") or {}
        tuteurs_map = cached_db.get("tuteurs", {})
        timetable_rows = data.get("timetable") or cached_db.get("timetable", [])

        school_name = (
            data.get("school_name")
            or cached_db.get("school_name")
            or "الثانوية التأهيلية أحمد بن محمد الراشدي"
        )
        directorate = (
            data.get("directorate") or cached_db.get("directorate") or "بوجدور"
        )
        academy = data.get("academy") or cached_db.get("academy") or ""
        school_year = str(
            data.get("school_year") or ""
        ).strip() or get_current_school_year(notice_date)
        city_name = (
            directorate.replace("المديرية الإقليمية", "")
            .replace("إقليم", "")
            .replace(":", "")
            .strip()
            or "بوجدور"
        )

        raw_students = data.get("students") or (
            [data.get("student")] if data.get("student") else []
        )
        enriched_students = [enrich_student(s, tuteurs_map) for s in raw_students]

        if action == "disciplinary_report":
            html_str = render_disciplinary_report_html(
                enriched_students,
                teacher,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                timetable_rows,
                is_blank,
            )
        elif action == "collective_educational_report":
            html_str = render_collective_report_html(
                enriched_students,
                selected_class,
                teacher,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                timetable_rows,
                is_blank,
            )
        elif action == "zero_grade_report":
            html_str = render_zero_grade_report_html(
                enriched_students,
                selected_class,
                teacher,
                semester,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                timetable_rows,
                is_blank,
            )
        elif action == "student_list_sheet":
            html_str = render_student_list_sheet_html(
                enriched_students,
                custom_list_title,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                is_blank,
            )
        elif action == "medical_check":
            html_str = render_medical_check_html(
                enriched_students,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                is_blank,
            )
        elif action in ("absence_notice", "non_attendance_notice"):
            html_str = render_dual_section_notice_html(
                action,
                enriched_students,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                is_blank,
            )
        elif action in ("interruption_notice", "strikeoff_notice"):
            html_str = render_director_notice_html(
                action,
                enriched_students,
                notice_date,
                secondary_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                is_blank,
            )
        elif action in ("ponctuality_notice", "good_behavior_notice"):
            html_str = render_commitment_html(
                action,
                enriched_students,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                is_blank,
            )
        elif action in ("student_code_slips", "tuteur_code_slips"):
            html_str = render_secret_codes_slips_html(action, enriched_students)
        elif action == "support_compensation_minutes":
            html_str = render_support_minutes_html(
                data, school_name, directorate, academy, school_year
            )
        elif action == "attendance_list_sheet":
            html_str = render_attendance_list_html(
                data, school_name, directorate, academy, school_year
            )
        elif action == "dropout_parent_consent":
            html_str = render_dropout_parent_consent_html(
                enriched_students,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
                is_blank,
            )
        elif action == "hospital_transfer_report":
            html_str = render_hospital_transfer_html(
                enriched_students,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                is_blank,
            )
        elif action == "ai_smart_report":
            html_str = render_ai_smart_report_html(
                data,
                notice_date,
                city_name,
                school_name,
                directorate,
                academy,
                school_year,
            )
        else:
            raise ValueError(f"نوع الوثيقة غير مدعوم: {action}")

        html_str = fix_bidi_parentheses(html_str)

        os.makedirs(os.path.dirname(os.path.abspath(output_pdf_path)), exist_ok=True)
        weasyprint.HTML(string=html_str).write_pdf(output_pdf_path)

        sys.stdout.write("SUCCESS\n")
        sys.stdout.flush()
    except Exception as e:
        sys.stderr.write(f"ERROR: {e!s}\n")
        sys.stderr.flush()
        sys.exit(1)


def _notes_remove_table_borders(table):
    tblPr = table._tbl.tblPr
    tblBorders = parse_xml(
        f"<w:tblBorders {nsdecls('w')}>"
        f'<w:top w:val="none"/><w:left w:val="none"/><w:bottom w:val="none"/><w:right w:val="none"/>'
        f"</w:tblBorders>"
    )
    tblPr.append(tblBorders)


def _notes_format_cell(
    cell,
    text,
    bold=False,
    font_size=9.5,
    bg_color=None,
    align=WD_ALIGN_PARAGRAPH.RIGHT,
    line_spacing=1.0,
):
    fixed_text = fix_word_bidi_text(text)
    has_arabic = bool(re.search(r"[\u0600-\u06FF]", str(fixed_text or "")))
    cell.text = fixed_text
    cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
    if bg_color:
        tcPr = cell._tc.get_or_add_tcPr()
        old_shd = tcPr.find(qn("w:shd"))
        if old_shd is not None:
            tcPr.remove(old_shd)
        shading = parse_xml(f'<w:shd {nsdecls("w")} w:fill="{bg_color}"/>')
        tcPr.append(shading)
    for p in cell.paragraphs:
        pPr = p._p.get_or_add_pPr()
        if has_arabic:
            for old_bidi in pPr.findall(qn("w:bidi")):
                pPr.remove(old_bidi)
            pPr.insert(0, parse_xml(f"<w:bidi {nsdecls('w')}/>"))
        p.alignment = align
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing = line_spacing
        for run in p.runs:
            run.font.name = "Times New Roman"
            run.font.size = Pt(font_size)
            run.bold = bold
            rPr = run._element.get_or_add_rPr()
            rPr.rFonts.set(qn("w:cs"), "Times New Roman")
            if has_arabic:
                for old_rtl in rPr.findall(qn("w:rtl")):
                    rPr.remove(old_rtl)
                rPr.append(OxmlElement("w:rtl"))


def _notes_header_latin_reversed(cell, label, value):
    cell.text = ""
    cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
    p = cell.paragraphs[0]
    p.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.0
    p._p.get_or_add_pPr().append(parse_xml(f"<w:bidi {nsdecls('w')}/>"))
    r_lbl = p.add_run(f"{label} : ")
    r_lbl.font.name = "Times New Roman"
    r_lbl.font.size = Pt(9.5)
    r_lbl.bold = True
    rPr_lbl = r_lbl._element.get_or_add_rPr()
    rPr_lbl.rFonts.set(qn("w:cs"), "Times New Roman")
    rPr_lbl.append(OxmlElement("w:rtl"))
    if value:
        r_val = p.add_run(f"\u200e{value}\u200e")
        r_val.font.name = "Times New Roman"
        r_val.font.size = Pt(9.5)
        r_val.bold = True
        r_val._element.get_or_add_rPr().rFonts.set(qn("w:cs"), "Times New Roman")


def _notes_header_arabic(cell, label, value):
    cell.text = ""
    cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
    p = cell.paragraphs[0]
    p.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.0
    p._p.get_or_add_pPr().append(parse_xml(f"<w:bidi {nsdecls('w')}/>"))
    full_text = f"{label} : {fix_word_bidi_text(value)}" if value else f"{label} :"
    r = p.add_run(full_text)
    r.font.name = "Times New Roman"
    r.font.size = Pt(9.5)
    r.bold = True
    rPr = r._element.get_or_add_rPr()
    rPr.rFonts.set(qn("w:cs"), "Times New Roman")
    rPr.append(OxmlElement("w:rtl"))


def _notes_header_teacher(cell, teacher_name):
    cell.text = ""
    cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
    p = cell.paragraphs[0]
    p.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.0
    p._p.get_or_add_pPr().append(parse_xml(f"<w:bidi {nsdecls('w')}/>"))
    label_txt = "الأستاذ\u200f(\u200fة\u200f)\u200f :"
    full_text = f"{label_txt} {teacher_name}" if teacher_name else label_txt
    r = p.add_run(full_text)
    r.font.name = "Times New Roman"
    r.font.size = Pt(9.5)
    r.bold = True
    rPr = r._element.get_or_add_rPr()
    rPr.rFonts.set(qn("w:cs"), "Times New Roman")
    rPr.append(OxmlElement("w:rtl"))


def generate_teacher_notes_docx_pdf(data):
    try:
        kill_blocking_processes()
        output_pdf_path = data.get("output_path", "notes_sheet.pdf")
        sheets = data.get("grade_sheets") or [
            {
                "class_name": data.get("selected_class", ""),
                "teacher": data.get("teacher", ""),
                "subject": data.get("subject", ""),
                "semester": data.get("semester", "الأولى"),
                "school_year": data.get("school_year") or get_current_school_year(),
                "has_activities": True,
                "num_exams": 4,
                "students": [],
            }
        ]

        doc = Document()
        for s_idx, sh in enumerate(sheets):
            classe_code = str(sh.get("class_name") or "").strip()
            teacher = str(sh.get("teacher") or data.get("teacher") or "").strip()
            subject = str(sh.get("subject") or "").strip()
            session_clean = (
                str(sh.get("semester") or "الأولى").replace("الدورة", "").strip()
            )
            year = str(sh.get("school_year") or get_current_school_year()).strip()
            has_activities = bool(sh.get("has_activities", False))
            try:
                num_exams = max(1, min(6, int(float(sh.get("num_exams") or 4))))
            except Exception:
                num_exams = 4
            raw_students = sh.get("students") or []

            students_data = []
            max_name_len = 0
            if raw_students:
                for st in raw_students:
                    nm = str(st.get("name") or "").strip()
                    sc_list = [str(x) for x in (st.get("scores") or [])]
                    while len(sc_list) < num_exams:
                        sc_list.append("")
                    students_data.append(
                        {
                            "name": nm,
                            "scores": sc_list[:num_exams],
                            "avg": str(st.get("avg") or ""),
                        }
                    )
                    max_name_len = max(max_name_len, len(nm))
            else:
                students_data = [
                    {"name": "", "scores": [""] * num_exams, "avg": ""}
                    for _ in range(25)
                ]
                max_name_len = 16

            student_count = len(students_data)
            if student_count <= 20:
                font_size, padding_top_bottom, line_spacing, top_bottom_margin = (
                    10.5,
                    18,
                    1.15,
                    Cm(0.35),
                )
            elif student_count <= 26:
                font_size, padding_top_bottom, line_spacing, top_bottom_margin = (
                    10.0,
                    12,
                    1.10,
                    Cm(0.35),
                )
            elif student_count <= 32:
                font_size, padding_top_bottom, line_spacing, top_bottom_margin = (
                    9.5,
                    7,
                    1.02,
                    Cm(0.32),
                )
            elif student_count <= 36:
                font_size, padding_top_bottom, line_spacing, top_bottom_margin = (
                    9.0,
                    4,
                    0.98,
                    Cm(0.30),
                )
            elif student_count <= 40:
                font_size, padding_top_bottom, line_spacing, top_bottom_margin = (
                    8.3,
                    2,
                    0.95,
                    Cm(0.28),
                )
            else:
                font_size, padding_top_bottom, line_spacing, top_bottom_margin = (
                    7.4,
                    1,
                    0.92,
                    Cm(0.25),
                )

            ret_col_width = Cm(0.85)
            tight_name_width = round(
                max(3.9, min(5.4, 0.8 + (max_name_len * font_size * 0.015))), 2
            )
            name_col_width = Cm(tight_name_width)

            if s_idx == 0:
                section = doc.sections[0]
            else:
                doc.add_section(WD_SECTION.NEW_PAGE)
                section = doc.sections[-1]
            section.orientation = WD_ORIENT.LANDSCAPE
            section.page_width = Cm(29.7)
            section.page_height = Cm(21.0)
            section.top_margin = top_bottom_margin
            section.bottom_margin = top_bottom_margin
            section.left_margin = Cm(0.4)
            section.right_margin = Cm(0.4)

            header_table = doc.add_table(rows=1, cols=6)
            header_table.alignment = WD_TABLE_ALIGNMENT.CENTER
            header_table.autofit = False
            _notes_remove_table_borders(header_table)
            hdr_tblPr = header_table._tbl.tblPr
            hdr_tblPr.append(parse_xml(f"<w:bidiVisual {nsdecls('w')}/>"))
            hdr_tblPr.append(parse_xml(f'<w:tblLayout {nsdecls("w")} w:type="fixed"/>'))
            hdr_tblPr.append(
                parse_xml(f'<w:tblW {nsdecls("w")} w:w="16384" w:type="dxa"/>')
            )
            old_hdr_grid = header_table._tbl.find(qn("w:tblGrid"))
            if old_hdr_grid is not None:
                header_table._tbl.remove(old_hdr_grid)
            hdr_grid = OxmlElement("w:tblGrid")
            eq_hdr_cm = 28.9 / 6.0
            eq_hdr_tw = int(round(eq_hdr_cm * 566.929))
            for _ in range(6):
                gc = OxmlElement("w:gridCol")
                gc.set(qn("w:w"), str(eq_hdr_tw))
                hdr_grid.append(gc)
            hdr_tblPr.addnext(hdr_grid)

            _notes_header_arabic(header_table.cell(0, 0), "ورقة التنقيط", "")
            _notes_header_latin_reversed(header_table.cell(0, 1), "القسم", classe_code)
            _notes_header_arabic(header_table.cell(0, 2), "الدورة", session_clean)
            _notes_header_teacher(header_table.cell(0, 3), teacher)
            _notes_header_arabic(header_table.cell(0, 4), "المادة", subject)
            _notes_header_arabic(header_table.cell(0, 5), "الموسم الدراسي", year)

            for i in range(6):
                cell = header_table.cell(0, i)
                cell.width = Cm(eq_hdr_cm)
                set_cell_margins(cell, top=2, bottom=2, left=4, right=4)

            p_space = doc.add_paragraph()
            p_space.paragraph_format.space_before = Pt(0)
            p_space.paragraph_format.space_after = Pt(0)
            p_space.paragraph_format.line_spacing = 0.4

            widths = [ret_col_width, name_col_width]
            if has_activities:
                # توحيد عرض الخانات الخمس للأنشطة المندمجة وتوسيعها + توسيع خانة نقطة الأنشطة
                widths.extend([Cm(1.55), Cm(1.55), Cm(1.55), Cm(1.55), Cm(1.55)])
                widths.append(Cm(1.65))
            widths.extend([Cm(1.20)] * num_exams)
            widths.append(Cm(1.55))
            used_cm = sum(w.cm if hasattr(w, "cm") else (w / 360000.0) for w in widths)
            notes_width = Cm(max(2.0, 28.9 - used_cm))
            widths.append(notes_width)

            table = doc.add_table(rows=len(students_data) + 2, cols=len(widths))
            table.alignment = WD_TABLE_ALIGNMENT.CENTER
            table.style = "Table Grid"
            table.autofit = False
            tblPr = table._tbl.tblPr
            tblPr.append(parse_xml(f"<w:bidiVisual {nsdecls('w')}/>"))
            tblPr.append(parse_xml(f'<w:tblLayout {nsdecls("w")} w:type="fixed"/>'))
            old_grid = table._tbl.find(qn("w:tblGrid"))
            if old_grid is not None:
                table._tbl.remove(old_grid)
            tblGrid = OxmlElement("w:tblGrid")
            total_twips = 0
            for w in widths:
                w_cm = w.cm if hasattr(w, "cm") else (w / 360000.0)
                tw = max(400, int(round(w_cm * 566.929)))
                total_twips += tw
                gc = OxmlElement("w:gridCol")
                gc.set(qn("w:w"), str(tw))
                tblGrid.append(gc)
            tblPr.addnext(tblGrid)
            tblPr.append(
                parse_xml(f'<w:tblW {nsdecls("w")} w:w="{total_twips}" w:type="dxa"/>')
            )

            all_rows_cells = [r.cells for r in table.rows]
            for r_cells in all_rows_cells:
                for i, w in enumerate(widths):
                    r_cells[i].width = w

            cell_ret = all_rows_cells[0][0].merge(all_rows_cells[1][0])
            _notes_format_cell(
                cell_ret,
                "رت",
                bold=True,
                font_size=font_size,
                bg_color="F2F2F2",
                align=WD_ALIGN_PARAGRAPH.CENTER,
                line_spacing=line_spacing,
            )
            set_cell_margins(cell_ret, top=2, bottom=2, left=1, right=1)

            cell_name = all_rows_cells[0][1].merge(all_rows_cells[1][1])
            _notes_format_cell(
                cell_name,
                "الاسم الكامل",
                bold=True,
                font_size=font_size,
                bg_color="F2F2F2",
                align=WD_ALIGN_PARAGRAPH.CENTER,
                line_spacing=line_spacing,
            )
            set_cell_margins(cell_name, top=2, bottom=2, left=1, right=1)

            current_col = 2
            if has_activities:
                cell_act_title = all_rows_cells[0][current_col]
                for c in range(current_col + 1, current_col + 5):
                    cell_act_title.merge(all_rows_cells[0][c])
                _notes_format_cell(
                    cell_act_title,
                    "الأنشطة المندمجة",
                    bold=True,
                    font_size=font_size,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    line_spacing=line_spacing,
                )
                sub_hdr_fs = min(8.5, max(7.2, font_size - 1.5))
                for idx, sub_title in enumerate(
                    ["المشاركة", "الغياب", "التحضير", "السلوك", "التحفيز"]
                ):
                    sub_c = all_rows_cells[1][current_col + idx]
                    _notes_format_cell(
                        sub_c,
                        sub_title,
                        bold=True,
                        font_size=sub_hdr_fs,
                        align=WD_ALIGN_PARAGRAPH.CENTER,
                        line_spacing=1.0,
                    )
                    set_cell_margins(sub_c, top=2, bottom=2, left=8, right=8)
                current_col += 5
                cell_act_tot = all_rows_cells[0][current_col].merge(
                    all_rows_cells[1][current_col]
                )
                _notes_format_cell(
                    cell_act_tot,
                    "نقطة\nالأنشطة",
                    bold=True,
                    font_size=min(9.0, max(7.5, font_size - 1.0)),
                    bg_color="F2F2F2",
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    line_spacing=1.0,
                )
                set_cell_margins(cell_act_tot, top=2, bottom=2, left=8, right=8)
                current_col += 1

            start_exam_col = current_col
            cell_exams = all_rows_cells[0][start_exam_col]
            for c in range(start_exam_col + 1, start_exam_col + num_exams):
                cell_exams.merge(all_rows_cells[0][c])
            _notes_format_cell(
                cell_exams,
                "الفروض",
                bold=True,
                font_size=font_size,
                align=WD_ALIGN_PARAGRAPH.CENTER,
                line_spacing=line_spacing,
            )
            for idx in range(num_exams):
                _notes_format_cell(
                    all_rows_cells[1][start_exam_col + idx],
                    f"ف {idx + 1}",
                    bold=True,
                    font_size=font_size,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    line_spacing=line_spacing,
                )

            avg_col = start_exam_col + num_exams
            _notes_format_cell(
                all_rows_cells[0][avg_col].merge(all_rows_cells[1][avg_col]),
                "معدل\nالدورة",
                bold=True,
                font_size=font_size,
                bg_color="F2F2F2",
                align=WD_ALIGN_PARAGRAPH.CENTER,
                line_spacing=line_spacing,
            )
            notes_col = avg_col + 1
            _notes_format_cell(
                all_rows_cells[0][notes_col].merge(all_rows_cells[1][notes_col]),
                "ملاحظات",
                bold=True,
                font_size=font_size,
                bg_color="F2F2F2",
                align=WD_ALIGN_PARAGRAPH.CENTER,
                line_spacing=line_spacing,
            )

            for index, st in enumerate(students_data):
                r_cells = all_rows_cells[index + 2]
                # تلوين الصفوف بالتناوب (صف أبيض / صف رمادي فاتح)
                row_bg = "F3F4F6" if index % 2 == 1 else "FFFFFF"
                _notes_format_cell(
                    r_cells[0],
                    str(index + 1),
                    font_size=font_size,
                    bg_color=row_bg,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    line_spacing=line_spacing,
                )
                set_cell_margins(
                    r_cells[0],
                    top=padding_top_bottom,
                    bottom=padding_top_bottom,
                    left=30,
                    right=30,
                )
                _notes_format_cell(
                    r_cells[1],
                    st["name"],
                    font_size=font_size,
                    bg_color=row_bg,
                    align=WD_ALIGN_PARAGRAPH.RIGHT,
                    line_spacing=line_spacing,
                )
                set_cell_margins(
                    r_cells[1],
                    top=padding_top_bottom,
                    bottom=padding_top_bottom,
                    left=60,
                    right=110,
                )
                c_i = 2
                if has_activities:
                    for _ in range(6):
                        _notes_format_cell(
                            r_cells[c_i],
                            "",
                            font_size=font_size,
                            bg_color=row_bg,
                            align=WD_ALIGN_PARAGRAPH.CENTER,
                            line_spacing=line_spacing,
                        )
                        set_cell_margins(
                            r_cells[c_i],
                            top=padding_top_bottom,
                            bottom=padding_top_bottom,
                            left=25,
                            right=25,
                        )
                        c_i += 1
                for e_i in range(num_exams):
                    score_val = st["scores"][e_i] if e_i < len(st["scores"]) else ""
                    _notes_format_cell(
                        r_cells[c_i],
                        score_val,
                        font_size=font_size,
                        bold=True,
                        bg_color=row_bg,
                        align=WD_ALIGN_PARAGRAPH.CENTER,
                        line_spacing=line_spacing,
                    )
                    set_cell_margins(
                        r_cells[c_i],
                        top=padding_top_bottom,
                        bottom=padding_top_bottom,
                        left=25,
                        right=25,
                    )
                    c_i += 1
                filled_scores = [x for x in st["scores"] if str(x).strip() != ""]
                avg_display = st["avg"] if len(filled_scores) > 1 else ""
                _notes_format_cell(
                    r_cells[avg_col],
                    avg_display,
                    font_size=font_size,
                    bold=True,
                    bg_color=row_bg,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    line_spacing=line_spacing,
                )
                set_cell_margins(
                    r_cells[avg_col],
                    top=padding_top_bottom,
                    bottom=padding_top_bottom,
                    left=25,
                    right=25,
                )
                _notes_format_cell(
                    r_cells[notes_col],
                    "",
                    font_size=font_size,
                    bg_color=row_bg,
                    align=WD_ALIGN_PARAGRAPH.CENTER,
                    line_spacing=line_spacing,
                )
                set_cell_margins(
                    r_cells[notes_col],
                    top=padding_top_bottom,
                    bottom=padding_top_bottom,
                    left=40,
                    right=60,
                )

            max_row_cm = min(0.68, max(0.30, 16.4 / max(1, student_count)))
            max_row_tw = int(round(max_row_cm * 566.929))
            for r_obj in table.rows[2:]:
                trPr_r = r_obj._tr.get_or_add_trPr()
                trH_r = OxmlElement("w:trHeight")
                trH_r.set(qn("w:val"), str(max_row_tw))
                trH_r.set(qn("w:hRule"), "exact")
                trPr_r.append(trH_r)

            sig_table = doc.add_table(rows=1, cols=2)
            sig_table.alignment = WD_TABLE_ALIGNMENT.CENTER
            sig_table.autofit = False
            _notes_remove_table_borders(sig_table)
            sig_tblPr = sig_table._tbl.tblPr
            sig_tblPr.append(parse_xml(f"<w:bidiVisual {nsdecls('w')}/>"))
            sig_tblPr.append(parse_xml(f'<w:tblLayout {nsdecls("w")} w:type="fixed"/>'))
            sig_tblPr.append(
                parse_xml(f'<w:tblW {nsdecls("w")} w:w="16384" w:type="dxa"/>')
            )
            old_sig_grid = sig_table._tbl.find(qn("w:tblGrid"))
            if old_sig_grid is not None:
                sig_table._tbl.remove(old_sig_grid)
            sig_grid = OxmlElement("w:tblGrid")
            for _ in range(2):
                gc = OxmlElement("w:gridCol")
                gc.set(qn("w:w"), "8192")
                sig_grid.append(gc)
            sig_tblPr.addnext(sig_grid)

            sig_table.cell(0, 0).width = Cm(14.45)
            sig_table.cell(0, 1).width = Cm(14.45)
            _notes_format_cell(
                sig_table.cell(0, 0),
                "اسم وتوقيع الأستاذ(ة):",
                bold=True,
                font_size=10.5,
                align=WD_ALIGN_PARAGRAPH.RIGHT,
                line_spacing=1.1,
            )
            _notes_format_cell(
                sig_table.cell(0, 1),
                "خاتم وتوقيع الحارس العام:",
                bold=True,
                font_size=10.5,
                align=WD_ALIGN_PARAGRAPH.LEFT,
                line_spacing=1.1,
            )
            set_cell_margins(sig_table.cell(0, 0), top=60, bottom=20, left=20, right=20)
            set_cell_margins(sig_table.cell(0, 1), top=60, bottom=20, left=20, right=20)

        docx_path = os.path.join(
            tempfile.gettempdir(), f"temp_notes_{os.getpid()}.docx"
        )
        doc.save(docx_path)
        convert_docx_to_pdf_safe(docx_path, output_pdf_path)
        if os.path.exists(docx_path):
            os.remove(docx_path)
        sys.stdout.write("SUCCESS\n")
        sys.stdout.flush()
    except Exception as e:
        sys.stderr.write(f"ERROR: {e!s}\n")
        sys.stderr.flush()
        sys.exit(1)


def run_background_prewarm(data):
    """توليد الوثائق وأوراق الغياب مسبقاً في الخلفية لتكون جاهزة فور الطلب"""
    import hashlib

    cache_dir = data.get("prewarm_dir")
    if not cache_dir:
        raw_sig = f"{data.get('school_name', '')}|{data.get('directorate', '')}|{len(data.get('students') or [])}|{len(data.get('timetable') or [])}"
        h = hashlib.md5(raw_sig.encode("utf-8")).hexdigest()[:12]
        cache_dir = os.path.join(
            os.environ.get("TEMP", os.getcwd()), "arjan_prewarm_cache", h
        )
    os.makedirs(cache_dir, exist_ok=True)

    now = datetime.now()
    this_mon = now - timedelta(days=now.weekday())
    this_mon_str = data.get("this_monday") or this_mon.strftime("%Y-%m-%d")
    next_mon_str = data.get("next_monday") or (this_mon + timedelta(days=7)).strftime(
        "%Y-%m-%d"
    )
    all_classes = data.get("selected_classes") or sorted(
        {
            str(s.get("class") or "").strip()
            for s in (data.get("students") or [])
            if str(s.get("class") or "").strip()
        }
    )
    students = data.get("students") or []
    cache_db_path = data.get("cache_db_path") or ""

    timetable_rows = data.get("timetable") or []
    for mon_str in (this_mon_str, next_mon_str):
        if all_classes:
            out_std = os.path.join(cache_dir, f"weekly_standard_{mon_str}.pdf")
            if not os.path.exists(out_std):
                try:
                    generate_standard_weekly_pdf(
                        mon_str,
                        all_classes,
                        out_std,
                        action="generate",
                        students_data=students,
                    )
                except Exception:
                    pass
            if timetable_rows:
                out_cus = os.path.join(cache_dir, f"weekly_custom_{mon_str}.pdf")
                if not os.path.exists(out_cus):
                    try:
                        generate_custom_weekly_pdf(
                            mon_str,
                            all_classes,
                            out_cus,
                            action="generate",
                            students_data=students,
                            timetable_data=timetable_rows,
                        )
                    except Exception:
                        pass

    blank_types = [
        "medical_check",
        "absence_notice",
        "non_attendance_notice",
        "interruption_notice",
        "strikeoff_notice",
        "ponctuality_notice",
        "good_behavior_notice",
        "disciplinary_report",
        "collective_educational_report",
        "zero_grade_report",
        "hospital_transfer_report",
        "attendance_list_sheet",
        "dropout_parent_consent",
        "support_compensation_minutes",
    ]
    for b_type in blank_types:
        out_b = os.path.join(cache_dir, f"blank_{b_type}.pdf")
        if not os.path.exists(out_b):
            try:
                generate_admin_document(
                    {
                        "action": b_type,
                        "is_blank": True,
                        "output_path": out_b,
                        "cache_db_path": cache_db_path,
                        "school_name": data.get("school_name"),
                        "directorate": data.get("directorate"),
                        "academy": data.get("academy"),
                        "school_year": data.get("school_year"),
                        "logo_prefs": data.get("logo_prefs") or {},
                    }
                )
            except Exception:
                pass

    with open(os.path.join(cache_dir, "ready.flag"), "w", encoding="utf-8") as f:
        f.write(datetime.now().isoformat())


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.stderr.write("ERROR: Missing JSON argument\n")
        sys.exit(1)

    if sys.argv[1] == "--prewarm-boot" and len(sys.argv) >= 3:
        cache_json = sys.argv[2]
        if os.path.exists(cache_json):
            with open(cache_json, "r", encoding="utf-8") as f:
                boot_data = json.load(f)
            boot_data["cache_db_path"] = cache_json
            run_background_prewarm(boot_data)
        sys.stdout.write("SUCCESS\n")
        sys.exit(0)

    json_file = sys.argv[1]
    with open(json_file, "r", encoding="utf-8") as f:
        data = json.load(f)

    action = data.get("action", "generate")

    if action == "prewarm_cache":
        run_background_prewarm(data)
        sys.stdout.write("SUCCESS\n")
        sys.exit(0)

    if action == "generate_admission_permit":
        generate_admission_permit(data)
        sys.exit(0)

    if action in ("teacher_notes_sheet", "teacher_gradebook"):
        generate_teacher_notes_docx_pdf(data)
        sys.exit(0)

    if action in (
        "disciplinary_report",
        "collective_educational_report",
        "zero_grade_report",
        "student_list_sheet",
        "medical_check",
        "absence_notice",
        "non_attendance_notice",
        "interruption_notice",
        "strikeoff_notice",
        "ponctuality_notice",
        "good_behavior_notice",
        "student_code_slips",
        "tuteur_code_slips",
        "support_compensation_minutes",
        "attendance_list_sheet",
        "dropout_parent_consent",
        "hospital_transfer_report",
        "ai_smart_report",
    ):
        generate_admin_document(data)
        sys.exit(0)

    generate_weekly_pdf(
        start_date_str=data.get("start_date"),
        selected_classes=data.get("selected_classes", []),
        output_pdf_path=data.get("output_path", "Toutes_les_Grilles_Absence.pdf"),
        action=action,
        template_type=data.get("template_type", "standard"),
        students_data=data.get("students"),
        timetable_data=data.get("timetable"),
        excel_file=data.get("excel_file", "ListEleve_FINAL.xlsx"),
        timetable_file=data.get("timetable_file", "LUNDI_timetable-pc.csv"),
        suspended_names=data.get("suspended_names"),
    )
