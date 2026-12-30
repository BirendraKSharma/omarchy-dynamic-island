"""Japan Meteorological Agency radar, point nowcast and warnings, using only Python's standard library.

Commands (all print one JSON object):
  radar LAT LON WIDTH HEIGHT ZOOM   GSI basemap + JMA high-resolution nowcast frames around a point
  nowcast LAT LON                   rain intensity at the point: latest observation + 60-minute forecast
  warnings LAT LON                  JMA warnings/advisories in effect for the municipality at the point

The JMA endpoints are the undocumented data behind jma.go.jp/bosai; they may change without notice,
so every failure is reported as {"error": ...} and the panel keeps its last good data.
"""
import calendar
import concurrent.futures
import hashlib
import json
import math
import os
import re
import struct
import sys
import time
import urllib.request
import zlib
from http.client import HTTPException
from pathlib import Path

CACHE = Path(os.environ.get('XDG_CACHE_HOME', str(Path.home()/'.cache'))) / 'omarchy-weather-jma'
USER_AGENT = 'OmarchyWeatherStation/2.0 (+https://github.com/HakataMike/omarchy-weather-japan)'
BOSAI = 'https://www.jma.go.jp/bosai'
NOWC = BOSAI + '/jmatile/data/nowc'
GSI_TILE = 'https://cyberjapandata.gsi.go.jp/xyz/pale/{z}/{x}/{y}.png'
GSI_REVERSE = 'https://mreversegeocoder.gsi.go.jp/reverse-geocoder/LonLatToAddress?lat={lat:.5f}&lon={lon:.5f}'
# Approximate extent of the JMA nowcast grid.
JAPAN = (20.0, 48.0, 118.0, 150.0)
# hrpns palette, lowest to highest: <1, 1-5, 5-10, 10-20, 20-30, 30-50, 50-80, 80+ mm/h.
PALETTE = [(242, 242, 255), (160, 210, 255), (33, 140, 255), (0, 65, 255),
           (250, 245, 0), (255, 153, 0), (255, 40, 0), (180, 0, 104)]
STAMP = re.compile(r'\d{14}')
PNG_SIGNATURE = b'\x89PNG\r\n\x1a\n'
# JMA and GSI tiles are 256 px square; anything far larger is not a map tile.
MAX_PNG_SIDE = 1024

# Warning codes from the JMA warning page (2026 system). Flood (氾濫) warnings are river-specific and not included.
ELEMENTS = {
    'rain': ('大雨', 'Heavy Rain', True), 'landslide': ('土砂災害', 'Landslide', True),
    'tide': ('高潮', 'Storm Surge', True), 'wind': (None, None, False), 'wind_snow': (None, None, False),
    'snow': ('大雪', 'Heavy Snow', False), 'wave': ('波浪', 'High Wave', False), 'thunder': ('雷', 'Thunderstorm', False),
    'snow_melting': ('融雪', 'Snow Melting', False), 'fog': ('濃霧', 'Dense Fog', False), 'dry': ('乾燥', 'Dry Air', False),
    'avalanche': ('なだれ', 'Avalanche', False), 'cold': ('低温', 'Low Temperature', False), 'frost': ('霜', 'Frost', False),
    'ice_accretion': ('着氷', 'Ice Accretion', False), 'snow_accretion': ('着雪', 'Snow Accretion', False),
}
WIND_NAMES = {'wind': {20: ('強風', 'Gale'), 30: ('暴風', 'Storm'), 50: ('暴風', 'Storm')},
              'wind_snow': {20: ('風雪', 'Gale and Snow'), 30: ('暴風雪', 'Snowstorm'), 50: ('暴風雪', 'Snowstorm')}}
