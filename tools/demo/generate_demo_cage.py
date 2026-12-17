#!/usr/bin/env python3
"""둘러보기(데모) 사육장 30일 온습도·제어 기록 생성기.

데모용 **합성 데이터**다(2026-12-17 사용자 결정: "참고해서 적당히 적합하게
데이터를 1달치 만들어서 쓰자"). 실제 기기 기록은 센서 미보고 빈 칸이 섞여
있고, 빈 칸 없는 날은 낮 습도가 20%대로 떨어지는 등 첫인상에 맞지 않았다.

참고한 것:
- 하루 흐름: 테스트 계정 사육장 기록(2026-09-26~10-09)의 모양
  - 새벽에 온도가 가장 낮고 오후에 가장 높다.
  - 저녁 분무 직후 습도가 80~95%로 튀고, 3시간 안에 60%대로 내려온 뒤
    다음 분무 전까지 서서히 마른다.
  - 분무는 앱이 3초 명령을 몇 초 간격으로 이어 보낸 모양(3000ms × N)이다.
- 범위: assets/data/care_info/crested-gecko.json(쿨존 21~24, 핫존 26~29,
  "27℃ 이상 지속 시 스트레스", 습도 60~80, "저녁 1회 집중 분무(80%+) →
  다음 분무 전 45~50%까지 건조")

결정적이다(고정 시드). 다시 돌리면 같은 파일이 나온다.
    python3 tools/demo/generate_demo_cage.py > assets/demo/cage_month.json
"""

import json
import math
import random
import sys
from datetime import datetime, timedelta, timezone

KST = timezone(timedelta(hours=9))
DAYS = 30
BASE_DAY = datetime(2026, 11, 30, tzinfo=KST)  # 마지막 날(데모의 '오늘')
SEED = 20261217

rng = random.Random(SEED)
start = BASE_DAY - timedelta(days=DAYS - 1)


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


# 날마다 조금씩 다른 조건 — 너무 똑같으면 데이터처럼 보이지 않는다.
days = []
for d in range(DAYS):
    day = start + timedelta(days=d)
    days.append({
        'day': day,
        't_min': rng.uniform(22.0, 23.0),   # 새벽 05시 무렵 최저
        't_max': rng.uniform(25.5, 26.6),   # 오후 15시 무렵 최고
        'mist_at': day + timedelta(hours=20, minutes=rng.randint(5, 55),
                                   seconds=rng.randint(0, 59)),
        'mist_n': rng.choice([2, 3, 3]),     # 3초 × N
        'peak': rng.uniform(86.0, 92.0),
        'dry_to': rng.uniform(49.0, 55.0),   # 다음 분무 직전 습도
        # 사흘에 한 번 아침 분무. 마지막 날('오늘')도 넣어 낮에 열어도 오늘
        # 제어 기록이 비지 않게 한다.
        'morning': (d % 3 == 1) or d == DAYS - 1,
        'morning_at': day + timedelta(hours=8, minutes=rng.randint(10, 50),
                                      seconds=rng.randint(0, 59)),
        'fan': (d % 5 == 2),                 # 닷새에 한 번 낮 환기
        'fan_at': day + timedelta(hours=14, minutes=rng.randint(0, 40),
                                  seconds=rng.randint(0, 59)),
        'led': (d % 4 == 3),                 # 나흘에 한 번 밤에 LED로 관찰
        'led_at': day + timedelta(hours=21, minutes=rng.randint(10, 50),
                                  seconds=rng.randint(0, 59)),
    })


def temp_at(t):
    """하루 사인 곡선(05시 최저, 15시 최고) + 날 사이 부드러운 이음."""
    d = (t - start).total_seconds() / 86400.0
    i = int(math.floor(d))
    info = days[clamp(i, 0, DAYS - 1)]
    hour = (t - info['day']).total_seconds() / 3600.0
    # 05시 → 15시 오르고 15시 → 다음 05시 내린다(비대칭).
    if 5 <= hour < 15:
        x = (hour - 5) / 10.0
        w = (1 - math.cos(math.pi * x)) / 2
        lo, hi = info['t_min'], info['t_max']
        return lo + (hi - lo) * w
    nxt = days[clamp(i + 1, 0, DAYS - 1)] if hour >= 15 else info
    prv = info if hour >= 15 else days[clamp(i - 1, 0, DAYS - 1)]
    span = (hour - 15) if hour >= 15 else (hour + 9)
    x = span / 14.0
    w = (1 + math.cos(math.pi * x)) / 2
    hi = prv['t_max']
    lo = nxt['t_min'] if hour >= 15 else info['t_min']
    return lo + (hi - lo) * w


