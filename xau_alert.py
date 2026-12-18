import json, os, subprocess, time, urllib.error, urllib.parse, urllib.request
from datetime import datetime, timedelta, timezone

PHNOM_PENH = timezone(timedelta(hours=7))
PIP = float(os.environ.get("PIP_SIZE", "0.1"))  # gold: 1 pip = $0.10 at most brokers
UA = {"User-Agent": "Mozilla/5.0 (xau-alert)"}


def get_json(url, data=None, tries=3):
    for attempt in range(tries):
        req = urllib.request.Request(url, data=data, headers=UA)
        try:
            with urllib.request.urlopen(req, timeout=20) as resp:
                return json.load(resp)
        except urllib.error.HTTPError as e:
            body = e.read().decode(errors="replace")[:300]
            raise RuntimeError(f"HTTP {e.code} from {url.split('/bot')[0]}: {body}")
        except (urllib.error.URLError, OSError, TimeoutError) as e:
            if attempt == tries - 1:
                raise RuntimeError(f"Network error from {url.split('/bot')[0][:60]}: {e}")
            time.sleep(3 * (attempt + 1))  # brief retry on connection resets


def get_price():
    errors = []
    try:
        return float(get_json("https://api.gold-api.com/price/XAU")["price"])
    except Exception as e:
        errors.append(f"gold-api: {e}")
    try:  # backup source: Swissquote live XAU/USD bid/ask
        q = get_json("https://forex-data-feed.swissquote.com/public-quotes/bboquotes/instrument/XAU/USD")
        p = q[0]["spreadProfilePrices"][0]
        return (float(p["bid"]) + float(p["ask"])) / 2
    except Exception as e:
        errors.append(f"swissquote: {e}")
    raise RuntimeError("Could not get gold price. " + " | ".join(errors))


def _send_to(token, chat_id, text):
    payload = urllib.parse.urlencode(
        {"chat_id": chat_id, "text": text, "parse_mode": "HTML",
         "disable_web_page_preview": "true"}).encode()
    try:
        result = get_json(f"https://api.telegram.org/bot{token}/sendMessage", data=payload)
    except RuntimeError as e:
        raise RuntimeError(f"Telegram: {e}")
    if not result.get("ok"):
        raise RuntimeError(f"Telegram error: {result}")


def send_message(text, signal=False, signal_text=None):
    """Main channel gets everything. signal=True also copies to the signals-only channel."""
    token = os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
    chat_id = os.environ.get("TELEGRAM_CHAT_ID", "").strip()
    if not token:
        raise RuntimeError("Secret TELEGRAM_BOT_TOKEN is missing or empty")
    if not chat_id:
        raise RuntimeError("Secret TELEGRAM_CHAT_ID is missing or empty")
    _send_to(token, chat_id, text)
    extra = os.environ.get("TELEGRAM_SIGNAL_CHAT_ID", "").strip()
    if signal and extra:
        try:
            _send_to(token, extra, signal_text or text)
        except Exception as exc:
            print(f"::warning::Signal channel send failed: {exc}", flush=True)


