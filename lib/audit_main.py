``python
import re
from pathlib import Path

CLASS_RE = re.compile(r'^\s*(?:abstract\s+)?class\s+(\w+)\b')
FUNC_RE = re.compile(r'^(?:Future<[^>]+>|List<[^>]*>|Map<[^>]*>|Widget|String|bool|int|double|void|dynamic)\s+(\w+)\s*\(')
METHOD_RE = re.compile(r'^\s{2}(?:@override\s+)?(?:static\s+)?(?:Future<[^>]*>|List<[^>]*>|Map<[^>]*>|Widget|String|bool|int|double|void|dynamic|DateTime\??)\s+(\w+)\s*\(')

def parse_dart(path: str):
    lines = Path(path).read_text(encoding='utf-8').splitlines()
    classes = []
    top_funcs = []
    methods_by_class = {}
    current_class = None
    brace_depth = 0
    class_start = None
    class_depth = None

    for i, line in enumerate(lines, start=1):
        stripped = line.strip()
        if stripped.startswith('//'):
            continue

        if current_class is None:
            cm = CLASS_RE.match(line)
            if cm:
                current_class = cm.group(1)
                class_start = i
                class_depth = brace_depth
                methods_by_class[current_class] = set()
            elif brace_depth == 0:
                fm = FUNC_RE.match(line)
                if fm and fm.group(1) not in ('if', 'for', 'while', 'switch', 'return'):
                    top_funcs.append((fm.group(1), i))
        else:
            if brace_depth == class_depth + 1:
                mm = METHOD_RE.match(line)
                if mm and mm.group(1) not in ('if', 'for', 'while', 'switch', 'return'):
                    methods_by_class[current_class].add(mm.group(1))

        clean = re.sub(r"'[^'\\]*(?:\\.[^'\\]*)*'|\"[^\"\\]*(?:\\.[^\"\\]*)*\"", "", line)
        clean = clean.split('//')[0]
        brace_depth += clean.count('{') - clean.count('}')

        if current_class is not None and brace_depth <= class_depth and '{' in ''.join(lines[class_start-1:i]):
            classes.append((current_class, class_start, i))
            current_class = None
            class_start = None
            class_depth = None

    return classes, top_funcs, methods_by_class

old_cls, old_fn, old_m = parse_dart('main_OLD.txt')
new_cls, new_fn, new_m = parse_dart('main_NEW.txt')

print("=== الكلاسات المفقودة من NEW ===")
old_cls_names = {c[0] for c in old_cls}
new_cls_names = {c[0] for c in new_cls}
print(sorted(old_cls_names - new_cls_names) or "لا يوجد")

print("\n=== الدوال العليا المفقودة من NEW ===")
old_fn_names = {f[0] for f in old_fn}
new_fn_names = {f[0] for f in new_fn}
print(sorted(old_fn_names - new_fn_names) or "لا يوجد")

print("\n=== الدوال الداخلية (Methods) المفقودة من NEW ===")
for cname in sorted(old_cls_names & new_cls_names):
    diff = sorted(old_m.get(cname, set()) - new_m.get(cname, set()))
    if diff:
        print(f"  {cname}: {diff}")

print("\n=== خريطة الكلاسات في main_NEW.txt (السطر البداية - النهاية) ===")
print(f"| # | الكلاس | بداية السطر | نهاية السطر | عدد الأسطر |")
print(f"|---|--------|-------------|-------------|------------|")
for idx, (cname, s, e) in enumerate(new_cls, 1):
    print(f"| {idx} | `{cname}` | {s} | {e} | {e - s + 1} |")
```