CODES = {
    '10': ('rain', 20), '03': ('rain', 30), '43': ('rain', 40), '33': ('rain', 50),
    '29': ('landslide', 20), '09': ('landslide', 30), '49': ('landslide', 40), '39': ('landslide', 50),
    '19': ('tide', 20), '08': ('tide', 30), '48': ('tide', 40), '38': ('tide', 50),
    '15': ('wind', 20), '05': ('wind', 30), '35': ('wind', 50),
    '13': ('wind_snow', 20), '02': ('wind_snow', 30), '32': ('wind_snow', 50),
    '12': ('snow', 20), '06': ('snow', 30), '36': ('snow', 50),
    '16': ('wave', 20), '07': ('wave', 30), '37': ('wave', 50),
    '14': ('thunder', 20), '17': ('snow_melting', 20), '20': ('fog', 20), '21': ('dry', 20), '22': ('avalanche', 20),
    '23': ('cold', 20), '24': ('frost', 20), '25': ('ice_accretion', 20), '26': ('snow_accretion', 20),
}
SEVERITY = {20: ('advisory', '注意報', 'Advisory'), 30: ('warning', '警報', 'Warning'),
            40: ('urgent', '危険警報', 'Urgent Warning'), 50: ('emergency', '特別警報', 'Emergency Warning')}
ADDITIONS = {'突風': 'damaging winds', '竜巻': 'tornado', 'ひょう': 'hail', 'うねり': 'sea swell', '低地浸水': 'lowland flooding',
             '地吹雪': 'drifting snow', '着氷': 'ice accretion', '着雪': 'snow accretion', '融雪': 'snow melting',
             '塩害': 'saltwater damage', 'フェーン': 'foehn', '水道凍結': 'water pipe freezing', '路面凍結': 'road icing',
             '降雪による交通障害': 'snow traffic disruption', '副振動': 'seiche', '潮位変動大': 'large tidal fluctuations'}
INACTIVE = {'解除', '発表警報・注意報はなし'}


def fetch(url, ttl, kind='png', key=None):
    """Download through a small file cache; kind 'png' is signature-checked, 'json' is parsed."""
    folder = CACHE / ('map' if 'cyberjapandata' in url else 'nowc' if '/jmatile/' in url else 'meta')
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / (hashlib.sha256((key or url).encode()).hexdigest() + '.' + kind)
    if not (path.exists() and time.time()-path.stat().st_mtime < ttl):
        request = urllib.request.Request(url, headers={'User-Agent': USER_AGENT})
        with urllib.request.urlopen(request, timeout=12) as response:
            data = response.read(8_000_001)
        if len(data) > 8_000_000:
            raise ValueError('Invalid response')
        if kind == 'png':
            png_header(data)
        if kind == 'json':
            json.loads(data)
        temp = path.with_suffix('.tmp')
        temp.write_bytes(data)
        temp.replace(path)
    return path if kind == 'png' else json.loads(path.read_bytes())


def check_point(lat, lon):
    if not all(map(math.isfinite, (lat, lon))):
        raise ValueError('Invalid coordinates')
    return JAPAN[0] <= lat <= JAPAN[1] and JAPAN[2] <= lon <= JAPAN[3]


def stamp_seconds(stamp):
    if not STAMP.fullmatch(str(stamp)):
        raise ValueError('Invalid timestamp')
    return calendar.timegm(time.strptime(stamp, '%Y%m%d%H%M%S'))


