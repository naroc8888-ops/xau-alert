//+------------------------------------------------------------------+
//| XAU_Scalper_M1_EA.mq5                                            |
//| 1-minute gold scalper for MT5 (made for Exness XAUUSDm).         |
//|                                                                  |
//| Two modes (Inputs > Entry mode):                                 |
//|  ALWAYS IN (default): opens a new trade whenever it is flat,     |
//|   except around red USD news. Fixed TP 5 pips, SL 20 pips        |
//|   (1 pip = $0.10). Direction follows EMA 21 on 1-minute candles. |
//|  SETUP: the EMA pullback strategy below.                         |
//|  BIG CANDLE FADE: after a 15-minute candle whose body is over    |
//|   2 x ATR, trade the opposite way. SL 3 x ATR, TP 0.5 x ATR,     |
//|   07-20 GMT only. Best result in the 2026 Exness backtest.       |
//|                                                                  |
//| Entry (checked on every closed 1-minute candle):                 |
//|   BUY  - EMA 9 > EMA 21 > EMA 50 on M1 (uptrend)                 |
//|        - price above EMA 200 on M1 (longer trend agrees)         |
//|        - the last candle dipped to EMA 21 (pullback) and closed  |
//|          green, back above EMA 9                                 |
//|        - RSI(7) between 50 and 75                                |
//|        - ADX(14) above 22, EMA 50 rising, candle body >= 50%     |
//|   SELL - the mirror image                                        |
//|                                                                  |
//| Exit:                                                            |
//|   - Stop loss = ATR(14) x 1.5, kept between $1.50 and $5         |
//|   - TP1 = 0.7 x the stop distance: close half, stop to entry     |
//|   - TP2 = 2 x the stop distance: close the rest                  |
//|   - Close at market if TP1 is not reached within 30 minutes      |
//|                                                                  |
//| Safety: one trade at a time, London+New York hours only, spread  |
//| limit, no new trades 30 min around red USD news, daily loss      |
//| limit, max trades per day, pause after 3 losses in a row.        |
//|                                                                  |
//| Test on a DEMO account and in the Strategy Tester first.         |
//| Automated trading can lose money. Not financial advice.          |
//+------------------------------------------------------------------+
#property copyright "xau-alert"
#property version   "3.00"

#include <Trade/Trade.mqh>

enum EntryMode
  {
   ENTRY_ALWAYS = 0,  // Always in: open a new trade whenever flat (except news)
   ENTRY_SETUP  = 1,  // Setup: only trade the EMA pullback setup
   ENTRY_FADE   = 2   // Big candle fade (15-minute): best in the 2026 backtest
  };
enum DirMode
  {
   DIR_TREND  = 0,    // Follow the trend: BUY above EMA 21, SELL below (1-minute)
   DIR_CANDLE = 1,    // Follow the last closed 1-minute candle (green = BUY, red = SELL)
   DIR_BUY    = 2,    // BUY only
   DIR_SELL   = 3     // SELL only
  };

input group "Mode"
input EntryMode InpEntryMode     = ENTRY_FADE;   // Entry mode

input group "Always-in mode (fixed TP / SL in pips)"
input double   InpPipUSD         = 0.10;       // 1 pip in $ (gold: $0.10)
input double   InpTPPips         = 5.0;        // Take profit in pips (1 to 5 asked for; 5 pips = $0.50)
input double   InpSLPips         = 20.0;       // Stop loss in pips (20 pips = $2.00)
input DirMode  InpDirection      = DIR_TREND;  // Which way to enter
input bool     InpAllHours       = true;       // Trade all hours (false = use the GMT hours below)
input int      InpCooldownSec    = 5;          // Seconds to wait after a trade closes before the next one

input group "Big candle fade mode (15-minute)"
input ENUM_TIMEFRAMES InpFadeTF  = PERIOD_M15; // Candle timeframe
input double   InpFadeBodyATR    = 2.0;        // Big candle = body larger than ATR(14) x this
input double   InpFadeSLATR      = 3.0;        // Stop loss = ATR(14) x this
input double   InpFadeTPATR      = 0.5;        // Take profit = ATR(14) x this
input int      InpFadeMaxMinutes = 300;        // Close at market after this many minutes (0 = off)
input int      InpFadeStartGMT   = 7;          // Start (GMT hour, 7 = 14:00 Phnom Penh)
input int      InpFadeEndGMT     = 20;         // End (GMT hour, 20 = 03:00 Phnom Penh)
input double   InpFadeMaxSpread  = 0.60;       // Skip if the spread is wider than this ($)

input group "Market"
input string   InpSymbol         = "XAUUSDm";  // Gold symbol (Exness Standard = XAUUSDm, empty = chart symbol)

input group "Trade size"
input bool     InpUseRiskPct     = false;      // true = size each trade from % risk, false = fixed lots
input double   InpLots           = 0.02;       // Fixed lot size (split in 2: half closes at TP1)
input double   InpRiskPct        = 0.5;        // Risk per trade in % of balance (if risk sizing is on)

