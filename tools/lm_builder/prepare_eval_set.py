import csv, re, random, sys
from pypinyin import lazy_pinyin, Style
D = sys.argv[1]; random.seed(20261208)
def waimai():
    for r in csv.DictReader(open(D+'/waimai_10k.csv', encoding='utf-8', errors='ignore')): yield r['review']
def hotel():
    for r in csv.DictReader(open(D+'/ChnSentiCorp_htl_all.csv', encoding='utf-8', errors='ignore')): yield r['review'] or ''
def lcqmc():
    for l in open(D+'/test.txt', encoding='utf-8', errors='ignore'):
        p = l.split('\t'); yield p[0]; yield p[1] if len(p) > 1 else ''
cjk = re.compile(r'[一-龥]+')
for name, gen in (('waimai', waimai), ('hotel', hotel), ('lcqmc', lcqmc)):
    seen = set()
    for text in gen():
        # 只取被标点/非汉字切开的完整分句
        for m in cjk.finditer(text):
            s = m.group()
            if 2 <= len(s) <= 12: seen.add(s)
    items = sorted(seen); random.shuffle(items); items = items[:2000]
    with open(name + '.tsv', 'w', encoding='utf-8') as f:
        for s in items:
            py = lazy_pinyin(s, style=Style.NORMAL, v_to_u=False)
            py = [p.replace('ü', 'v') for p in py]
            if len(py) != len(s) or not all(p.isascii() and p.isalpha() for p in py): continue
            f.write(s + '\t' + ' '.join(py) + '\n')
    print(name, len(seen), 'unique clauses')