def check(state):
    """Get the price; post it every PRICE_EVERY_MIN minutes (on :00, :15, :30, :45)."""
    price = get_price()
    every = int(os.environ.get("PRICE_EVERY_MIN", "15"))
    if every <= 0:
        return price
    now = datetime.now(PHNOM_PENH)
    slot = now.replace(minute=now.minute // every * every, second=0, microsecond=0)
    if "price_slot" not in state:
        # first check of this run: the previous run already covered the current slot
        state["price_slot"] = slot
        state["last_post"] = price
        return price
    if slot == state["price_slot"]:
        return price
    state["price_slot"] = slot
    last = state.get("last_post")
    text = f"🟡 <b>XAUUSD Gold Spot</b>\nPrice: <b>${price:,.2f}</b>"
    if last:
        ch = price - last
        arrow = "▲" if ch > 0 else "▼" if ch < 0 else "•"
        text += f"  {arrow} {ch:+,.2f} ({ch / PIP:+,.0f} pips) in {every} min"
    text += f"\nTime: {slot:%d %b %Y, %H:%M} (Phnom Penh)"
    send_message(text)
    state["last_post"] = price
    print(f"Price posted: ${price:,.2f}", flush=True)
    return price


# ---------------- Trading signals ----------------
# Candles: Yahoo Finance gold futures (GC=F). Futures trade a little above spot,
# Entry uses the live XAUUSD spot price; SL/TP distances come from futures ATR.
CANDLE_URL = "https://query1.finance.yahoo.com/v8/finance/chart/GC=F?interval={tf}&range=5d"


OANDA_URL = "https://api-fxpractice.oanda.com/v3/instruments/XAU_USD/candles?price=M&count=500&granularity={g}"


def get_candles_oanda(tf, token):
    g = {"5m": "M5", "15m": "M15", "60m": "H1", "1h": "H1"}[tf]
    req = urllib.request.Request(OANDA_URL.format(g=g), headers={**UA, "Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        data = json.load(resp)
    rows = []
    for c in data["candles"]:
        if not c.get("complete"):
            continue  # skip the candle that is still forming
        t = int(datetime.fromisoformat(c["time"][:19] + "+00:00").timestamp())
        m = c["mid"]
        rows.append((t, float(m["o"]), float(m["h"]), float(m["l"]), float(m["c"])))
    return rows


def get_candles(tf):
    token = os.environ.get("OANDA_TOKEN", "").strip()
    if token:  # real-time XAUUSD candles from a free OANDA demo account
        try:
            return get_candles_oanda(tf, token)
        except Exception as exc:
            print(f"::warning::OANDA candles failed, using Yahoo: {str(exc)[:120]}", flush=True)
    d = get_json(CANDLE_URL.format(tf=tf))["chart"]["result"][0]
    q = d["indicators"]["quote"][0]
    rows = []
    for t, o, h, l, c in zip(d["timestamp"], q["open"], q["high"], q["low"], q["close"]):
        if None not in (o, h, l, c):
            rows.append((t, o, h, l, c))
    # Keep only candles that have fully closed. Yahoo also returns the candle that is
    # still forming (and sometimes a live tick row); using those made the bot judge each
    # candle seconds after it opened, so real crossovers at the close were missed.
    step = {"m": 60, "h": 3600, "d": 86400}[tf[-1]] * int(tf[:-1])
    now = time.time()
    # drop the live tick row (odd timestamp) and the candle that is still forming
    return [r for r in rows if r[0] % step == 0 and r[0] + step <= now]


def ema(values, n):
    k, out = 2 / (n + 1), []
    for v in values:
        out.append(v if not out else v * k + out[-1] * (1 - k))
    return out


def rsi(closes, n=14):
    gains = losses = 0.0
    out = [50.0] * len(closes)
    for i in range(1, len(closes)):
        ch = closes[i] - closes[i - 1]
        g, l = max(ch, 0), max(-ch, 0)
        if i <= n:
            gains += g / n; losses += l / n
        else:
            gains = (gains * (n - 1) + g) / n; losses = (losses * (n - 1) + l) / n
        if i >= n:
            out[i] = 100.0 if losses == 0 else 100 - 100 / (1 + gains / losses)
    return out


def atr(rows, n=14):
    trs = [rows[0][2] - rows[0][3]]
    for i in range(1, len(rows)):
        h, l, pc = rows[i][2], rows[i][3], rows[i - 1][4]
        trs.append(max(h - l, abs(h - pc), abs(l - pc)))
    return ema(trs, n)[-1]


def find_signal(rows):
    """EMA 9/21 cross (with EMA 50 trend and RSI) on the previous closed candle,
    then CONFIRMED by the latest closed candle closing further in the same direction.
    Backtest on 70 days of 5m data: this confirmation beat entering right on the cross."""
    closes = [r[4] for r in rows]
    if len(closes) < 61:
        return None
    f, s, t, r = ema(closes, 9), ema(closes, 21), ema(closes, 50), rsi(closes)
    up = f[-3] <= s[-3] and f[-2] > s[-2] and closes[-2] > t[-2] and r[-2] > 50
    down = f[-3] >= s[-3] and f[-2] < s[-2] and closes[-2] < t[-2] and r[-2] < 50
    if up and closes[-1] > closes[-2]:
        return "BUY", closes[-1], atr(rows), r[-1]
    if down and closes[-1] < closes[-2]:
        return "SELL", closes[-1], atr(rows), r[-1]
    return None


def assess(rows, side, state):
    """Rule-based confidence score (0-100) from indicator agreement, plus a risk level.
    It is NOT a win probability."""
    closes = [r[4] for r in rows]
    buy = side == "BUY"
    d = 1 if buy else -1
    e50 = ema(closes, 50)
    r = rsi(closes)[-1]
    trs = [rows[0][2] - rows[0][3]] + [max(rows[i][2] - rows[i][3], abs(rows[i][2] - rows[i - 1][4]),
                                         abs(rows[i][3] - rows[i - 1][4])) for i in range(1, len(rows))]
    a_now = ema(trs, 14)[-1]
    a_avg = sum(trs[-100:]) / len(trs[-100:])
    vol = a_now / a_avg if a_avg else 1.0

    score, good, bad = 40, [], []
    dist = d * (closes[-1] - e50[-1]) / a_now if a_now else 0
    if dist > 0:
        score += min(15, round(dist * 5)); good.append("Price on the right side of EMA 50")
    if d * (e50[-1] - e50[-6]) > 0:
        score += 10; good.append("Short-term trend slope agrees")
    else:
        score -= 5; bad.append("Short-term trend slope is flat/against")
    rs = r if buy else 100 - r
    if 55 <= rs <= 70:
        score += 10; good.append(f"RSI {r:.0f} shows healthy momentum")
    elif rs > 75:
        score -= 10; bad.append(f"RSI {r:.0f} is stretched (over{'bought' if buy else 'sold'})")
    try:
        h = [x[4] for x in get_candles("60m")]
        if len(h) >= 50:
            if d * (h[-1] - ema(h, 50)[-1]) > 0:
                score += 15; good.append("1-hour trend agrees")
            else:
                score -= 15; bad.append("1-hour trend is against this trade")
    except Exception:
        pass
    if vol > 1.5:
        score -= 10; bad.append(f"Volatility is high ({vol:.1f}x normal)")

    now = datetime.now(PHNOM_PENH)
    soon = [e for e in state.get("_news_cache", {}).get("events", [])
            if now <= e["when"] <= now + timedelta(hours=3)]
    near = [e for e in soon if e["when"] <= now + timedelta(hours=1)]
    if near:
        score -= 15; bad.append(f"Red news within 1 hour: {near[0]['title']} at {near[0]['when']:%H:%M}")
    elif soon:
        bad.append(f"Red news later: {soon[0]['title']} at {soon[0]['when']:%H:%M}")

    score = max(5, min(95, score))
    if near or vol > 1.5 or score < 45:
        risk = "🔴 HIGH"
    elif score >= 70 and vol < 1.1 and not soon:
        risk = "🟢 LOW"
    else:
        risk = "🟡 MEDIUM"
    return score, risk, good, bad


def check_signal(state, spot):
    tf = os.environ.get("SIGNAL_TIMEFRAME", "5m")
    rows = get_candles(tf)
    last_time = rows[-1][0]
    if state.get("candle") is None:  # first check of this run: just remember, don't repeat old signals
        state["candle"] = last_time
        return
    if last_time == state["candle"]:
        return  # no new closed candle yet
    state["candle"] = last_time
    if state.get("trade"):
        print("Trade still open, skipping new signals", flush=True)
        return
    block = int(os.environ.get("NEWS_BLOCK_MIN", "30"))
    now_pp = datetime.now(PHNOM_PENH)
    for e in state.get("_news_cache", {}).get("events", []):
        if abs((e["when"] - now_pp).total_seconds()) <= block * 60:
            print(f"News window ({e['title']} at {e['when']:%H:%M}): no new signals", flush=True)
            return
    sig = find_signal(rows)
    if not sig:
        print(f"No signal on {tf} candle {last_time}", flush=True)
        return
    side, fut_close, a, r = sig
    entry = spot if spot else fut_close
    tps = [float(x) for x in os.environ.get("TP_DOLLARS", "5,7,10").split(",")]
    sl_d = float(os.environ.get("SL_DOLLARS", "15"))
    d = 1 if side == "BUY" else -1
    sl = entry - d * sl_d
    tp = [entry + d * x for x in tps]
    head = "🟢 <b>BUY SIGNAL  XAUUSD</b>" if side == "BUY" else "🔴 <b>SELL SIGNAL  XAUUSD</b>"
    now = datetime.now(PHNOM_PENH).strftime("%d %b %Y, %H:%M")
    lines = [head, f"Entry: <b>${entry:,.2f}</b>",
             f"Stop loss: <b>${sl:,.2f}</b>  (-{sl_d / PIP:,.0f} pips)"]
    for i, (lvl, x) in enumerate(zip(tp, tps), 1):
        lines.append(f"TP{i}: <b>${lvl:,.2f}</b>  (+{x / PIP:,.0f} pips)")
    try:
        score, risk, good, bad = assess(rows, side, state)
        lines += ["", f"Confidence: <b>{score}%</b>   |   Risk: <b>{risk}</b>"]
        lines += [f"✅ {g}" for g in good[:3]] + [f"⚠️ {b}" for b in bad[:3]]
        lines.append("")
    except Exception as exc:
        print(f"::warning::Risk assessment failed: {exc}", flush=True)
    lines += [f"Time: {now} (Phnom Penh)",
              "<i>Confidence is a rule-based score from indicator agreement, not a win probability. Not financial advice.</i>"]
    send_message("\n".join(lines), signal=True)
    state["trade"] = {"side": side, "entry": round(entry, 2), "sl": round(sl, 2),
                      "sl0": round(sl, 2), "tp": [round(x, 2) for x in tp],
                      "hits": 0, "opened": now,
                      "ch2": bool(os.environ.get("TELEGRAM_SIGNAL_CHAT_ID", "").strip())}
    save_state(state, f"Open {side} trade")
    print(f"Signal sent: {side} {entry:.2f}", flush=True)


# ---------------- Open trade + statistics ----------------
STATE_FILE = "bot_state.json"  # saved in the repo so it survives the hourly restart


def load_saved():
    try:
        with open(STATE_FILE) as f:
            d = json.load(f)
    except (FileNotFoundError, ValueError):
        d = {}
    stats = {"tp1": 0, "tp2": 0, "tp3": 0, "sl": 0, "pips_won": 0.0, "pips_lost": 0.0}
    stats.update(d.get("stats") or {})
    stats["tp1"] += stats.pop("be", 0)  # older version name
    if "wins" not in stats:  # older versions counted any TP as a win
        stats["wins"], stats["losses"] = stats["tp1"] + stats["tp2"] + stats["tp3"], stats["sl"]
    news = d.get("news") or {}
    trade = d.get("trade")
    if trade and "tp" not in trade:  # trade from the older 2-TP version: drop it
        trade = None
    d["trade"] = trade
    d["news"] = news
    return d.get("trade") or None, stats


def load_stats2():
    """Separate stats for the signals-only channel (started from zero)."""
    try:
        with open(STATE_FILE) as f:
            d = json.load(f).get("stats2")
    except (FileNotFoundError, ValueError):
        d = None
    st = {"tp1": 0, "tp2": 0, "tp3": 0, "sl": 0, "wins": 0, "losses": 0, "pips_won": 0.0, "pips_lost": 0.0}
    st.update(d or {})
    return st


def save_state(state, msg):
    with open(STATE_FILE, "w") as f:
        json.dump({"trade": state.get("trade"), "stats": state["stats"],
                   "stats2": state.get("stats2"),
                   "news": state.get("news", {})}, f, indent=1)
    if os.environ.get("GITHUB_ACTIONS") != "true":
        return
    cmds = [["git", "config", "user.name", "xau-alert-bot"],
            ["git", "config", "user.email", "xau-alert-bot@users.noreply.github.com"],
            ["git", "add", STATE_FILE],
            ["git", "commit", "-m", msg],
            ["git", "pull", "--rebase", "-X", "theirs"],
            ["git", "push"]]
    for c in cmds:
        r = subprocess.run(c, capture_output=True, text=True)
        if r.returncode != 0 and c[1] != "commit":
            print(f"::warning::Could not save state ({' '.join(c[:2])}): {r.stderr.strip()[:200]}", flush=True)
            return


def trade_pips(t):
    """1/3 of the position closes at each TP. Stopped-out parts close at the stop price."""
    e, n = t["entry"], len(t["tp"])
    hits = t["hits"]
    parts = [abs(t["tp"][i] - e) / PIP for i in range(hits)]
    stop = t["sl"]
    stop_pips = (stop - e) / PIP * (1 if t["side"] == "BUY" else -1)
    parts += [stop_pips] * (n - hits)
    return sum(parts) / n


def tp_line(st, k, total):
    """TPk counts as a win if the trade reached it, otherwise a loss (SL = loss on every TP)."""
    w = sum(st[f"tp{j}"] for j in range(k, 4))
    rate = f"{w / total * 100:.0f}%" if total else "-"
    return f"TP{k}: {w} / {total} signals  ({rate})\n"


def stats_text(st):
    wins, losses = st["wins"], st["losses"]  # by trade result in pips
    total = st["tp1"] + st["tp2"] + st["tp3"] + st["sl"]
    rate = f"{wins / total * 100:.0f}%" if total else "-"
    net = st["pips_won"] - st["pips_lost"]
    return (f"📊 <b>Stats:</b> {wins} win / {losses} loss  (win rate {rate})\n"
            + "".join(tp_line(st, k, total) for k in (1, 2, 3)) +
            f"Pips won: +{st['pips_won']:,.0f}  |  Pips lost: -{st['pips_lost']:,.0f}\n"
            f"Net: <b>{net:+,.0f} pips</b>")


def _add_result(st, result, pips):
    st[result] += 1
    st["wins" if pips > 0 else "losses"] += 1
    if pips >= 0:
        st["pips_won"] = round(st["pips_won"] + pips, 1)
    else:
        st["pips_lost"] = round(st["pips_lost"] - pips, 1)


def close_trade(state, head, tail):
    t, st = state["trade"], state["stats"]
    pips = trade_pips(t)
    result = f"tp{t['hits']}" if t["hits"] else "sl"
    _add_result(st, result, pips)
    to2 = t.get("ch2", False)
    if to2:
        _add_result(state["stats2"], result, pips)
    state["trade"] = None
    body = f"{head}\nResult: <b>{pips:+,.0f} pips</b>\n{tail}\n\n"
    send_message(body + stats_text(st), signal=to2,
                 signal_text=body + stats_text(state["stats2"]) if to2 else None)
    save_state(state, f"Close trade ({result})")


def watch_trade(state, price):
    """Stop loss stays where it was set. 1/3 closes at each TP; TP3 or SL ends the trade."""
    t = state.get("trade")
    if not t or price is None:
        return
    buy = t["side"] == "BUY"
    reached = (lambda lvl: price >= lvl) if buy else (lambda lvl: price <= lvl)
    stopped = (lambda lvl: price <= lvl) if buy else (lambda lvl: price >= lvl)
    move = (price - t["entry"]) if buy else (t["entry"] - price)
    now = datetime.now(PHNOM_PENH).strftime("%d %b %Y, %H:%M")
    tail = (f"Price: <b>${price:,.2f}</b>  ({move / PIP:+,.0f} pips)\n"
            f"Entry: ${t['entry']:,.2f}\nTime: {now} (Phnom Penh)")
    n = len(t["tp"])

    if stopped(t["sl"]):
        head = f"❌ <b>{t['side']} XAUUSD STOP LOSS hit</b>"
        if t["hits"]:
            head += f"\nTP{t['hits']} was taken earlier."
        close_trade(state, head, tail)
        return

    new_hits = t["hits"]
    while new_hits < n and reached(t["tp"][new_hits]):
        new_hits += 1
    if new_hits == t["hits"]:
        return
    t["hits"] = new_hits
    if new_hits == n:
        close_trade(state, f"🎯🎯🎯 <b>{t['side']} XAUUSD TP{n} hit</b>\nAll targets reached, trade closed.", tail)
        return
    send_message(f"{'🎯' * new_hits} <b>{t['side']} XAUUSD TP{new_hits} hit</b>\n"
                 f"Next target TP{new_hits + 1} ${t['tp'][new_hits]:,.2f}.\n{tail}", signal=t.get("ch2", False))
    save_state(state, f"TP{new_hits} hit")


# ---------------- Red-impact news (Forex Factory) ----------------
NEWS_URL = "https://nfs.faireconomy.media/ff_calendar_thisweek.json"
NEWS_HEADS_UP_MIN = int(os.environ.get("NEWS_HEADS_UP_MIN", "15"))
NEWS_DAILY_HOUR = int(os.environ.get("NEWS_DAILY_HOUR", "7"))  # Phnom Penh time
NEWS_REFRESH_SEC = 30 * 60  # the feed asks for light use, so refresh at most every 30 min


def load_news_state():
    try:
        with open(STATE_FILE) as f:
            return json.load(f).get("news") or {}
    except (FileNotFoundError, ValueError):
        return {}


def get_news(state):
    cache = state.setdefault("_news_cache", {"at": 0, "events": []})
    if time.time() - cache["at"] > NEWS_REFRESH_SEC:
        cache["at"] = time.time()
        raw = get_json(NEWS_URL)
        events = []
        for e in raw:
            if e.get("country") != "USD" or e.get("impact") != "High":
                continue
            try:
                when = datetime.fromisoformat(e["date"]).astimezone(PHNOM_PENH)
            except (KeyError, ValueError):
                continue
            events.append({"id": f"{e['date']}|{e.get('title')}", "when": when,
                           "title": e.get("title", ""), "forecast": e.get("forecast") or "-",
                           "previous": e.get("previous") or "-"})
        cache["events"] = sorted(events, key=lambda x: x["when"])
        print(f"::notice::News feed OK: {len(events)} red USD events this week", flush=True)
    return cache["events"]


def event_line(e):
    return (f"🔴 <b>{e['when']:%a %H:%M}</b>  {e['title']}\n"
            f"      Forecast: {e['forecast']}  |  Previous: {e['previous']}")


# ---------------- Released results (biquote.io, free, no key) ----------------
RESULTS_URL = "https://biquote.io/api/calendar?importance=high&countries=US"
RESULT_WAIT_MIN = 45  # stop waiting for a result this long after release time
LOWER_IS_BETTER = ("unemployment", "jobless", "claims")  # higher number = bad for USD


def fmt_val(v, unit=None, mult=None):
    if v is None:
        return "-"
    suffix = {"thousands": "K", "millions": "M", "billions": "B"}.get(mult or "", "")
    pct = "%" if unit == "percent" else ""
    return f"{v:,.2f}".rstrip("0").rstrip(".") + suffix + pct


def result_line(r):
    a, f = r.get("actual"), r.get("forecast")
    line = (f"<b>{r.get('name', '')}</b>\n"
            f"Actual: <b>{fmt_val(a, r.get('unit'), r.get('multiplier'))}</b>  |  "
            f"Forecast: {fmt_val(f, r.get('unit'), r.get('multiplier'))}  |  "
            f"Previous: {fmt_val(r.get('previous'), r.get('unit'), r.get('multiplier'))}")
    if a is not None and f is not None and a != f:
        good_usd = (a < f) if any(k in r.get("name", "").lower() for k in LOWER_IS_BETTER) else (a > f)
        line += ("\n💵 Better than forecast for USD, usually 🔻 bearish for gold" if good_usd
                 else "\n💵 Worse than forecast for USD, usually 🔺 bullish for gold")
    elif a is not None and f is not None:
        line += "\n➖ In line with forecast"
    return line


def check_results(state, events):
    news = state.setdefault("news", {})
    done = news.setdefault("results", [])
    now = datetime.now(timezone.utc)
    slots = sorted({e["when"].astimezone(timezone.utc).replace(second=0, microsecond=0)
                    for e in events})
    pending = [t for t in slots
               if t.isoformat() not in done and 1 <= (now - t).total_seconds() / 60 <= RESULT_WAIT_MIN]
    if not pending:
        return False
    rows = get_json(RESULTS_URL)
    changed = False
    for slot in pending:
        mins = (now - slot).total_seconds() / 60
        here = []
        for r in rows:
            try:
                t = datetime.fromisoformat(r["time"].replace("Z", "+00:00")).replace(second=0, microsecond=0)
            except (KeyError, ValueError):
                continue
            if t == slot and r.get("type", "indicator") != "holiday":
                here.append(r)
        released = [r for r in here if r.get("actual") is not None]
        ready = here and (len(released) == len(here) or (released and mins >= 15))
        if ready:
            local = slot.astimezone(PHNOM_PENH)
            body = "\n\n".join(result_line(r) for r in released)
            send_message(f"📢 <b>News result released</b>  ({local:%a %H:%M} Phnom Penh)\n\n{body}\n\n"
                         f"<i>Hints are general rules, not financial advice.</i>")
            done.append(slot.isoformat())
            changed = True
        elif mins >= RESULT_WAIT_MIN - 2:
            print(f"::warning::No result found for news at {slot.isoformat()}", flush=True)
            done.append(slot.isoformat())
            changed = True
    news["results"] = done[-50:]
    return changed


def check_news(state):
    news = state.setdefault("news", {})
    events = get_news(state)
    now = datetime.now(PHNOM_PENH)
    changed = False

    # 1) Daily list of today's red news
    today = now.strftime("%Y-%m-%d")
    if now.hour >= NEWS_DAILY_HOUR and news.get("daily") != today:
        # next 24 hours, so late-night US news (e.g. FOMC at 01:00-02:00) is included
        todays = [e for e in events if now <= e["when"] < now + timedelta(hours=24)]
        if todays:
            body = "\n".join(event_line(e) for e in todays)
        else:
            body = "No red-impact USD news in the next 24 hours."
        send_message(f"📰 <b>Red news for XAUUSD, next 24 hours</b>  ({now:%a %d %b})\n"
                     f"Times are Phnom Penh time.\n\n{body}")
        news["daily"] = today
        changed = True

    # 2) Heads-up shortly before each event
    sent = news.setdefault("alerted", [])
    for e in events:
        mins = (e["when"] - now).total_seconds() / 60
        if 0 < mins <= NEWS_HEADS_UP_MIN and e["id"] not in sent:
            send_message(f"⚠️ <b>Red news in {mins:.0f} min</b>, XAUUSD may move fast\n\n"
                         f"{event_line(e)}")
            sent.append(e["id"])
            changed = True
    # 3) Actual results after release
    try:
        if check_results(state, events):
            changed = True
    except Exception as exc:
        print(f"::warning::Result check failed: {exc}", flush=True)
    if changed:
        news["alerted"] = sent[-50:]
        save_state(state, "News alert")


def main():
    interval = int(os.environ.get("INTERVAL_MINUTES", "2")) * 60
    run_for = int(os.environ.get("RUN_MINUTES", "0")) * 60
    stop_at = time.time() + run_for
    first = True
    trade, stats = load_saved()
    state = {"trade": trade, "stats": stats, "news": load_news_state(), "stats2": load_stats2()}
    try:  # quick check that the results feed works; saved only when its status changes
        n = len(get_json(RESULTS_URL))
        status = "ok" if n else "empty"
    except Exception as exc:
        status = f"error: {str(exc)[:80]}"
    extra = os.environ.get("TELEGRAM_SIGNAL_CHAT_ID", "").strip()
    if extra:
        try:
            tok = os.environ["TELEGRAM_BOT_TOKEN"].strip()
            bot_id = tok.split(":")[0]
            q = urllib.parse.urlencode({"chat_id": extra, "user_id": bot_id})
            mem = get_json(f"https://api.telegram.org/bot{tok}/getChatMember?{q}")
            status += f"; {extra}: bot is {mem['result']['status']}"
        except Exception as exc:
            status += f"; {extra}: NOT reachable ({str(exc)[:80]})"
    print(f"::notice::Results feed: {status}", flush=True)
    if state["news"].get("results_feed") != status:
        state["news"]["results_feed"] = status
        save_state(state, f"Feeds: {status}")
    while True:
        try:
            spot = check(state)
            if os.environ.get("NEWS", "1") == "1":
                try:
                    check_news(state)
                except Exception as exc:
                    print(f"::warning::News check failed: {exc}", flush=True)
            try:
                watch_trade(state, spot)
            except Exception as exc:
                print(f"::warning::Trade check failed: {exc}", flush=True)
            if os.environ.get("SIGNALS", "1") == "1":
                try:
                    check_signal(state, spot)
                except Exception as exc:
                    print(f"::warning::Signal check failed: {exc}", flush=True)
        except Exception as exc:
            print(f"::error::Failed: {exc}", flush=True)
            if run_for == 0 or (first and "missing or empty" in str(exc)):
                raise SystemExit(1)  # stop so a setup problem is easy to see
        first = False
        next_at = (time.time() // interval + 1) * interval
        if run_for == 0 or next_at > stop_at:
            break
        time.sleep(next_at - time.time())


if __name__ == "__main__":
    main()
