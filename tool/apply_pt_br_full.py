#!/usr/bin/env python3
"""Wrap remaining Chinese UI literals with tr() for pt-BR.

Run from the repository root: python3 tool/apply_pt_br_full.py
Data/parser/database files are excluded; comparison, map-key, regex
and parameter-default literals are left untouched. Interpolated
strings become tr('template {0}', [args]).
"""
import re
CJK=re.compile(r'[\u3400-\u9fff\uf900-\ufaff]')

def scan_strings(src):
    """Yield dicts for string literals: start,end,raw,segments=[('text',decoded)|('expr',source)], quote"""
    i=0; n=len(src)
    while i<n:
        c=src[i]
        # comments
        if src.startswith('//',i):
            j=src.find('\n',i); i=n if j<0 else j; continue
        if src.startswith('/*',i):
            depth=1; i+=2
            while i<n and depth:
                if src.startswith('/*',i): depth+=1; i+=2
                elif src.startswith('*/',i): depth-=1; i+=2
                else: i+=1
            continue
        raw=False; start=i
        if c=='r' and i+1<n and src[i+1] in '\'"':
            # ensure r not part of identifier
            if i==0 or not (src[i-1].isalnum() or src[i-1] in '_$'):
                raw=True; i+=1; c=src[i]
        if c in '\'"':
            q=c
            triple=src.startswith(q*3,i)
            i+= 3 if triple else 1
            segs=[]; buf=[]
            def flush():
                if buf: segs.append(('text',''.join(buf))); buf.clear()
            while i<n:
                if triple and src.startswith(q*3,i):
                    i+=3; break
                if not triple and src[i]==q:
                    i+=1; break
                ch=src[i]
                if not raw and ch=='\\' and i+1<n:
                    esc=src[i+1]
                    mp={'n':'\n','t':'\t','r':'\r','b':'\b','f':'\f','v':'\v'}
                    if esc in mp: buf.append(mp[esc]); i+=2
                    elif esc=='u':
                        if i+2<n and src[i+2]=='{':
                            j=src.find('}',i+3); buf.append(chr(int(src[i+3:j],16))); i=j+1
                        else:
                            buf.append(chr(int(src[i+2:i+6],16))); i+=6
                    elif esc=='x':
                        buf.append(chr(int(src[i+2:i+4],16))); i+=4
                    else:
                        buf.append(esc); i+=2
                    continue
                if not raw and ch=='$' and i+1<n and (src[i+1]=='{' or src[i+1].isalpha() or src[i+1]=='_'):
                    flush()
                    if src[i+1]=='{':
                        depth=1; j=i+2
                        while j<n and depth:
                            if src.startswith('//',j):
                                k=src.find('\n',j); j=n if k<0 else k; continue
                            if src[j] in '\'"' or (src[j]=='r' and j+1<n and src[j+1] in '\'"'):
                                # skip nested string
                                sub=list(scan_strings(src[j:]))
                                if sub: j+=sub[0]['end']; continue
                            if src[j]=='{': depth+=1
                            elif src[j]=='}':
                                depth-=1
                                if depth==0: break
                            j+=1
                        segs.append(('expr',src[i+2:j])); i=j+1
                    else:
                        j=i+1
                        while j<n and (src[j].isalnum() or src[j]=='_'): j+=1
                        segs.append(('expr',src[i+1:j])); i=j
                    continue
                buf.append(ch); i+=1
            flush()
            yield {'start':start,'end':i,'raw':raw,'segments':segs,'quote':q,'triple':triple}
            continue
        i+=1

def template_of(lit):
    parts=[]; args=[]
    for kind,val in lit['segments']:
        if kind=='text': parts.append(val)
        else:
            parts.append('{%d}'%len(args)); args.append(val)
    return ''.join(parts),args

def dart_str(s):
    return "'"+s.replace('\\','\\\\').replace("'","\\'").replace('$','\\$').replace('\n','\\n').replace('\r','\\r').replace('\t','\\t')+"'"

import os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXCLUDE_FILES = {
 'lib/l10n/app_localizations.dart',
 'lib/features/weather/data/china_cities_data.dart',
 'lib/features/finance/application/bill_csv_parser.dart',
 'lib/features/finance/application/pdf_bill_parser.dart',
 'lib/features/finance/application/bill_import_service.dart',
 'lib/features/matches/domain/match_text_parser.dart',
 'lib/features/matches/application/match_file_codecs.dart',
 'lib/features/parcel/domain/parcel_text_parser.dart',
 'lib/features/life_records/data/lunar_date_helper.dart',
 'lib/features/lifecycle_guide/application/medication_food_interaction_service.dart',
 'lib/features/lifecycle_guide/application/family_checkup_service.dart',
 'lib/features/library/data/saved_item_repository.dart',
}
EXCLUDE_DIRS = ('lib/core/database/', 'lib/core/backup/')
IMPORT = "import 'package:lifehub/l10n/app_localizations.dart';"

