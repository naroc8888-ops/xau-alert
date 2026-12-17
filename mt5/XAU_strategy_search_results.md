# Gold strategy search on Exness XAUUSDm data (2026)

## Update: full year, 1 Jan to 17 Dec 2026 (341,102 one-minute candles)

**The US session idea below failed.** On Jan to Aug, data it had never seen, it made 175 trades with 80% wins but lost $289 per 0.01 lot. Only 2 of 8 months were positive. Its good result on Sep to Dec was luck.

**I re-ran the full search on the whole year.** That is the same 1,344 combinations, now tuned on Jan to Jun and checked on Jul to Dec.
- 18 passed (1.3%), compared with 0.2% for random BUY/SELL picks, so this time there is more than luck.
- All 18 were on 15-minute candles. None were on 1-minute or 5-minute candles.
- All of them trade against a sharp move (fade, mean reversion) or break out of the Asian session range.

**Best candidate: Big candle fade on 15-minute candles, 07:00 to 20:00 GMT**

- **Rule:** after a 15-minute candle whose body is bigger than 2 × ATR(14), trade the opposite way. Stop = 3 × ATR, target = 0.5 × ATR, close at market after 5 hours.
- **Full year, per 0.01 lot:** 205 trades, 88.8% wins, +$273, profit factor 1.34.
  - Every quarter was positive: Q1 +$57, Q2 +$113, Q3 +$48, Q4 +$56.
  - 8 of 12 months were positive.
  - The worst drop from a peak was $127.
- **Average stop $35.69, average target $5.95.** One loss costs about 6 wins.
- **It works with nearby settings too:**
  - Candle size 2.5 × ATR: PF 1.75.
  - Stop 2.5 × ATR: PF 1.37.
  - Stop 4 × ATR: PF 1.30.
  - Target 0.75 × ATR: PF 1.27.
- **Where it doesn't hold:**
  - Trading all hours turns it into a small loss.
  - On 10-minute and 30-minute candles it is weaker and less steady.
- **Caveats:**
  - This rule was picked out of 1,344 tries, so expect live results to be somewhat worse.
  - The news pause is not in the backtest.
  - Profit per trade is only about $1.30, so a wider spread or slippage on Exness would eat into it.
  - Demo first.

Second best: Bollinger band (20, 2) fade in the direction of EMA 200 on 15-minute candles, stop and target 1.5 × ATR. It made 189 trades with 56% wins, +$550 and PF 1.43, but Q4 was negative and the win rate is lower.

---

## Earlier search: 7 Sep to 17 Dec 2026 only

Same data as before: 100,028 one-minute candles with Exness's spread on every trade. All amounts are per 0.01 lot (1 oz), so $1 of gold movement = $1.

## What was tested

- **Timeframes:** 1, 5 and 15 minutes.
- **14 strategy types:** EMA 9/21 cross with trend (your 15-minute bot's rules), EMA 20 pullback, Donchian 20 and 55 breakouts, Bollinger band fade (with and without the EMA 200 trend), RSI(2) dip-buying, Asian range breakout and fade, NY open follow and fade, and big candle follow and fade.
- **8 stop/target pairs** in ATR multiples: from SL 3 x ATR / TP 0.5 x ATR (high win rate) to SL 1 / TP 2 (low win rate).
- **Time stop** on or off, and **hours** (all, or 07:00 to 20:00 GMT).
- **1,344 combinations in total.** Settings were judged on Sep to Oct and checked on Nov to Dec. "Passes" means a profit factor above 1.1 in both halves, with at least 20 trades in each.

## Main finding

- 69 of the 1,344 combinations passed (5.1%).
- As a check, the same combinations were also run with random BUY/SELL directions, and 3.2% of those passed by pure luck.
- So almost everything that "worked" is about what chance would give. The 1-minute timeframe was the worst: only 4 combinations passed, all of them NY open trades.

## The one pattern that showed up repeatedly: follow the US session start

Rule: measure gold's move from 13:30 to 13:45 GMT (20:30 to 20:45 Phnom Penh). At 13:45, enter in the same direction. Stop = 3 x ATR(14, M5), target = 0.5 x ATR. One trade a day.

| | Trades | Win rate | Result |
|---|---|---|---|
| Sep to Oct (tuning) | 39 | 92% | +$82 |
| Nov to Dec (check) | 34 | 91% | +$32 |
| All | 73 | 92% | +$114, every month positive |

On 5-minute and 15-minute candles it passed with many different stop/target settings, which is a better sign than a single lucky setting.

**Why it is not proven yet:**

- **Small sample.** It made only 73 trades with 6 losses. The average win was $3.52 and the average loss was $20.32, so one loss wipes out about 6 wins. Two extra losses would make it roughly break-even.
- **Nearby times don't hold up.** Entering at 13:45 or 14:00 GMT instead, or measuring a 30-minute move, often loses. A real effect usually fades gradually around the best time instead of flipping sign.
- **It isn't the same event all period.** In Sep to Oct, 13:30 GMT was the New York stock market open. After the US clock change on 1 Nov it was 8:30 New York time, when US data is released. Some of those trades fall inside your news pause.
- **Stops are wide.** Gold is volatile right now, so the stop averaged $21 (210 pips) and the target $3.50 (35 pips).

## What would settle it

More history. In MT5, go to Tools > Options > Charts and set "Max bars in chart" to Unlimited. Restart MT5, open the XAUUSDm M1 chart, and press Home a few times to load older data. Then export Jan to Dec again. If the NY open pattern also holds on Jan to Aug, it is worth building as a robot and running on demo.