def world_pixel(lat, lon, zoom):
    n = 2**zoom * 256
    lat = max(-85.0511, min(85.0511, lat))
    return (lon+180)/360*n, (1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*n


def tile_layout(lat, lon, width, height, zoom):
    x, y = world_pixel(lat, lon, zoom)
    n = 2**zoom
    rows = []
    for ty in range(math.floor((y-height/2)/256), math.floor((y+height/2)/256)+1):
        for tx in range(math.floor((x-width/2)/256), math.floor((x+width/2)/256)+1):
            if 0 <= ty < n:
                rows.append({'x': tx*256-x+width/2, 'y': ty*256-y+height/2, 'tx': tx % n, 'ty': ty})
    return rows


def nowcast_frames(past, future, step=600, history=10800):
    """Observed frames every `step` seconds over `history`, then forecast frames at the same step."""
    observed = {}
    for frame in past:
        if 'hrpns' in frame.get('elements', []):
            stamp_seconds(frame.get('basetime', ''))
            observed[stamp_seconds(frame.get('validtime', ''))] = frame
    if not observed:
        raise ValueError('No radar observations available')
    latest = max(observed)
    frames = [{'time': t, 'forecast': False, 'base': observed[t]['basetime'], 'valid': observed[t]['validtime']}
              for t in sorted(observed) if latest-t <= history and (latest-t) % step == 0]
    ahead = {}
    for frame in future:
        if 'hrpns' in frame.get('elements', []):
            stamp_seconds(frame.get('basetime', ''))
            t = stamp_seconds(frame.get('validtime', ''))
            if t > latest and (t-latest) % step == 0:
                ahead[t] = frame
    frames += [{'time': t, 'forecast': True, 'base': ahead[t]['basetime'], 'valid': ahead[t]['validtime']} for t in sorted(ahead)]
    return frames, latest


def frame_url(frame, z, x, y):
    return f"{NOWC}/{frame['base']}/none/{frame['valid']}/surf/hrpns/{z}/{x}/{y}.png"


def load_times():
    return (fetch(NOWC + '/targetTimes_N1.json', 60, 'json'), fetch(NOWC + '/targetTimes_N2.json', 60, 'json'))


def png_header(data):
    """IHDR fields (width, height, depth, color, compression, filter, interlace); rejects non-PNGs and oversized images."""
    if not data.startswith(PNG_SIGNATURE) or data[8:16] != b'\x00\x00\x00\x0dIHDR' or len(data) < 29:
        raise ValueError('Not a PNG')
    header = struct.unpack('>IIBBBBB', data[16:29])
    if not (1 <= header[0] <= MAX_PNG_SIDE and 1 <= header[1] <= MAX_PNG_SIDE):
        raise ValueError('PNG too large')
    return header


def decode_png(data, max_row=None):
    """Decode an 8-bit RGB/RGBA or 1-8-bit palette PNG into rows of RGBA tuples (non-interlaced only).

    Memory is bounded by the capped image size, not the compressed stream: only the bytes
    the requested rows need are inflated, so a small deflate bomb cannot expand further."""
    header = png_header(data)
    i, idat, palette, alpha = 8, bytearray(), b'', b''
    while i+8 <= len(data):
        length, kind = struct.unpack('>I4s', data[i:i+8])
        chunk = data[i+8:i+8+length]
        if kind == b'PLTE':
            palette = chunk
        elif kind == b'tRNS':
            alpha = chunk
        elif kind == b'IDAT':
            idat += chunk
        i += 12+length
    width, height, depth, color, _, _, interlace = header
    channels = {2: 3, 3: 1, 6: 4}.get(color)
    if interlace or not channels or (color != 3 and depth != 8) or depth not in (1, 2, 4, 8):
        raise ValueError('Unsupported PNG')
    bpp = max(1, depth*channels//8)
    stride = (width*depth*channels+7)//8
    count = height if max_row is None else min(height, max_row+1)
    needed = count*(1+stride)
    raw = zlib.decompressobj().decompress(bytes(idat), needed)
    if len(raw) < needed:
        raise ValueError('Truncated PNG')
    rows, previous, pos = [], bytearray(stride), 0
    for _ in range(count):
        mode, line = raw[pos], bytearray(raw[pos+1:pos+1+stride])
        pos += 1+stride
        if mode == 1:
            for x in range(bpp, stride):
                line[x] = (line[x]+line[x-bpp]) & 255
        elif mode == 2:
            line = bytearray((a+b) & 255 for a, b in zip(line, previous))
        elif mode == 3:
            for x in range(stride):
                line[x] = (line[x]+((line[x-bpp] if x >= bpp else 0)+previous[x])//2) & 255
        elif mode == 4:
            for x in range(stride):
                a = line[x-bpp] if x >= bpp else 0
                b, c = previous[x], previous[x-bpp] if x >= bpp else 0
                pa, pb, pc = abs(b-c), abs(a-c), abs(a+b-2*c)
                line[x] = (line[x]+(a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        previous = line
        if color == 3:
            per = 8//depth
            mask = (1 << depth)-1
            pixels = []
            for x in range(width):
                index = (line[x//per] >> (8-depth*(x % per+1))) & mask
                rgb = tuple(palette[index*3:index*3+3]) if index*3+3 <= len(palette) else (0, 0, 0)
                pixels.append(rgb + (alpha[index] if index < len(alpha) else 255,))
            rows.append(pixels)
        elif color == 6:
            rows.append([tuple(line[x:x+4]) for x in range(0, stride, 4)])
        else:
            rows.append([tuple(line[x:x+3]) + (255,) for x in range(0, stride, 3)])
    return rows


def rain_level(pixel):
    """0 for no rain, else 1-8 following PALETTE."""
    if pixel[3] < 128:
        return 0
    best = min(range(len(PALETTE)), key=lambda i: sum((a-b)**2 for a, b in zip(PALETTE[i], pixel[:3])))
    return best+1 if sum((a-b)**2 for a, b in zip(PALETTE[best], pixel[:3])) < 1200 else 0


def sample_level(rows, px, py, radius=1):
    level = 0
    for y in range(max(0, py-radius), min(len(rows), py+radius+1)):
        for x in range(max(0, px-radius), min(len(rows[y]), px+radius+1)):
            level = max(level, rain_level(rows[y][x]))
    return level


def radar(lat, lon, width, height, zoom):
    if not check_point(lat, lon):
        return {'outside': True}
    if not (1 <= width <= 1200 and 1 <= height <= 600 and 6 <= zoom <= 10):
        raise ValueError('Invalid map size or zoom')
    past, future = load_times()
    frames, latest = nowcast_frames(past, future)
    tiles = tile_layout(lat, lon, width, height, zoom)

    def load_base(tile):
        tile['base'] = fetch(GSI_TILE.format(z=zoom, x=tile['tx'], y=tile['ty']), 30*86400).as_uri()
        return tile

    def load_frame(frame):
        images = [fetch(frame_url(frame, zoom, t['tx'], t['ty']), 2*86400).as_uri() for t in tiles]
        return {'time': frame['time'], 'forecast': frame['forecast'], 'images': images}

    loaded = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        tiles = list(pool.map(load_base, tiles))
        for future_frame in concurrent.futures.as_completed([pool.submit(load_frame, f) for f in frames]):
            try:
                loaded.append(future_frame.result())
            except (OSError, ValueError, HTTPException) as error:
                print(f'Radar frame skipped: {error}', file=sys.stderr)
    loaded.sort(key=lambda f: f['time'])
    if not any(not f['forecast'] for f in loaded):
        raise ValueError('No radar frames available')
    prune()
    return {'tiles': tiles, 'frames': loaded, 'observed': latest, 'zoom': zoom,
            'omittedFrames': len(frames)-len(loaded), 'latitude': lat, 'longitude': lon}


def nowcast(lat, lon, zoom=10):
    if not check_point(lat, lon):
        return {'outside': True}
    past, future = load_times()
    frames, latest = nowcast_frames(past, future, step=300, history=0)
    x, y = world_pixel(lat, lon, zoom)
    tx, ty, px, py = int(x//256), int(y//256), int(x % 256), int(y % 256)

    def sample(frame):
        rows = decode_png(fetch(frame_url(frame, zoom, tx, ty), 2*86400).read_bytes(), max_row=min(255, py+1))
        return {'time': frame['time'], 'forecast': frame['forecast'], 'level': sample_level(rows, px, py)}

    points = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        for result in concurrent.futures.as_completed([pool.submit(sample, f) for f in frames]):
            try:
                points.append(result.result())
            except (OSError, ValueError, HTTPException, zlib.error) as error:
                print(f'Nowcast frame skipped: {error}', file=sys.stderr)
    points.sort(key=lambda p: p['time'])
    if not points or points[0]['forecast']:
        raise ValueError('No current radar observation')
    return {'observed': latest, 'points': points}


def class20_codes(area, muni):
    """Warning areas for a 5-digit municipality code; designated-city wards fall back to their city."""
    table = area.get('class20s', {})
    codes = sorted(code for code in table if code[:5] == muni)
    if not codes:
        city = muni[:4] + '0'
        codes = sorted(code for code in table if code[:5] == city)
    return codes


def office_for(area, code):
    class15 = area['class15s'][area['class20s'][code]['parent']]
    return area['class10s'][class15['parent']]['parent']


def warning_entry(code, status, additions):
    element, level = CODES[code]
    severity, ja_kind, en_kind = SEVERITY[level]
    ja, en, leveled = ELEMENTS[element]
    if element in WIND_NAMES:
        ja, en = WIND_NAMES[element][level]
    return {'code': code, 'element': element, 'level': level, 'severity': severity, 'leveled': leveled, 'status': status,
            'ja': ja + ja_kind, 'en': en + ' ' + en_kind,
            'additionsJa': [str(a) for a in additions], 'additionsEn': [ADDITIONS.get(str(a), str(a)) for a in additions]}


def active_warnings(reports, codes):
    latest = {}
    for report in reports if isinstance(reports, list) else []:
        kind = report.get('dataTypeCode', '')
        if kind not in latest or str(report.get('reportDatetime', '')) > str(latest[kind].get('reportDatetime', '')):
            latest[kind] = report
    found = {}
    for report in latest.values():
        for item in (report.get('warning') or {}).get('class20Items', []):
            if item.get('areaCode') not in codes:
                continue
            for kind in item.get('kinds', []):
                code, status = str(kind.get('code', '')), str(kind.get('status', ''))
                if code in CODES and status not in INACTIVE:
                    entry = warning_entry(code, status, kind.get('additions') or [])
                    if code not in found or entry['additionsJa'] and not found[code]['additionsJa']:
                        found[code] = entry
    items = sorted(found.values(), key=lambda w: (-w['level'], w['code']))
    newest = max(latest.values(), key=lambda r: str(r.get('reportDatetime', '')), default={})
    return items, newest


def warnings(lat, lon):
    if not check_point(lat, lon):
        return {'outside': True}
    key = f'reverse:{lat:.3f},{lon:.3f}'
    muni = str(((fetch(GSI_REVERSE.format(lat=lat, lon=lon), 30*86400, 'json', key=key) or {}).get('results') or {}).get('muniCd', ''))
    if not re.fullmatch(r'\d{5}', muni):
        return {'outside': True}
    area = fetch(BOSAI + '/common/const/area.json', 7*86400, 'json')
    codes = class20_codes(area, muni)
    if not codes:
        raise ValueError('No JMA warning area for this location')
    office = office_for(area, codes[0])
    if not re.fullmatch(r'\d{6}', office):
        raise ValueError('Invalid JMA office')
    items, newest = active_warnings(fetch(f'{BOSAI}/warning/data/r8/{office}.json', 240, 'json'), codes)
    place = area['class20s'][codes[0]]
    return {'areaCode': codes[0], 'office': office, 'name': place.get('name', ''), 'enName': place.get('enName', ''),
            'reportedAt': newest.get('reportDatetime', ''), 'headline': newest.get('headlineText', '') if items else '',
            'items': items}


def prune():
    """Bound disk growth: nowcast tiles last two days, basemap tiles a month."""
    now = time.time()
    for folder, age in (('nowc', 2*86400), ('map', 31*86400), ('meta', 31*86400)):
        path = CACHE / folder
        if path.is_dir():
            for item in path.iterdir():
                if item.is_file() and now-item.stat().st_mtime > age:
                    item.unlink(missing_ok=True)


def main(argv):
    command, args = argv[0], [float(a) for a in argv[1:]]
    if command == 'radar' and len(args) == 5:
        return radar(args[0], args[1], args[2], args[3], int(args[4]))
    if command == 'nowcast' and len(args) == 2:
        return nowcast(*args)
    if command == 'warnings' and len(args) == 2:
        return warnings(*args)
    raise ValueError('Usage: jma.py radar|nowcast|warnings LAT LON [WIDTH HEIGHT ZOOM]')


if __name__ == '__main__':
    try:
        print(json.dumps(main(sys.argv[1:]), ensure_ascii=False))
    except (OSError, ValueError, KeyError, TypeError, IndexError, HTTPException, zlib.error) as error:
        print(json.dumps({'error': str(error) or error.__class__.__name__}))
        print(str(error), file=sys.stderr)
