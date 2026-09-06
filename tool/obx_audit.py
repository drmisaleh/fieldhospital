import re, sys
from pathlib import Path

def bodies(text):
    """Yield (offset, body) for every Obx( ... ) with balanced parens."""
    for m in re.finditer(r'\bObx\s*\(', text):
        i = m.end() - 1
        depth = 0
        for j in range(i, len(text)):
            c = text[j]
            if c == '(':
                depth += 1
            elif c == ')':
                depth -= 1
                if depth == 0:
                    yield m.start(), text[i + 1:j]
                    break

# Reads that register a dependency with Get.
VALUE = re.compile(r'\.value\b')
# RxList/RxSet reads: iteration, length, isEmpty, indexing on a likely-Rx name.
COLLECTION = re.compile(
    r'\.(isEmpty|isNotEmpty|length|first|last|toList|where|map|any|every|firstWhereOrNull|indexWhere|contains)\b'
    r'|for\s*\(\s*final\s+\w+\s+in\s+'
)
# The shape that throws: the only read is behind a null-safe access.
NULLSAFE_VALUE = re.compile(r'\?\.\s*[\w.]*\bvalue\b|\?\.\w+\s*\?\?')

rows = []
for path in sorted(Path('lib').rglob('*.dart')):
    text = path.read_text()
    for off, body in bodies(text):
        line = text[:off].count('\n') + 1
        has_value = bool(VALUE.search(body))
        has_coll = bool(COLLECTION.search(body))
        nullsafe = bool(NULLSAFE_VALUE.search(body))
        # Every .value read is behind a ?. -> can short-circuit to no read.
        only_nullsafe = has_value and nullsafe and len(
            [m for m in VALUE.finditer(body)]
        ) == len([m for m in re.finditer(r'\?\.\s*[\w.]*\bvalue\b', body)])

        if not has_value and not has_coll:
            verdict = 'NO-READ'
        elif only_nullsafe:
            verdict = 'NULLSAFE-ONLY'
        elif nullsafe and not has_coll:
            verdict = 'MIXED-NULLSAFE'
        else:
            continue
        rows.append((verdict, f'{path}:{line}', body.strip().replace('\n', ' ')[:110]))

for verdict in ('NO-READ', 'NULLSAFE-ONLY', 'MIXED-NULLSAFE'):
    hits = [r for r in rows if r[0] == verdict]
    print(f'\n===== {verdict}  ({len(hits)}) =====')
    for _, loc, snippet in hits:
        print(f'{loc}\n    {snippet}')
