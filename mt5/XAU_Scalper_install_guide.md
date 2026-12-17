# XAU Scalper: gold robot for Exness MT5 (big candle fade, plus two 1-minute modes)

This is a second robot, separate from the 15-minute XAU robot. It trades gold by itself on 1-minute candles inside MetaTrader 5. It sends no Telegram messages, and every rule uses only 1-minute candles. You can see what it is doing in a small panel on the chart and in the **Experts** tab.

> **Test it in the Strategy Tester and on a DEMO account first, for at least 1 to 2 weeks.** 1-minute scalping is very sensitive to spread and slippage. Automated trading can lose money. This is not financial advice.

## Three modes

Pick the mode in the **Inputs** tab under **Entry mode**. The default is **Big candle fade**, because it was the only one that made money on your full 2026 Exness data (see `XAU_strategy_search_results.md`). The other two modes lost money in that test and are kept only for comparison.

### Big candle fade (default, 15-minute candles)

- After a 15-minute candle closes with a body larger than 2 × ATR(14), it trades the **opposite** way. After a big green candle it sells, and after a big red one it buys. It is betting on a small pullback after a sharp move.
- **Stop loss: 3 × ATR. Take profit: 0.5 × ATR.** In 2026 that averaged about a $36 stop and a $6 target. It wins often, but one loss costs about 6 wins.
- Only trades 14:00 to 03:00 Phnom Penh time (07:00 to 20:00 GMT). Closes at market after 5 hours if neither level is hit.
- One trade at a time, about 4 trades a week. Pauses around red USD news.
- 2026 backtest per 0.01 lot: 205 trades, 89% wins, +$273, worst drop $127, 8 of 12 months positive.
- **Lot size:** with 0.01 lots one loss is about $36, and with 0.02 lots about $72. Start on demo with 0.01, or set "Size from % risk" to true.

### Always in

- Whenever it has no open trade, it opens a new one right away. The only things that stop it are red USD news (30 minutes before to 30 minutes after), a spread wider than $0.40, the 3% daily loss limit, and the last hour before the weekend close.
- **Take profit: 5 pips ($0.50). Stop loss: 20 pips ($2.00).** 1 pip = $0.10 on gold. You can set TP anywhere from 1 to 5 pips.
- **Direction:** BUY if price is above EMA 21 on the 1-minute chart, SELL if below. You can change this to "follow the last candle", "BUY only" or "SELL only".
- After a trade closes it waits 5 seconds, then enters again.
- If Exness refuses a TP that close, the robot opens the trade with only the stop and closes it itself when the TP price is reached.

