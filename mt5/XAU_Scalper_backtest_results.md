# XAU Scalper M1: backtest on Exness XAUUSDm data

Data: your MT5 export, 100,028 one-minute candles from 7 Sep to 17 Dec 2026 (MT5 only exports the last ~100,000 bars). The spread used is the spread column of each candle. The median is $0.24 (2.4 pips). Results are in pips. 1 pip = $0.10 per 0.01 lot.

## Always-in mode (SL 20 pips, new trade whenever flat)

| Direction | TP | Win rate | Net pips | $ per 0.01 lot |
|---|---|---|---|---|
| Trend (EMA 21) | 1 | 83.8% | -192,498 | -$19,250 |
| Trend (EMA 21) | 3 | 76.9% | -164,485 | -$16,449 |
| Trend (EMA 21) | 5 | 71.0% | -143,370 | -$14,337 |
| Last candle | 5 | 71.3% | -138,230 | -$13,823 |
| BUY only | 5 | 70.5% | -151,980 | -$15,198 |
| SELL only | 5 | 70.7% | -149,005 | -$14,901 |

Every one of the 20 combinations (4 directions x TP 1 to 5) lost money in every month. About 700 to 900 trades a day, and each loses about one spread (2.4 pips) on average. Break-even needs 80% wins at TP 5 and 95% at TP 1; the real win rate is about 9 to 11 points short.

## Setup mode (v1.20 defaults)

822 trades (11 a day), 53.6% wins, -2,125 pips (-$213 per 0.01 lot), profit factor 0.81. Only October was slightly positive.

I also tried 432 setting combinations (TP1, TP2, ADX, hours, ATR stop, time stop), tuned on Sep to Oct and checked on Nov to Dec. Only 2 were profitable in both halves, by about +200 pips in total. That is what chance alone would produce, so it is not a reliable edge.

## Limits of this test

- The news pause is not included (no calendar in the data).
- The export's spread is usually the lowest spread in each minute, so real costs are likely a bit higher.
- Inside each candle the test assumes the price went open, low, high, close for a green candle and open, high, low, close for a red one.
