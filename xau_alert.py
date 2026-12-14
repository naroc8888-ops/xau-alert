import json, os, time, urllib.parse, urllib.request
from datetime import datetime, timedelta, timezone

PRICE_URL = "https://api.gold-api.com/price/XAU"
PHNOM_PENH = timezone(timedelta(hours=7))


def get_json(url, data=None):
    req = urllib.request.Request(url, data=data, headers={"User-Agent": "xau-alert/1.0"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.load(resp)


def send_alert():
    token = os.environ["TELEGRAM_BOT_TOKEN"]
    chat_id = os.environ["TELEGRAM_CHAT_ID"]
    price = float(get_json(PRICE_URL)["price"])
    now = datetime.now(PHNOM_PENH).strftime("%d %b %Y, %H:%M")
    text = ("🟡 <b>XAUUSD Gold Spot</b>\n"
            f"Price: <b>${price:,.2f}</b>\n"
            f"Time: {now} (Phnom Penh)")
    payload = urllib.parse.urlencode(
        {"chat_id": chat_id, "text": text, "parse_mode": "HTML"}).encode()
    result = get_json(f"https://api.telegram.org/bot{token}/sendMessage", data=payload)
    if not result.get("ok"):
        raise RuntimeError(f"Telegram error: {result}")
    print(f"Sent: ${price:,.2f} at {now}", flush=True)


def main():
    interval = int(os.environ.get("INTERVAL_MINUTES", "2")) * 60
    run_for = int(os.environ.get("RUN_MINUTES", "0")) * 60
    stop_at = time.time() + run_for
    while True:
        try:
            send_alert()
        except Exception as exc:
            print(f"Failed: {exc}", flush=True)
            if run_for == 0:
                raise
        next_at = (time.time() // interval + 1) * interval
        if run_for == 0 or next_at > stop_at:
            break
        time.sleep(next_at - time.time())


if __name__ == "__main__":
    main()