**Read this before using real money: the spread does most of the work against you.**
- A BUY opens at the ask price but closes at the bid price, so gold must rise by the TP **plus the spread** before you win. On Exness XAUUSDm the spread is often around 2 to 3 pips (check yours on the robot's chart panel). So a 1-pip TP needs gold to move about 3 to 4 pips your way, while the stop is about 17 to 18 pips away.
- With TP 5 and SL 20, one loss wipes out 4 wins, so you need to win **more than 80%** of trades just to break even. With TP 1 and SL 20 you need **more than 95%**.
- If the direction is no better than a coin flip, each trade loses about one spread on average. The robot trades many times a day, so those costs add up quickly. Run the Strategy Tester with "Every tick based on real ticks" first: it uses Exness's real spread and will show you whether this setting makes money.

### Setup (the EMA pullback strategy)

The original strategy, described below. It trades far less often.

## How the Setup mode trades

**BUY** when, on the candle that just closed:
- EMA 9 is above EMA 21, and EMA 21 is above EMA 50 (1-minute uptrend),
- price is above EMA 200 on the same 1-minute chart (the longer trend agrees),
- the candle dipped down to EMA 21 (a pullback), then closed green and back above EMA 9,
- RSI(7) is between 50 and 75 (momentum up, not overbought),
- ADX(14) is above 22, so the market is trending and not chopping sideways,
- EMA 50 has risen over the last 5 candles,
- the signal candle is solid: its body is at least half of its full high-to-low range.

**SELL** is the mirror image.

**Exit:**
- Stop loss = 1.5 x ATR, never smaller than $1.50. If the market is so wild that the stop would be bigger than $5, it skips the trade.
- **TP1** = 0.7 x the stop distance. Half of the trade closes and the stop moves to the entry price (plus the spread).
- **TP2** = 2 x the stop distance. The rest closes.
- If TP1 is not reached within 30 minutes, the trade is closed at market.

Example: ATR is $1.20, so the stop is $1.80. A BUY at $4,300.00 has stop $4,298.20, TP1 $4,301.26 and TP2 $4,303.60.

**Safety rules:**
- One trade at a time.
- Only trades 14:00 to 03:00 Phnom Penh time (London and New York sessions), no new trades after Friday 02:00 Phnom Penh time (Friday 19:00 GMT).
- Skips a trade if the spread is above $0.40 or above a quarter of the stop.
- No new trades from 30 minutes before to 30 minutes after red USD news (uses MT5's own news calendar).
- At most 15 trades a day. Stops for the day after losing 3% of the balance.
- After 3 losses in a row it pauses for 60 minutes. After each trade it waits 3 candles.

## Install

1. Download `XAU_Scalper_M1_EA.mq5`.
2. In MT5, click **File > Open Data Folder**, open **MQL5 > Experts**, and drag the file in.
3. Press **F4** (or **Tools > MetaQuotes Language Editor**). In the Navigator on the left, open **Experts**, double-click **XAU_Scalper_M1_EA.mq5**, and click **Compile**. It should say **0 errors**. If it shows errors, send me a screenshot.
4. In MT5, open a **XAUUSDm** chart. Any timeframe works, because the robot reads the 15-minute and 1-minute candles itself.
5. From **Navigator > Expert Advisors**, drag **XAU_Scalper_M1_EA** onto the chart. On the **Common** tab tick **Allow Algo Trading**. On the **Inputs** tab check the gold symbol (XAUUSD on Pro/Raw accounts). Click **OK**.
6. Make sure the **Algo Trading** button at the top is green.

**If you also run the 15-minute robot:** they use different magic numbers, so they manage their own trades separately. But they can both be in a trade at the same time, so your total risk adds up. Put each one on its own chart.

## Backtest it first (Strategy Tester)

The tester uses Exness's own price history and real spread, so this is the most honest test.

1. In MT5, press **Ctrl+R** (or **View > Strategy Tester**).
2. Choose **Expert**: XAU_Scalper_M1_EA. **Symbol**: XAUUSDm. **Timeframe**: M1.
3. **Date**: Custom period, for example the last 3 months.
4. **Modelling**: **Every tick based on real ticks**. This is important for a 1-minute scalper, because it uses Exness's real spread at every moment. Other modes give results that look better than reality.
5. **Deposit**: your real account size. **Leverage**: your account's leverage.
6. Click **Start**. When it ends, look at the **Backtest** tab: Net profit, Profit factor (above 1.2 is decent), Max drawdown, and Total trades.

The news pause does not work in the tester, because MT5's news calendar is only available live. So the backtest includes trades during news that the live robot would skip.

To try other settings, tick a setting in the **Inputs** tab of the tester and use **Optimization**. Be careful: settings tuned to look perfect on the past often fail later. Prefer settings that are good across many months, not the single best one.

## Settings (Inputs tab)

| Setting | Default | What it does |
|---|---|---|
| Entry mode | Big candle fade | "Big candle fade", "Always in" or "Setup". |
| Fade: candle size | 2.0 | Body must be bigger than ATR x this. |
| Fade: stop / target | 3.0 / 0.5 | x ATR(14) of the 15-minute chart. |
| Fade: time stop | 300 | Minutes. 0 = off. |
| Fade: hours (GMT) | 7 to 20 | 14:00 to 03:00 Phnom Penh. |
| Fade: max spread | 0.60 | In $. |
| Take profit (pips) | 5 | Always-in mode. 1 pip = $0.10. |
| Stop loss (pips) | 20 | Always-in mode. |
| Direction | Follow the trend | Always-in mode: trend (EMA 21), last candle, BUY only or SELL only. |
| Trade all hours | true | Always-in mode. false = use the GMT hours setting. |
| Cooldown seconds | 5 | Always-in mode: wait after each trade. |
| Gold symbol | XAUUSDm | Exness Standard name. Use XAUUSD on Pro/Raw. |
| Size from % risk | false | false = fixed lots. true = size each trade so a full stop costs the % below. |
| Fixed lot size | 0.02 | Half closes at TP1. With 0.01 the trade can't be split, so all of it rides to TP2 with the stop at entry after TP1. |
| Risk per trade % | 0.5 | Used only if "Size from % risk" is true. |
| ATR x | 1.5 | Stop loss = ATR x this. |
| Long trend filter | M1, EMA 200 | Price must be above (BUY) or below (SELL) this EMA. |
| Smallest / largest stop | 1.5 / 5 | In $. Trades needing a bigger stop are skipped. |
| TP1 / TP2 | 0.7 / 2.0 | Times the stop distance. A closer TP1 wins more often but each win is smaller. |
| ADX minimum | 22 | Higher = fewer, cleaner trades. 0 turns the filter off. |
| EMA 50 slope candles | 5 | EMA 50 must be rising (BUY) or falling (SELL) over this many candles. |
| Minimum candle body | 50 | % of the candle range. 0 turns the filter off. |
| Time stop | 30 | Minutes to reach TP1 before closing. 0 turns it off. |
| Max spread | 0.40 | In $. |
| Trading hours (GMT) | 7 to 20 | 14:00 to 03:00 Phnom Penh. Exness server time is GMT. |
| News pause | true, 30 / 30 | Minutes before and after red USD news. |
| Max trades a day | 15 | |
| Daily loss limit | 3% | Stops for the rest of the day. |
| Loss streak pause | 3 losses, 60 min | |
| Magic number | 920931 | ID for this robot's trades. Different from the 15-minute robot. |

Rough cost with 0.02 lots: $1 of gold price movement is about $2. In Always-in mode a 20-pip ($2) stop loses about $4, and a 5-pip TP wins about $1. Check this in your own account, because contract size can differ.

## Turning it off

Click **Algo Trading** so it turns red (this stops all robots), or right-click the chart > **Expert List** > **Remove**.

## Good to know

- When it starts, it waits for the next 1-minute candle to close. It never jumps into an old signal.
- MT5 must stay open and the computer awake. The stop loss and TP2 are saved at Exness, so they still work if the computer is off, but the TP1 half close, stop move and time stop only happen while MT5 is running. A VPS is a good idea for a scalper.
- Run it on one computer only.
