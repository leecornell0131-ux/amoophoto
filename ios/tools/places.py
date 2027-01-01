"""위치를 지역 이름으로 바꾸는 표를 만든다. 앱은 이 표만 보므로 위치를 밖으로 보내지 않는다.
python3 -I places.py 시군구.json 세계도시.geojson 결과.json
시군구: southkorea-maps의 kostat/2013 skorea_municipalities_geo_simple.json (통계청, 공유와 변경 자유)
세계도시: Natural Earth ne_10m_populated_places (퍼블릭 도메인)
"""
import json, re, sys

METRO = {'11': '서울', '21': '부산', '22': '대구', '23': '인천', '24': '광주', '25': '대전', '26': '울산', '29': '세종', '39': '제주'}
areas = {}
for f in json.load(open(sys.argv[1]))['features']:
    p, g = f['properties'], f['geometry']
    code, name = p['code'], p['name']
    if code[:2] in METRO:
        name = METRO[code[:2]]
    else:
        name = re.match(r'(.+?)[시군](?=$|.+구$)', name).group(1)
        name = {'청원': '청주'}.get(name, name)
        if name in ('광주', '고성'):
            name += {'31': '(경기)', '32': '(강원)', '38': '(경남)'}[code[:2]]
    polys = g['coordinates'] if g['type'] == 'MultiPolygon' else [g['coordinates']]
    for poly in polys:
        flat = []
        for lon, lat in poly[0]:
            q = [round(lon * 1000), round(lat * 1000)]
            if flat[-2:] != q:
                flat += q
        if len(flat) >= 8:
            areas.setdefault(name, []).append(flat)
cities = []
for f in json.load(open(sys.argv[2]))['features']:
    p = f['properties']
    lon, lat = f['geometry']['coordinates']
    if p['ADM0_A3'] != 'KOR' and p['NAME_KO']:
        cities.append([re.sub(r'(?<=..)시$', '', p['NAME_KO']), round(lat * 1000), round(lon * 1000), int(p['POP_MAX'])])
json.dump({'areas': [[k, v] for k, v in areas.items()], 'cities': cities}, open(sys.argv[3], 'w'), ensure_ascii=False, separators=(',', ':'))
print(len(areas), len(cities), sorted(areas))
