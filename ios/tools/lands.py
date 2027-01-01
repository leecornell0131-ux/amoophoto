"""도시마다 나라를 붙인다. places.py가 만든 표에 덧붙인다.
python3 -I lands.py places.json countries-50m.json codes.json ko.json
countries-50m: npm world-atlas (Natural Earth, 퍼블릭 도메인), codes와 ko: npm i18n-iso-countries (MIT)
"""
import json, math, sys

table, atlas, codes, words = (json.load(open(p)) for p in sys.argv[1:5])
ko = {k: v[0] if isinstance(v, list) else v for k, v in words['countries'].items()}
ko.update({'US': '미국', 'GB': '영국', 'KR': '대한민국', 'KP': '북한', 'CN': '중국', 'TW': '대만', 'HK': '홍콩', 'MO': '마카오', 'RU': '러시아', 'VN': '베트남', 'LA': '라오스', 'CZ': '체코', 'VA': '바티칸', 'AQ': '남극', 'ET': '에티오피아', 'GL': '그린란드'})
numeric = {row[2]: row[0] for row in codes}
sx, sy = atlas['transform']['scale']
tx, ty = atlas['transform']['translate']
arcs = []
for arc in atlas['arcs']:
    x = y = 0
    line = []
    for dx, dy in arc:
        x += dx
        y += dy
        line.append((x * sx + tx, y * sy + ty))
    arcs.append(line)
def ring(ids):
    out = []
    for i in ids:
        part = arcs[i] if i >= 0 else arcs[~i][::-1]
        out += part[1:] if out else part
    return out
shapes = []
for g in atlas['objects']['countries']['geometries']:
    name = ko.get(numeric.get(str(g.get('id', '')).zfill(3), ''))
    if not name or g['type'] is None:
        continue
    for poly in g['arcs'] if g['type'] == 'MultiPolygon' else [g['arcs']]:
        # 날짜 변경선을 지나는 땅(러시아 동쪽 끝, 피지)은 끊지 않고 이어 그린다. 안 그러면 같은 위도의 온 세상이 그 나라가 된다.
        line, last, turn = [], None, 0
        for x, y in ring(poly[0]):
            if last is not None and abs(x - last) > 180:
                turn += 360 if x < last else -360
            last = x
            line.append((x + turn, y))
        xs, ys = [p[0] for p in line], [p[1] for p in line]
        shapes.append((name, (min(xs), min(ys), max(xs), max(ys)), line))
def inside(line, x, y):
    hit, j = False, len(line) - 1
    for i, (xi, yi) in enumerate(line):
        xj, yj = line[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            hit = not hit
        j = i
    return hit
def land(lat, lon):
    for name, (w, s, e, n), line in shapes:
        for x in (lon, lon + 360, lon - 360):
            if w <= x <= e and s <= lat <= n and inside(line, x, lat):
                return name
    best, least = None, 3.0  # 해안선을 줄여 그려 바다에 걸린 도시는 가장 가까운 나라로 본다.
    for name, (w, s, e, n), line in shapes:
        for at in (lon, lon + 360, lon - 360):
            if w - least <= at <= e + least and s - least <= lat <= n + least:
                d = min(math.hypot((x - at) * math.cos(math.radians(lat)), y - lat) for x, y in line)
                if d < least:
                    best, least = name, d
    return best
found = [land(row[1] / 1000, row[2] / 1000) for row in table['cities']]
names = sorted({f for f in found if f})
table['lands'] = names
table['cities'] = [row[:4] + [names.index(f) if f else -1] for row, f in zip(table['cities'], found)]
json.dump(table, open(sys.argv[1], 'w'), ensure_ascii=False, separators=(',', ':'))
print(len(names), 'lands,', sum(f is None for f in found), 'unknown')
for want in ['도쿄', '오사카', '파리', '다낭', '뉴욕', '타이베이', '홍콩', '런던', '방콕', '싱가포르', '괌', '호놀룰루', '후쿠오카']:
    print(want, [f for row, f in zip(table['cities'], found) if row[0] == want])
