import sys
sys.path.insert(0, ".")
import xau_alert as m
from datetime import datetime, timezone
for tf in ("5m", "60m"):
    rows = m.get_candles(tf)
    print(tf, "candles:", len(rows), "last", datetime.fromtimestamp(rows[-1][0], m.PHNOM_PENH) if rows else None)
rows = m.get_candles("5m")
closes = [r[4] for r in rows]
f, s, t, r = m.ema(closes, 9), m.ema(closes, 21), m.ema(closes, 50), m.rsi(closes)
for i in range(60, len(rows)):
    up = f[i-1] <= s[i-1] and f[i] > s[i]
    dn = f[i-1] >= s[i-1] and f[i] < s[i]
    if (up or dn) and rows[i][0] > rows[-1][0] - 86400:
        trend_ok = closes[i] > t[i] if up else closes[i] < t[i]
        rsi_ok = r[i] > 50 if up else r[i] < 50
        when = datetime.fromtimestamp(rows[i][0], m.PHNOM_PENH).strftime("%a %d %H:%M")
        print(f"{when} {'BUY ' if up else 'SELL'} trend_ok={trend_ok} rsi={r[i]:.0f} -> {'SIGNAL' if trend_ok and rsi_ok else 'filtered'}")
