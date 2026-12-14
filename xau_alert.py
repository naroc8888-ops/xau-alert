import json, os, time, urllib.error, urllib.parse, urllib.request
from datetime import datetime, timedelta, timezone

PHNOM_PENH = timezone(timedelta(hours=7))
UA = {"User-Agent": "Mozilla/5.0 (xau-alert)"}


def get_json(url, data=None):
    req = urllib.request.Request(url, data=data, headers=UA)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as e:
        body = e.read().decode(errors="replace")[:300]
        raise RuntimeError(f"HTTP {e.code} from {url.split('/bot')[0]}: {body}")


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


def send_message(text):
    token = os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
    chat_id = os.environ.get("TELEGRAM_CHAT_ID", "").strip()
    if not token:
        raise RuntimeError("Secret TELEGRAM_BOT_TOKEN is missing or empty")
    if not chat_id:
        raise RuntimeError("Secret TELEGRAM_CHAT_ID is missing or empty")
    payload = urllib.parse.urlencode(
        {"chat_id": chat_id, "text": text, "parse_mode": "HTML"}).encode()
    try:
        result = get_json(f"https://api.telegram.org/bot{token}/sendMessage", data=payload)
    except RuntimeError as e:
        raise RuntimeError(f"Telegram: {e}")
    if not result.get("ok"):
        raise RuntimeError(f"Telegram error: {result}")


def check(state):
    """Get the price and send a message if needed. state keeps the last alerted price."""
    threshold = float(os.environ.get("MOVE_THRESHOLD", "5"))
    price = get_price()
    now = datetime.now(PHNOM_PENH).strftime("%d %b %Y, %H:%M")
    last = state.get("last")

    if last is None and os.environ.get("START_POST", "0") != "1":
        state["last"] = price  # quietly remember the starting price, no post
        print(f"Start price: ${price:,.2f} (no post)", flush=True)
        return
    if last is None:
        title = "🟡 <b>XAUUSD Gold Spot</b>"
        extra = f"Next alert when price moves ${threshold:g} or more" if threshold > 0 else ""
    else:
        change = price - last
        if threshold > 0 and abs(change) < threshold:
            print(f"No alert: ${price:,.2f} ({change:+.2f} since last alert)", flush=True)
            return
        arrow = "🟢 ▲" if change >= 0 else "🔴 ▼"
        title = f"{arrow} <b>XAUUSD {'UP' if change >= 0 else 'DOWN'} ${abs(change):,.2f}</b>"
        extra = f"Last alert: ${last:,.2f}"

    text = f"{title}\nPrice: <b>${price:,.2f}</b>\nTime: {now} (Phnom Penh)"
    if extra:
        text += f"\n{extra}"
    send_message(text)
    state["last"] = price
    print(f"Sent: ${price:,.2f} at {now}", flush=True)


def main():
    interval = int(os.environ.get("INTERVAL_MINUTES", "2")) * 60
    run_for = int(os.environ.get("RUN_MINUTES", "0")) * 60
    stop_at = time.time() + run_for
    first = True
    state = {}
    while True:
        try:
            check(state)
        except Exception as exc:
            print(f"::error::Failed: {exc}", flush=True)
            if first or run_for == 0:
                raise SystemExit(1)  # stop so the problem is easy to see
        first = False
        next_at = (time.time() // interval + 1) * interval
        if run_for == 0 or next_at > stop_at:
            break
        time.sleep(next_at - time.time())


if __name__ == "__main__":
    main()
