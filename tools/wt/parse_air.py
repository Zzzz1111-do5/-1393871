# Parse War Thunder wiki unit pages (downloaded HTML) into a compact text summary + JSON.
import re, html, json, sys, os, glob

def lines_of(path):
    s = open(path, encoding='utf-8', errors='ignore').read()
    t = re.sub(r'<script.*?</script>|<style.*?</style>', ' ', s, flags=re.S)
    t = html.unescape(re.sub(r'<[^>]+>', '\n', t))
    return [l.strip() for l in t.split('\n') if l.strip()]

def parse(path):
    L = lines_of(path)
    d = {'id': os.path.basename(path)[:-5]}
    def idx(name, start=0):
        for i in range(start, len(L)):
            if L[i] == name:
                return i
        return -1
    # title
    for i, l in enumerate(L):
        if l.endswith('| War Thunder Wiki'):
            d['title'] = l.split('|')[0].strip(); break
    g = idx('General characteristics')
    feats = []
    if g >= 0:
        for l in L[g + 1:g + 40]:
            if l in ('Crew', 'Engine', 'Weight:', 'Offensive armament', 'Suspended armament'):
                break
            feats.append(l)
    d['features'] = feats
    # guns: sections between 'Offensive armament' and 'Suspended armament' (and 'Defensive armament')
    guns = []
    for sec in ('Offensive armament', 'Defensive armament'):
        o = idx(sec)
        if o < 0:
            continue
        j = o + 1
        cur = None
        while j < len(L) and L[j] not in ('Suspended armament', 'Economy', 'Defensive armament', 'Offensive armament') or (j == o):
            l = L[j]
            if re.search(r'(cannon|machine gun|minigun|gun|launcher|turret)', l) and (j + 1 < len(L)) and L[j + 1] in ('Ammunition', 'Turret Rotation Speed') or (re.match(r'^(\d+ × )?[\d.]+ mm ', l) and not l.startswith('Armor')):
                cur = {'name': l, 'sec': sec, 'raw': []}
                guns.append(cur)
            elif cur is not None:
                cur['raw'].append(l)
            j += 1
            if j - o > 400:
                break
    for gn in guns:
        r = gn['raw']
        def after(k):
            return r[r.index(k) + 1] if k in r else None
        gn['ammo'] = after('Ammunition')
        gn['rate'] = after('Fire rate')
        gn['burst'] = after('One-second Burst Mass')
        # belts
        belts = []
        if 'Belt filling' in r:
            k = r.index('Belt filling')
            # header then distances until first belt name
            m = k + 1
            while m < len(r) and (r[m].startswith('Armor penetration') or re.match(r'^\d+ m$', r[m])):
                m += 1
            cur = []
            while m < len(r):
                cur.append(r[m]); m += 1
            # group: name, filling, 6 numbers
            i2 = 0
            while i2 + 2 < len(cur):
                name, fill = cur[i2], cur[i2 + 1]
                nums = []
                j2 = i2 + 2
                while j2 < len(cur) and re.match(r'^\d+$', cur[j2]) and len(nums) < 6:
                    nums.append(int(cur[j2])); j2 += 1
                if not nums:
                    break
                belts.append({'name': name, 'fill': fill, 'pen': nums})
                i2 = j2
        gn['belts'] = belts
        gn['raw'] = gn['raw'][:14]
    d['guns'] = guns
    s = idx('List of available weapons')
    susp = []
    if s >= 0:
        j = s + 1
        while j < len(L) and L[j] != 'Economy':
            susp.append(L[j]); j += 1
    # compact: join tokens "n ×", name, weight
    items = []
    k = 0
    toks = [x for x in susp if x not in ('Name', 'Weight', 'Slot')]
    while k < len(toks):
        if re.match(r'^\d+ ×$', toks[k]) and k + 2 < len(toks):
            items.append('%s %s' % (toks[k], toks[k + 1])); k += 3
        elif k + 1 < len(toks) and re.search(r'kg$', toks[k + 1]):
            items.append(toks[k]); k += 2
        else:
            k += 1
    d['stores'] = items
    return d

if __name__ == '__main__':
    out = {}
    for p in sorted(glob.glob(os.path.join(sys.argv[1], '*.html'))):
        if os.path.basename(p).startswith('idx_'):
            continue
        d = parse(p)
        out[d['id']] = d
    json.dump(out, open(sys.argv[2], 'w'), ensure_ascii=False, indent=1)
    only = sys.argv[3].split(',') if len(sys.argv) > 3 else None
    for k, d in out.items():
        if only and k not in only:
            continue
        print('==', k, '|', d.get('title'))
        print('  feats:', ' ; '.join(d['features']))
        for g in d['guns']:
            print('  gun:', g['name'], '| ammo', g['ammo'], '| rate', g['rate'], '| burst', g['burst'])
            for b in g['belts']:
                print('     belt', b['name'], '|', b['fill'], '|', b['pen'])
        print('  stores:', ' ; '.join(d['stores'])[:600])