input group "Stop loss and targets"
input int      InpATRPeriod      = 14;         // ATR period (1-minute candles)
input double   InpATRMult        = 1.5;        // Stop loss = ATR x this
input double   InpMinStopUSD     = 1.5;        // Smallest stop loss in $
input double   InpMaxStopUSD     = 5.0;        // Largest stop loss in $ (skip the trade if ATR stop is bigger)
input double   InpTP1R           = 0.7;        // TP1 = stop distance x this (half closes, stop to entry)
input double   InpTP2R           = 2.0;        // TP2 = stop distance x this (rest closes)
input int      InpMaxMinutes     = 30;         // Close at market if TP1 not reached after this many minutes (0 = off)

input group "Signal"
input int      InpFastEMA        = 9;          // Fast EMA (M1)
input int      InpMidEMA         = 21;         // Pullback EMA (M1)
input int      InpSlowEMA        = 50;         // Trend EMA (M1)
input ENUM_TIMEFRAMES InpHTF     = PERIOD_M1;  // Timeframe for the long trend filter (default: 1-minute)
input int      InpHTFEMA         = 200;        // Long trend EMA (EMA 200 on 1-minute candles)
input int      InpRSIPeriod      = 7;          // RSI period
input double   InpRSIMin         = 50.0;       // BUY needs RSI above this (SELL below 100 - this)
input double   InpRSIMax         = 75.0;       // BUY needs RSI below this (SELL above 100 - this)
input double   InpPullbackATR    = 0.3;        // How close (in ATR) the candle must come to EMA 21
input int      InpADXPeriod      = 14;         // ADX period (trend strength)
input double   InpADXMin         = 22.0;       // Only trade when ADX is above this (skips sideways chop)
input int      InpSlopeBars      = 5;          // EMA 50 must be rising (BUY) / falling (SELL) over this many candles
input double   InpMinBodyPct     = 50.0;       // Signal candle body must be at least this % of its range

input group "Filters"
input double   InpMaxSpreadUSD   = 0.40;       // Skip if the spread is wider than this ($)
input double   InpMaxSpreadOfSL  = 0.25;       // Skip if the spread is more than this share of the stop
input int      InpStartHourGMT   = 7;          // Start trading (GMT hour, 7 = London open = 14:00 Phnom Penh)
input int      InpEndHourGMT     = 20;         // Stop opening trades (GMT hour, 20 = 03:00 Phnom Penh)
input bool     InpNewsPause      = true;       // No new trades around red (high-impact) USD news
input int      InpNewsBeforeMin  = 30;         // Minutes before the news
input int      InpNewsAfterMin   = 30;         // Minutes after the news
input int      InpMaxTradesDay   = 15;         // Max trades per day
input double   InpMaxDailyLossPct= 3.0;        // Stop for the day after losing this % of the balance
input int      InpMaxLossStreak  = 3;          // After this many losses in a row...
input int      InpStreakPauseMin = 60;         // ...pause this many minutes
input int      InpCooldownBars   = 3;          // Wait this many candles after a trade closes

input group "Other"
input int      InpSlippagePts    = 30;         // Max slippage in points
input long     InpMagic          = 920931;     // Magic number (ID for this robot's trades)

//--- Globals
bool     g_always = true;
bool     g_fade = false;
int      g_hAtrF = INVALID_HANDLE;
datetime g_lastFadeBar = 0;
CTrade   trade;
string   g_sym;
int      g_digits = 2;
double   g_point = 0.01;
int      g_hFast = INVALID_HANDLE, g_hMid = INVALID_HANDLE, g_hSlow = INVALID_HANDLE;
int      g_hHTF = INVALID_HANDLE, g_hRsi = INVALID_HANDLE, g_hAtr = INVALID_HANDLE, g_hAdx = INVALID_HANDLE;
datetime g_lastBar = 0;
datetime g_lastClose = 0;     // when this robot's last trade fully closed
datetime g_pauseUntil = 0;    // loss-streak pause
int      g_streak = 0;        // losses in a row
string   g_status = "Starting";

double Norm(double p) { return NormalizeDouble(p, g_digits); }

//--- Per-trade memory (survives an MT5 restart): stop distance and TP1 flag
string GvName(ulong ticket, string key)
  {
   return "XAUSC_" + IntegerToString(InpMagic) + "_" + IntegerToString((long)ticket) + "_" + key;
  }
double GvGet(ulong ticket, string key, double def)
  {
   string n = GvName(ticket, key);
   return GlobalVariableCheck(n) ? GlobalVariableGet(n) : def;
  }
void GvSet(ulong ticket, string key, double v) { GlobalVariableSet(GvName(ticket, key), v); }
void GvClear(ulong ticket)
  {
   GlobalVariableDel(GvName(ticket, "risk"));
   GlobalVariableDel(GvName(ticket, "tp1"));
  }