def humid_at(t):
    """마지막 저녁 분무 뒤 경과 시간으로 정한다 — 급히 내려왔다가 천천히 마른다."""
    # 가장 최근 저녁 분무
    last = None
    for info in days:
        if info['mist_at'] <= t:
            last = info
    if last is None:
        # 첫날 저녁 전: 전날 분무 뒤 20시간쯤 지난 모양
        last = days[0]
        since = 20.0 + (t - start).total_seconds() / 3600.0 - 20.0
        since = max(since, 4.0)
    else:
        since = (t - last['mist_at']).total_seconds() / 3600.0
    peak, dry = last['peak'], last['dry_to']
    # 빠른 하강(τ 1.2h) + 느린 건조(24h에 걸쳐 70% → dry, 늦게 마르는 곡선)
    slow = 70.0 - (70.0 - dry) * clamp(since / 24.0, 0, 1) ** 1.4
    h = slow + (peak - slow) * math.exp(-since / 1.2)
    # 아침 분무: +10~14 튀고 τ 0.8h로 빠진다
    for info in days:
        if info['morning'] and info['morning_at'] <= t:
            s = (t - info['morning_at']).total_seconds() / 3600.0
            if s < 6:
                h += 12.0 * math.exp(-s / 0.8)
    return h


buckets = []
for d in range(DAYS):
    for k in range(48):
        b = start + timedelta(days=d, minutes=30 * k)
        mid = b + timedelta(minutes=15)
        t = clamp(temp_at(mid) + rng.uniform(-0.12, 0.12), 21.5, 26.9)
        h = clamp(humid_at(mid) + rng.uniform(-1.2, 1.2), 46.0, 93.0)
        # 칸 안 최고·최저 — 분무가 든 칸은 습도 폭이 크다.
        mist_in = any(b <= info['mist_at'] < b + timedelta(minutes=30)
                      or (info['morning'] and
                          b <= info['morning_at'] < b + timedelta(minutes=30))
                      for info in days)
        h_lo = h - (rng.uniform(4, 9) if mist_in else rng.uniform(0.6, 2.2))
        h_hi = h + (rng.uniform(3, 6) if mist_in else rng.uniform(0.6, 2.2))
        n = rng.randint(590, 592)
        buckets.append({
            'bucket': b.astimezone(timezone.utc).isoformat(),
            'sample_count': n,
            't_a_avg': round(t, 3),
            't_a_min': round(t - rng.uniform(0.05, 0.25), 1),
            't_a_max': round(min(t + rng.uniform(0.05, 0.25), 27.0), 1),
            'h_a_avg': round(h, 3),
            'h_a_min': round(clamp(h_lo, 42.0, 95.0), 1),
            'h_a_max': round(clamp(h_hi, 42.0, 96.0), 1),
            't_a_count': n,
            'h_a_count': n,
        })


commands = []


def cmd(at, action, payload=None, source='manual'):
    commands.append({
        'issued_at': at.astimezone(timezone.utc).isoformat(),
        'action': action,
        'payload': payload,
        'status': 'acked',
        'result': 'ok',
        'source': source,
    })


for info in days:
    if info['morning']:
        for i in range(rng.choice([1, 2])):
            cmd(info['morning_at'] + timedelta(seconds=5 * i), 'mist',
                {'duration_ms': 3000})
    if info['fan']:
        cmd(info['fan_at'], 'fan_on', {'duration_ms': 1800000})
        cmd(info['fan_at'] + timedelta(minutes=rng.randint(15, 25),
                                       seconds=rng.randint(0, 59)),
            'fan_off')
    for i in range(info['mist_n']):
        cmd(info['mist_at'] + timedelta(seconds=5 * i), 'mist',
            {'duration_ms': 3000})
    if info['led']:
        cmd(info['led_at'], 'led_on', {'brightness': 60})
        cmd(info['led_at'] + timedelta(minutes=rng.randint(5, 15),
                                       seconds=rng.randint(0, 59)),
            'led_off')

commands.sort(key=lambda c: c['issued_at'])

json.dump({
    'base_day': BASE_DAY.date().isoformat(),
    'synthetic': True,
    'buckets': buckets,
    'commands': commands,
}, sys.stdout, ensure_ascii=False, separators=(',', ':'))