def included(rel):
    return rel not in EXCLUDE_FILES and not rel.startswith(EXCLUDE_DIRS) and not rel.endswith('.g.dart')

def context_skip(src, lit):
    before = src[max(0, lit['start']-60):lit['start']]
    after = src[lit['end']:lit['end']+10]
    b = before.rstrip()
    if b.endswith('tr('): return True
    if re.search(r'(==|!=)\s*$', b): return True
    if re.search(r'\b(equals|contains|startsWith|endsWith|indexOf|RegExp|getString|setString|getBool|setBool|getInt|setInt|remove)\s*\(\s*$', b): return True
    if re.search(r'\bcase\s*$', b): return True
    if re.search(r'this\.\w+\s*=\s*$', b): return True  # parameter default must stay const
    if after.lstrip().startswith(':') and (b.endswith('{') or b.endswith(',')): return True
    return False

def transform_expr(expr):
    """Wrap Chinese literals inside an interpolation expression."""
    lits = [l for l in scan_strings(expr)]
    out = expr
    for lit in reversed(lits):
        t, args = template_of(lit)
        if not CJK.search(t) or context_skip(expr, lit):
            continue
        out = out[:lit['start']] + wrap(t, args) + out[lit['end']:]
    return out

def wrap(t, args):
    if not args:
        return f"tr({dart_str(t)})"
    arg_src = ', '.join(transform_expr(a) for a in args)
    return f"tr({dart_str(t)}, [{arg_src}])"

def transform(src):
    lits = list(scan_strings(src))
    edits = []
    for idx, lit in enumerate(lits):
        t, args = template_of(lit)
        if not CJK.search(t) or context_skip(src, lit):
            continue
        replacement = wrap(t, args)
        # adjacent string literal follows -> need explicit concatenation
        if idx + 1 < len(lits):
            between = src[lit['end']:lits[idx+1]['start']]
            if between.strip() == '':
                replacement += ' +'
        # adjacent previous literal that was not wrapped (e.g. non-Chinese) -> prepend +
        if idx > 0:
            between = src[lits[idx-1]['end']:lit['start']]
            if between.strip() == '':
                pt, _ = template_of(lits[idx-1])
                if not CJK.search(pt) or context_skip(src, lits[idx-1]):
                    replacement = '+ ' + replacement
        edits.append((lit['start'], lit['end'], replacement))
    out = src
    for s, e, r in reversed(edits):
        out = out[:s] + r + out[e:]
    return out, len(edits)

def fix_const(src):
    """Drop/convert const where its span contains tr(."""
    # declarations: (static )const Type? name = ...;  -> final
    # constructor/list/map const -> remove
    spans = []
    for m in re.finditer(r'\bconst\s+', src):
        start, end = m.span()
        # find span end: first ; at depth 0, or closing bracket matching first opener
        j = end; depth = 0; k = j; seen_open = False
        while k < len(src):
            ch = src[k]
            if ch in '([{':
                depth += 1; seen_open = True
            elif ch in ')]}':
                if depth == 0:
                    break
                depth -= 1
                if seen_open and depth == 0:
                    # continue a bit: could be const Foo(...).bar or const [...] as arg; stop here
                    k += 1
                    break
            elif ch == ';' and depth == 0:
                break
            elif ch == ',' and depth == 0 and not seen_open:
                break
            k += 1
        span = src[end:k]
        if 'tr(' not in span:
            continue
        # declaration? const <ident> = or const <Type> <ident> = (before any '(')
        decl = re.match(r'([\w<>\?,\s]+?)\s*=', span)
        if decl and '(' not in decl.group(1) and '[' not in decl.group(1):
            spans.append((start, end, 'final '))
        else:
            spans.append((start, end, ''))
    out = src
    for s, e, r in reversed(spans):
        out = out[:s] + r + out[e:]
    return out, len(spans)

def main():
    total = 0; touched = []
    for dp, _, fns in os.walk(os.path.join(ROOT, 'lib')):
        for fn in sorted(fns):
            if not fn.endswith('.dart'):
                continue
            p = os.path.join(dp, fn); rel = os.path.relpath(p, ROOT)
            if not included(rel):
                continue
            src = open(p, encoding='utf-8').read()
            out, n = transform(src)
            if n == 0:
                continue
            out, nc = fix_const(out)
            if IMPORT not in out and 'l10n/app_localizations' not in out:
                lines = out.splitlines(keepends=True)
                imports = [i for i, l in enumerate(lines) if l.startswith('import ')]
                if imports:
                    lines.insert(max(imports) + 1, IMPORT + '\n')
                else:
                    lines.insert(0, IMPORT + '\n')
                out = ''.join(lines)
            open(p, 'w', encoding='utf-8').write(out)
            total += n; touched.append((rel, n, nc))
    for rel, n, nc in touched:
        print(rel, n, 'const-fixed', nc)
    print('TOTAL wrapped', total, 'files', len(touched))

if __name__ == '__main__':
    main()