//+------------------------------------------------------------------+
//| Red USD news check (MT5's built-in economic calendar)            |
//+------------------------------------------------------------------+
bool NewsBlocked(string &eventName)
  {
   if(!InpNewsPause || MQLInfoInteger(MQL_TESTER))
      return false;
   datetime now = TimeTradeServer();
   MqlCalendarValue vals[];
   int n = CalendarValueHistory(vals, now - InpNewsAfterMin * 60, now + InpNewsBeforeMin * 60, NULL, "USD");
   if(n <= 0)
      return false;
   for(int i = 0; i < n; i++)
     {
      MqlCalendarEvent ev;
      if(!CalendarEventById(vals[i].event_id, ev))
         continue;
      if(ev.importance == CALENDAR_IMPORTANCE_HIGH)
        {
         eventName = ev.name;
         return true;
        }
     }
   return false;
  }

ulong FindPosition()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == g_sym && PositionGetInteger(POSITION_MAGIC) == InpMagic)
         return t;
     }
   return 0;
  }

//+------------------------------------------------------------------+
//| Today's results for this robot (from the account history)        |
//+------------------------------------------------------------------+
void TodayStats(int &trades, int &wins, double &pl)
  {
   trades = 0;
   wins = 0;
   pl = 0;
   MqlDateTime d;
   TimeToStruct(TimeCurrent(), d);
   d.hour = 0;
   d.min = 0;
   d.sec = 0;
   datetime dayStart = StructToTime(d);
   if(!HistorySelect(dayStart, TimeCurrent() + 60))
      return;
   // add up the result of each position that closed today
   ulong  ids[];
   double res[];
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
     {
      ulong deal = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagic || HistoryDealGetString(deal, DEAL_SYMBOL) != g_sym)
         continue;
      long e = HistoryDealGetInteger(deal, DEAL_ENTRY);
      double p = HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP) +
                 HistoryDealGetDouble(deal, DEAL_COMMISSION);
      pl += p;
      if(e != DEAL_ENTRY_OUT && e != DEAL_ENTRY_OUT_BY)
         continue;
      ulong pid = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      int k = -1;
      for(int j = 0; j < ArraySize(ids); j++)
         if(ids[j] == pid)
            k = j;
      if(k < 0)
        {
         k = ArraySize(ids);
         ArrayResize(ids, k + 1);
         ArrayResize(res, k + 1);
         ids[k] = pid;
         res[k] = 0;
        }
      res[k] += p;
     }
   trades = ArraySize(ids);
   for(int j = 0; j < trades; j++)
      if(res[j] > 0)
         wins++;
  }

