# Parse War Thunder wiki ground-vehicle pages into structured data.
import re, html, glob, os, json, sys
def lines_of(path):
    s = open(path, encoding='utf-8', errors='ignore').read()
    t = re.sub(r'<script.*?</script>|<style.*?</style>', ' ', s, flags=re.S)
    t = html.unescape(re.sub(r'<[^>]+>', '\n', t))
    return [l.strip() for l in t.split('\n') if l.strip()]
SECTIONS = ['Survivability and armour', 'Support systems', 'Mobility', 'Optics', 'Armaments', 'Economy']
def parse(path):
    L = lines_of(path)
    d = {'id': os.path.basename(path)[:-5]}
    d['title'] = next((l.split('|')[0].strip() for l in L if l.endswith('| War Thunder Wiki')), '?')
    idx = {}
    for i, l in enumerate(L):
        if l in SECTIONS and l not in idx:
            idx[l] = i
    def sec(name):
        if name not in idx: return []
        a = idx[name] + 1
        b = min([v for k, v in idx.items() if v > idx[name]] + [len(L)])
        return L[a:b]
    sv = sec('Survivability and armour')
    feats = []
    for l in sv:
        if l == 'Armour': break
        feats.append(l)
    d['armorFeat'] = feats
    def after(lst, key, n=1):
        if key in lst:
            i = lst.index(key)
            return lst[i + 1:i + 1 + n]
        return None
    d['hull'] = after(sv, 'Hull'); d['turret'] = after(sv, 'Turret'); d['crew'] = after(sv, 'Crew')
    d['support'] = sec('Support systems')
    mb = sec('Mobility')
    d['fwd'] = after(mb, 'Forward', 2); d['back'] = after(mb, 'Backward', 2); d['hp'] = after(mb, 'Engine power', 4); d['weight'] = after(mb, 'Weight', 1)
    op = sec('Optics')
    d['lrf'] = 'Laser rangefinder' in op
    d['zoom'] = after(op, 'Optics zoom', 3)
    d['optdev'] = after(op, 'Optical device', 3)
    ar = sec('Armaments')
    d['gun'] = ar[0] if ar else None
    d['stab'] = next((l for l in ar[:6] if 'stabilizer' in l.lower()), None)
    d['autoloader'] = 'Autoloader' in ar[:8]
    d['ammo'] = after(ar, 'Ammunition', 1)
    d['reload'] = after(ar, 'Reload', 3)
    d['vert'] = after(ar, 'Vertical guidance', 1)
    if 'Horizontal' in ar:
        i = ar.index('Horizontal'); d['trav'] = ar[i + 1:i + 5]
    if 'Vertical' in ar:
        i = ar.index('Vertical'); d['elevV'] = ar[i + 1:i + 5]
    # ammunition table of the first gun
    shells = []
    if 'Available ammunition' in ar:
        i = ar.index('Available ammunition')
        j = i
        while j < len(ar) and not re.match(r'^2000 m$', ar[j]): j += 1
        j += 1
        while j + 7 < len(ar):
            nm, ty = ar[j], ar[j + 1]
            nums = ar[j + 2:j + 8]
            if all(re.match(r'^\d+$', x) for x in nums):
                shells.append([nm, ty] + [int(x) for x in nums]); j += 8
            else:
                break
    d['shells'] = shells
    # other weapons: lines that look like weapon names after first gun
    d['weapons'] = [l for l in ar if re.match(r'^(\d+ × )?[\d.]+ mm .+', l) or 'ATGM' in l and 'launcher' in l.lower() or re.search(r'missile|launcher', l, re.I) and len(l) < 60][:10]
    return d
if __name__ == '__main__':
    out = {}
    for p in sorted(glob.glob(os.path.join(sys.argv[1], '*.html'))):
        d = parse(p); out[d['id']] = d
    json.dump(out, open(sys.argv[2], 'w'), ensure_ascii=False, indent=1)
    for k, d in out.items():
        print('%-24s %-16s armor[%s] support[%s] lrf=%s zoom=%s opt=%s' % (k, d['title'][:16], ','.join(d['armorFeat']), ','.join(d['support']), d['lrf'], d['zoom'], d['optdev']))