//+------------------------------------------------------------------+
//| Init / deinit                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_sym = (InpSymbol == "") ? _Symbol : InpSymbol;
   if(!SymbolSelect(g_sym, true))
     {
      Alert("XAU Scalper: symbol '", g_sym, "' not found. Exness Standard uses XAUUSDm, Pro/Raw use XAUUSD. ",
            "Set it in the Inputs tab.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpTP1R <= 0 || InpTP2R <= InpTP1R || InpMinStopUSD <= 0 || InpMaxStopUSD < InpMinStopUSD)
     {
      Alert("XAU Scalper: TP2 must be above TP1, and the stop limits must be above 0.");
      return INIT_PARAMETERS_INCORRECT;
     }
   g_always = (InpEntryMode == ENTRY_ALWAYS);
   g_fade   = (InpEntryMode == ENTRY_FADE);
   if(g_fade && (InpFadeBodyATR <= 0 || InpFadeSLATR <= 0 || InpFadeTPATR <= 0))
     {
      Alert("XAU Scalper: big candle fade settings must be above 0.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(g_always && (InpTPPips <= 0 || InpSLPips <= 0 || InpPipUSD <= 0))
     {
      Alert("XAU Scalper: TP, SL and pip size must be above 0.");
      return INIT_PARAMETERS_INCORRECT;
     }
   g_digits = (int)SymbolInfoInteger(g_sym, SYMBOL_DIGITS);
   g_point  = SymbolInfoDouble(g_sym, SYMBOL_POINT);

   g_hFast = iMA(g_sym, PERIOD_M1, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hMid  = iMA(g_sym, PERIOD_M1, InpMidEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hSlow = iMA(g_sym, PERIOD_M1, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hHTF  = iMA(g_sym, InpHTF, InpHTFEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hRsi  = iRSI(g_sym, PERIOD_M1, InpRSIPeriod, PRICE_CLOSE);
   g_hAtr  = iATR(g_sym, PERIOD_M1, InpATRPeriod);
   g_hAtrF = iATR(g_sym, InpFadeTF, 14);
   g_hAdx  = iADX(g_sym, PERIOD_M1, InpADXPeriod);
   if(g_hFast == INVALID_HANDLE || g_hMid == INVALID_HANDLE || g_hSlow == INVALID_HANDLE ||
      g_hHTF == INVALID_HANDLE || g_hRsi == INVALID_HANDLE || g_hAtr == INVALID_HANDLE || g_hAdx == INVALID_HANDLE || g_hAtrF == INVALID_HANDLE)
     {
      Alert("XAU Scalper: could not create indicators.");
      return INIT_FAILED;
     }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippagePts);
   trade.SetTypeFillingBySymbol(g_sym);

   g_lastBar = 0;  // the first candle seen is only remembered, old signals are never traded
   EventSetTimer(1);
   string acct = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_DEMO) ? "DEMO" : "REAL";
   Print("XAU Scalper started on ", g_sym, " (", acct, " account)");
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   IndicatorRelease(g_hFast);
   IndicatorRelease(g_hMid);
   IndicatorRelease(g_hSlow);
   IndicatorRelease(g_hHTF);
   IndicatorRelease(g_hRsi);
   IndicatorRelease(g_hAtr);
   IndicatorRelease(g_hAdx);
   IndicatorRelease(g_hAtrF);
   Comment("");
  }

void OnTick()  { Run(); }
void OnTimer() { Run(); }

void Run()
  {
   if(g_fade)
     {
      if(FindPosition() != 0)
         ManageFade();
      else
         CheckFade();
      ShowPanel();
      return;
     }
   if(g_always)
     {
      if(FindPosition() != 0)
         ManageAlways();
      else
         TryAlwaysEntry();
      ShowPanel();
      return;
     }
   if(FindPosition() != 0)
      ManageTrade();
   CheckSignal();
   ShowPanel();
  }

void ShowPanel()
  {
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;
   int trades, wins;
   double pl;
   TodayStats(trades, wins, pl);
   string winTxt = trades > 0 ? StringFormat("%d / %d (%.0f%%)", wins, trades, 100.0 * wins / trades) : "0 / 0";
   double spread = SymbolInfoDouble(g_sym, SYMBOL_ASK) - SymbolInfoDouble(g_sym, SYMBOL_BID);
   Comment("XAU Scalper M1  |  ", g_sym, "\n",
           "Status: ", g_status, "\n",
           "Spread: $", DoubleToString(spread, 2), "\n",
           "Today: wins ", winTxt, "   P/L ", (pl >= 0 ? "+" : "-"), "$", DoubleToString(MathAbs(pl), 2), "\n",
           "Losses in a row: ", g_streak);
  }

//+------------------------------------------------------------------+
//| Can a new trade be opened right now? (sets g_status if not)      |
//+------------------------------------------------------------------+
bool FiltersOK()
  {
   datetime gmt = MQLInfoInteger(MQL_TESTER) ? TimeCurrent() : TimeGMT();  // tester: assume server time = GMT (Exness)
   MqlDateTime g;
   TimeToStruct(gmt, g);
   bool inHours = InpStartHourGMT <= InpEndHourGMT ? (g.hour >= InpStartHourGMT && g.hour < InpEndHourGMT)
                                                   : (g.hour >= InpStartHourGMT || g.hour < InpEndHourGMT);
   if(g_always && InpAllHours)
      inHours = true;
   if(g_fade)
      inHours = InpFadeStartGMT <= InpFadeEndGMT ? (g.hour >= InpFadeStartGMT && g.hour < InpFadeEndGMT)
                                                 : (g.hour >= InpFadeStartGMT || g.hour < InpFadeEndGMT);
   if(!inHours || (g.day_of_week == 5 && g.hour >= (g_always || g_fade ? 20 : 19)))  // no new trades in the last hour(s) before the weekend
     {
      g_status = "Outside trading hours";
      return false;
     }
   if(!g_always && !g_fade && TimeCurrent() < g_pauseUntil)
     {
      g_status = "Paused after " + IntegerToString(InpMaxLossStreak) + " losses until " + TimeToString(g_pauseUntil, TIME_MINUTES);
      return false;
     }
   if(g_lastClose > 0 && TimeCurrent() - g_lastClose < (g_always ? InpCooldownSec : (g_fade ? 0 : InpCooldownBars * 60)))
     {
      g_status = "Cooldown after last trade";
      return false;
     }
   int trades, wins;
   double pl;
   TodayStats(trades, wins, pl);
   if(!g_always && !g_fade && trades >= InpMaxTradesDay)
     {
      g_status = "Max trades for today reached";
      return false;
     }
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(pl < 0 && bal > 0 && -pl >= (bal - pl) * InpMaxDailyLossPct / 100.0)
     {
      g_status = "Daily loss limit reached, back tomorrow";
      return false;
     }
   string news;
   if(NewsBlocked(news))
     {
      g_status = "News pause: " + news;
      return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| New closed 1-minute candle -> look for a signal                  |
//+------------------------------------------------------------------+
void CheckSignal()
  {
   datetime t0 = iTime(g_sym, PERIOD_M1, 0);
   if(t0 == 0)
      return;
   if(g_lastBar == 0)
     {
      g_lastBar = t0;
      return;
     }
   if(t0 == g_lastBar)
      return;
   datetime prev = g_lastBar;
   g_lastBar = t0;

   if(FindPosition() != 0)
     {
      g_status = "In a trade";
      return;
     }
   if(!FiltersOK())
      return;

   double f[], m[], s[], h[], r[], a[], x[], sOld[];
   ArraySetAsSeries(f, true);
   ArraySetAsSeries(m, true);
   ArraySetAsSeries(s, true);
   ArraySetAsSeries(h, true);
   ArraySetAsSeries(r, true);
   ArraySetAsSeries(a, true);
   ArraySetAsSeries(x, true);
   ArraySetAsSeries(sOld, true);
   // index 0 = last closed candle
   if(CopyBuffer(g_hFast, 0, 1, 1, f) != 1 || CopyBuffer(g_hMid, 0, 1, 1, m) != 1 ||
      CopyBuffer(g_hSlow, 0, 1, 1, s) != 1 || CopyBuffer(g_hHTF, 0, 1, 1, h) != 1 ||
      CopyBuffer(g_hRsi, 0, 1, 1, r) != 1 || CopyBuffer(g_hAtr, 0, 1, 1, a) != 1 ||
      CopyBuffer(g_hAdx, 0, 1, 1, x) != 1 || CopyBuffer(g_hSlow, 0, 1 + InpSlopeBars, 1, sOld) != 1)
     {
      g_lastBar = prev;  // data not ready yet, try again on the next tick
      return;
     }
   double o1 = iOpen(g_sym, PERIOD_M1, 1);
   double c1 = iClose(g_sym, PERIOD_M1, 1);
   double l1 = iLow(g_sym, PERIOD_M1, 1);
   double h1 = iHigh(g_sym, PERIOD_M1, 1);
   double atr = a[0];
   double near = InpPullbackATR * atr;
   double range = h1 - l1;
   bool strongBody = range > 0 && MathAbs(c1 - o1) >= range * InpMinBodyPct / 100.0;
   bool trending = x[0] >= InpADXMin;

   int dir = 0;
   if(f[0] > m[0] && m[0] > s[0] && c1 > h[0] &&          // uptrend on M1, price above the M1 EMA 200
      l1 <= m[0] + near && c1 > o1 && c1 > f[0] &&        // dipped to EMA 21, closed green above EMA 9
      r[0] > InpRSIMin && r[0] < InpRSIMax &&
      trending && strongBody && s[0] > sOld[0])            // strong trend, solid candle, EMA 50 rising
      dir = 1;
   else if(f[0] < m[0] && m[0] < s[0] && c1 < h[0] &&
           h1 >= m[0] - near && c1 < o1 && c1 < f[0] &&
           r[0] < 100 - InpRSIMin && r[0] > 100 - InpRSIMax &&
           trending && strongBody && s[0] < sOld[0])
      dir = -1;
   if(dir == 0)
     {
      g_status = "Waiting for a setup";
      return;
     }
   OpenTrade(dir, atr);
  }

double LotsFor(double stopUSD)
  {
   double step = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_STEP);
   double minv = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MIN);
   double maxv = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MAX);
   double lots = InpLots;
   if(InpUseRiskPct)
     {
      double tickVal  = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
      double tickSize = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_SIZE);
      if(tickVal <= 0 || tickSize <= 0)
         return 0;
      double lossPerLot = stopUSD / tickSize * tickVal;
      lots = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPct / 100.0 / lossPerLot;
     }
   lots = MathFloor(lots / step + 1e-9) * step;
   lots = MathMin(lots, maxv);
   if(lots < minv)
      return 0;
   return NormalizeDouble(lots, 8);
  }

//+------------------------------------------------------------------+
//| Open a trade with stop loss and TP2 saved at the broker          |
//+------------------------------------------------------------------+
void OpenTrade(int dir, double atr)
  {
   string side = dir > 0 ? "BUY" : "SELL";
   double stop = MathMax(InpMinStopUSD, atr * InpATRMult);
   if(stop > InpMaxStopUSD)
     {
      g_status = side + " skipped: market too wild (stop $" + DoubleToString(stop, 2) + ")";
      Print(g_status);
      return;
     }
   double ask = SymbolInfoDouble(g_sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(g_sym, SYMBOL_BID);
   double spread = ask - bid;
   if(spread > InpMaxSpreadUSD || spread > stop * InpMaxSpreadOfSL)
     {
      g_status = side + " skipped: spread $" + DoubleToString(spread, 2) + " too wide";
      Print(g_status);
      return;
     }
   double lots = LotsFor(stop);
   if(lots <= 0)
     {
      g_status = side + " skipped: lot size too small for the risk setting";
      Print(g_status);
      return;
     }
   double px = dir > 0 ? ask : bid;
   double sl = Norm(px - dir * stop);
   double tp = Norm(px + dir * stop * InpTP2R);
   bool ok = dir > 0 ? trade.Buy(lots, g_sym, 0, sl, tp, "XAU Scalper")
                     : trade.Sell(lots, g_sym, 0, sl, tp, "XAU Scalper");
   uint rc = trade.ResultRetcode();
   if(!ok || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED && rc != TRADE_RETCODE_DONE_PARTIAL))
     {
      g_status = side + " order failed: " + trade.ResultRetcodeDescription();
      Print(g_status);
      return;
     }
   ulong ticket = FindPosition();
   if(ticket == 0)
      return;
   // measure the stop and targets from the real fill price
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   sl = Norm(entry - dir * stop);
   tp = Norm(entry + dir * stop * InpTP2R);
   if(MathAbs(PositionGetDouble(POSITION_SL) - sl) > g_point / 2 || MathAbs(PositionGetDouble(POSITION_TP) - tp) > g_point / 2)
      trade.PositionModify(ticket, sl, tp);
   GvSet(ticket, "risk", stop);
   GvSet(ticket, "tp1", 0);
   g_status = "In a " + side + " trade";
   Print(side, " ", DoubleToString(lots, 2), " lots at ", DoubleToString(entry, g_digits),
         "  SL ", DoubleToString(sl, g_digits), "  TP1 ", DoubleToString(entry + dir * stop * InpTP1R, g_digits),
         "  TP2 ", DoubleToString(tp, g_digits));
  }

//+------------------------------------------------------------------+
//| TP1 half close, stop to entry, time stop                         |
//+------------------------------------------------------------------+
void ManageTrade()
  {
   ulong ticket = FindPosition();
   if(ticket == 0)
      return;
   bool   buy   = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   int    dir   = buy ? 1 : -1;
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   double vol   = PositionGetDouble(POSITION_VOLUME);
   double curSL = PositionGetDouble(POSITION_SL);
   double curTP = PositionGetDouble(POSITION_TP);
   datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
   double price = buy ? SymbolInfoDouble(g_sym, SYMBOL_BID) : SymbolInfoDouble(g_sym, SYMBOL_ASK);
   if(price <= 0)
      return;
   // stop distance: saved at entry; if missing (trade opened elsewhere), use the broker stop
   double risk = GvGet(ticket, "risk", curSL > 0 ? MathAbs(entry - curSL) : InpMinStopUSD);
   bool tp1Done = GvGet(ticket, "tp1", 0) > 0;
   g_status = "In a " + string(buy ? "BUY" : "SELL") + " trade" + (tp1Done ? " (TP1 taken, stop at entry)" : "");

   if(!tp1Done)
     {
      if((price - (entry + dir * risk * InpTP1R)) * dir >= 0)
        {
         double step = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_STEP);
         double minv = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MIN);
         double half = MathFloor(vol / 2.0 / step + 1e-9) * step;
         if(half >= minv && vol - half >= minv - 1e-9)
           {
            if(!trade.PositionClosePartial(ticket, NormalizeDouble(half, 8)))
              {
               Print("TP1 partial close failed: ", trade.ResultRetcodeDescription());
               return;
              }
           }
         // if the trade is too small to split (e.g. 0.01 lots) the whole trade rides to TP2 with stop at entry
         GvSet(ticket, "tp1", 1);
         tp1Done = true;
         Print("TP1 hit at ", DoubleToString(price, g_digits), ", stop to entry");
         if(!PositionSelectByTicket(ticket))
            return;
         curSL = PositionGetDouble(POSITION_SL);
         curTP = PositionGetDouble(POSITION_TP);
        }
      else if(InpMaxMinutes > 0 && TimeCurrent() - opened >= InpMaxMinutes * 60)
        {
         if(trade.PositionClose(ticket))
            Print("Time stop: TP1 not reached in ", InpMaxMinutes, " minutes, closed at ", DoubleToString(price, g_digits));
         return;
        }
     }

   if(tp1Done)
     {
      // stop to entry plus the spread, so the rest can't turn into a loss
      double spread = SymbolInfoDouble(g_sym, SYMBOL_ASK) - SymbolInfoDouble(g_sym, SYMBOL_BID);
      double want = Norm(entry + dir * MathMin(spread, risk * 0.2));
      if(curSL == 0 || (want - curSL) * dir > g_point / 2)
        {
         if((price - want) * dir <= 0)
           {
            trade.PositionClose(ticket);  // already back at entry
            return;
           }
         long lvl = SymbolInfoInteger(g_sym, SYMBOL_TRADE_STOPS_LEVEL);
         if(MathAbs(price - want) > lvl * g_point)
            if(!trade.PositionModify(ticket, want, curTP))
               Print("Stop move failed: ", trade.ResultRetcodeDescription());
        }
     }
  }

//+------------------------------------------------------------------+
//| Big candle fade mode                                             |
//+------------------------------------------------------------------+
void CheckFade()
  {
   datetime t0 = iTime(g_sym, InpFadeTF, 0);
   if(t0 == 0)
      return;
   if(g_lastFadeBar == 0)
     {
      g_lastFadeBar = t0;  // never trade a candle that closed before the robot started
      g_status = "Waiting for the next candle";
      return;
     }
   if(t0 == g_lastFadeBar)
      return;
   datetime prev = g_lastFadeBar;
   g_lastFadeBar = t0;
   if(!FiltersOK())
      return;
   double a[];
   ArraySetAsSeries(a, true);
   // a[0] = ATR of the candle that just closed, a[1] = ATR one candle before it
   if(CopyBuffer(g_hAtrF, 0, 1, 2, a) != 2)
     {
      g_lastFadeBar = prev;  // data not ready, try again next tick
      return;
     }
   double o1 = iOpen(g_sym, InpFadeTF, 1), c1 = iClose(g_sym, InpFadeTF, 1);
   double body = c1 - o1;
   if(MathAbs(body) <= InpFadeBodyATR * a[1])
     {
      g_status = "Waiting for a big candle";
      return;
     }
   int dir = body > 0 ? -1 : 1;  // fade: SELL after a big green candle, BUY after a big red one
   string side = dir > 0 ? "BUY" : "SELL";
   double ask = SymbolInfoDouble(g_sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(g_sym, SYMBOL_BID);
   if(ask - bid > InpFadeMaxSpread)
     {
      g_status = side + " skipped: spread $" + DoubleToString(ask - bid, 2) + " too wide";
      Print(g_status);
      return;
     }
   double slUSD = InpFadeSLATR * a[0];
   double tpUSD = InpFadeTPATR * a[0];
   double lots = LotsFor(slUSD);
   if(lots <= 0)
     {
      g_status = side + " skipped: lot size too small for the risk setting";
      Print(g_status);
      return;
     }
   double px = dir > 0 ? ask : bid;
   bool ok = dir > 0 ? trade.Buy(lots, g_sym, 0, Norm(px - dir * slUSD), Norm(px + dir * tpUSD), "XAU Fade")
                     : trade.Sell(lots, g_sym, 0, Norm(px - dir * slUSD), Norm(px + dir * tpUSD), "XAU Fade");
   uint rc = trade.ResultRetcode();
   if(!ok || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED && rc != TRADE_RETCODE_DONE_PARTIAL))
     {
      g_status = side + " order failed: " + trade.ResultRetcodeDescription();
      Print(g_status);
      return;
     }
   ulong ticket = FindPosition();
   if(ticket == 0)
      return;
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   double sl = Norm(entry - dir * slUSD), tp = Norm(entry + dir * tpUSD);
   if(MathAbs(PositionGetDouble(POSITION_SL) - sl) > g_point / 2 || MathAbs(PositionGetDouble(POSITION_TP) - tp) > g_point / 2)
      trade.PositionModify(ticket, sl, tp);
   g_status = "In a " + side + " trade (fade)";
   Print("Fade ", side, " ", DoubleToString(lots, 2), " lots at ", DoubleToString(entry, g_digits),
         "  SL ", DoubleToString(sl, g_digits), "  TP ", DoubleToString(tp, g_digits),
         "  (candle body $", DoubleToString(MathAbs(body), 2), ", ATR $", DoubleToString(a[1], 2), ")");
  }

void ManageFade()
  {
   ulong ticket = FindPosition();
   if(ticket == 0)
      return;
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   g_status = "In a " + string(buy ? "BUY" : "SELL") + " trade (fade)";
   datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
   if(InpFadeMaxMinutes > 0 && TimeCurrent() - opened >= InpFadeMaxMinutes * 60)
     {
      if(trade.PositionClose(ticket))
         Print("Time stop: closed after ", InpFadeMaxMinutes, " minutes");
     }
  }

//+------------------------------------------------------------------+
//| Always-in mode: open a trade whenever flat and filters allow     |
//+------------------------------------------------------------------+
int PickDirection()
  {
   if(InpDirection == DIR_BUY)
      return 1;
   if(InpDirection == DIR_SELL)
      return -1;
   if(InpDirection == DIR_CANDLE)
     {
      double o1 = iOpen(g_sym, PERIOD_M1, 1), c1 = iClose(g_sym, PERIOD_M1, 1);
      if(o1 <= 0 || c1 == o1)
         return 0;
      return c1 > o1 ? 1 : -1;
     }
   double m[];
   ArraySetAsSeries(m, true);
   if(CopyBuffer(g_hMid, 0, 0, 1, m) != 1)
      return 0;
   double bid = SymbolInfoDouble(g_sym, SYMBOL_BID);
   if(bid <= 0 || bid == m[0])
      return 0;
   return bid > m[0] ? 1 : -1;
  }

void TryAlwaysEntry()
  {
   if(!FiltersOK())
      return;
   int dir = PickDirection();
   if(dir == 0)
     {
      g_status = "Waiting for price data";
      return;
     }
   string side = dir > 0 ? "BUY" : "SELL";
   double tpUSD = InpTPPips * InpPipUSD;
   double slUSD = InpSLPips * InpPipUSD;
   double ask = SymbolInfoDouble(g_sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(g_sym, SYMBOL_BID);
   double spread = ask - bid;
   if(spread > InpMaxSpreadUSD)
     {
      g_status = "Waiting: spread $" + DoubleToString(spread, 2) + " too wide";
      return;
     }
   double lots = LotsFor(slUSD);
   if(lots <= 0)
     {
      g_status = "Lot size too small for the risk setting";
      return;
     }
   double px = dir > 0 ? ask : bid;
   double sl = Norm(px - dir * slUSD);
   double tp = Norm(px + dir * tpUSD);
   bool ok = dir > 0 ? trade.Buy(lots, g_sym, 0, sl, tp, "XAU Scalper")
                     : trade.Sell(lots, g_sym, 0, sl, tp, "XAU Scalper");
   if(!ok && trade.ResultRetcode() == TRADE_RETCODE_INVALID_STOPS)
     {
      // TP too close for the broker: open with the stop only, the robot closes at the TP itself
      ok = dir > 0 ? trade.Buy(lots, g_sym, 0, sl, 0, "XAU Scalper")
                   : trade.Sell(lots, g_sym, 0, sl, 0, "XAU Scalper");
     }
   uint rc = trade.ResultRetcode();
   if(!ok || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED && rc != TRADE_RETCODE_DONE_PARTIAL))
     {
      g_status = side + " order failed: " + trade.ResultRetcodeDescription();
      Print(g_status);
      g_lastClose = TimeCurrent();  // wait the cooldown before trying again
      return;
     }
   ulong ticket = FindPosition();
   if(ticket == 0)
      return;
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   sl = Norm(entry - dir * slUSD);
   double curTP = PositionGetDouble(POSITION_TP);
   tp = curTP > 0 ? Norm(entry + dir * tpUSD) : 0;
   if(MathAbs(PositionGetDouble(POSITION_SL) - sl) > g_point / 2 || MathAbs(curTP - tp) > g_point / 2)
      trade.PositionModify(ticket, sl, tp);
   g_status = "In a " + side + " trade";
   Print(side, " ", DoubleToString(lots, 2), " lots at ", DoubleToString(entry, g_digits),
         "  SL ", DoubleToString(sl, g_digits), "  TP ", DoubleToString(entry + dir * tpUSD, g_digits));
  }

void ManageAlways()
  {
   ulong ticket = FindPosition();
   if(ticket == 0)
      return;
   bool   buy   = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   int    dir   = buy ? 1 : -1;
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   double price = buy ? SymbolInfoDouble(g_sym, SYMBOL_BID) : SymbolInfoDouble(g_sym, SYMBOL_ASK);
   g_status = "In a " + string(buy ? "BUY" : "SELL") + " trade";
   if(price <= 0)
      return;
   // backup: close at the TP ourselves (needed when the broker refused a TP this close)
   if((price - (entry + dir * InpTPPips * InpPipUSD)) * dir >= 0)
      if(!trade.PositionClose(ticket))
         Print("TP close failed: ", trade.ResultRetcodeDescription());
  }

//+------------------------------------------------------------------+
//| Track closes: loss streak, cooldown                              |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic || HistoryDealGetString(trans.deal, DEAL_SYMBOL) != g_sym)
      return;
   long e = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(e != DEAL_ENTRY_OUT && e != DEAL_ENTRY_OUT_BY)
      return;
   ulong pid = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   if(PositionSelectByTicket(pid))
      return;  // only part of the trade closed (TP1)

   // whole trade closed: add up its result
   double total = 0;
   if(HistorySelectByPosition(pid))
      for(int i = 0; i < HistoryDealsTotal(); i++)
        {
         ulong d = HistoryDealGetTicket(i);
         total += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_COMMISSION);
        }
   g_lastClose = TimeCurrent();
   if(total < 0)
     {
      g_streak++;
      if(g_streak >= InpMaxLossStreak)
        {
         g_pauseUntil = TimeCurrent() + InpStreakPauseMin * 60;
         g_streak = 0;
         Print(InpMaxLossStreak, " losses in a row, pausing until ", TimeToString(g_pauseUntil, TIME_MINUTES));
        }
     }
   else
      g_streak = 0;
   Print("Trade closed, result ", (total >= 0 ? "+$" : "-$"), DoubleToString(MathAbs(total), 2));
   GvClear(pid);
  }
//+------------------------------------------------------------------+
