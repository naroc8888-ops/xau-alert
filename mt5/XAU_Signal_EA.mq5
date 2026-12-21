//+------------------------------------------------------------------+
//| XAU_Signal_EA.mq5                                                |
//| Auto-trades gold with the same rules as the xau-alert Telegram   |
//| bot:                                                             |
//|   - 15m candles, EMA 9 crosses EMA 21 on the last closed candle  |
//|   - BUY only if close > EMA 50 and RSI(14) > 50                  |
//|   - SELL only if close < EMA 50 and RSI(14) < 50                 |
//|   - Stop loss $15, TP1 +$5, TP2 +$7, TP3 +$10                    |
//|   - 1/3 closes at each TP; SL to entry after TP1, to TP1 after   |
//|     TP2                                                          |
//|   - One trade at a time                                          |
//| Test on a DEMO account first. Not financial advice.              |
//+------------------------------------------------------------------+
#property copyright "xau-alert"
#property version   "1.10"

#include <Trade/Trade.mqh>

//--- Settings shown in the EA's "Inputs" tab
input group "Market"
input string          InpSymbol        = "XAUUSDm";   // Gold symbol (Exness Standard = XAUUSDm, empty = chart symbol)
input ENUM_TIMEFRAMES InpTimeframe     = PERIOD_M15;  // Signal timeframe

input group "Trade size and risk"
input double          InpLots          = 0.03;        // Total lot size (split into 3 equal parts)
input double          InpStopUSD       = 15.0;        // Stop loss distance in $ (price)
input double          InpTP1USD        = 5.0;         // TP1 distance in $
input double          InpTP2USD        = 7.0;         // TP2 distance in $
input double          InpTP3USD        = 10.0;        // TP3 distance in $
input double          InpMaxSpreadUSD  = 1.0;         // Skip a signal if the spread is wider than this ($)
input int             InpSlippagePts   = 50;          // Max slippage in points
input long            InpMagic         = 920921;      // Magic number (ID for this robot's trades)

input group "Signal"
input int             InpFastEMA       = 9;           // Fast EMA
input int             InpSlowEMA       = 21;          // Slow EMA
input int             InpTrendEMA      = 50;          // Trend EMA
input int             InpRSIPeriod     = 14;          // RSI period
input double          InpRSILevel      = 50.0;        // RSI level

input group "News pause"
input bool            InpNewsPause     = true;        // No new trades around red (high-impact) USD news
input int             InpNewsBeforeMin = 30;          // Minutes before the news
input int             InpNewsAfterMin  = 30;          // Minutes after the news

input group "Telegram alerts (optional)"
input bool            InpTelegram      = false;       // Send Telegram alerts
input string          InpTgToken       = "";          // Bot token (from @BotFather)
input string          InpTgChatId      = "";          // Chat or channel id (e.g. -100123... or @mychannel)
input double          InpPipSize       = 0.1;         // Pip size for messages (gold: $0.10)

//--- Globals
CTrade   trade;
string   g_sym;
int      g_hFast = INVALID_HANDLE, g_hSlow = INVALID_HANDLE, g_hTrend = INVALID_HANDLE, g_hRsi = INVALID_HANDLE;
datetime g_lastBar = 0;
double   g_part = 0.0;        // lot size closed at TP1 and at TP2
int      g_digits = 2;
bool     g_tgWarned = false;

//+------------------------------------------------------------------+
//| Small helpers                                                    |
//+------------------------------------------------------------------+
string Emoji(ushort hi, ushort lo = 0)
  {
   ushort a[2];
   a[0] = hi;
   a[1] = lo;
   return ShortArrayToString(a, 0, lo == 0 ? 1 : 2);
  }
string E_GREEN()  { return Emoji(0xD83D, 0xDFE2); }
string E_RED()    { return Emoji(0xD83D, 0xDD34); }
string E_TARGET() { return Emoji(0xD83C, 0xDFAF); }
string E_CROSS()  { return Emoji(0x274C); }
string E_CHECK()  { return Emoji(0x2705); }
string E_WHITE()  { return Emoji(0x26AA); }

string Px(double p)   { return DoubleToString(p, g_digits); }
string Pips(double d) { return DoubleToString(MathAbs(d) / InpPipSize, 0); }
double Norm(double p) { return NormalizeDouble(p, g_digits); }

string PhnomPenhTime()
  {
   return TimeToString(TimeGMT() + 7 * 3600, TIME_DATE | TIME_MINUTES) + " (Phnom Penh)";
  }

string GvName(ulong ticket, string key)
  {
   return "XAUEA_" + IntegerToString(InpMagic) + "_" + IntegerToString((long)ticket) + "_" + key;
  }
int GetHits(ulong ticket)
  {
   string n = GvName(ticket, "hits");
   return GlobalVariableCheck(n) ? (int)GlobalVariableGet(n) : 0;
  }
void SetHits(ulong ticket, int hits) { GlobalVariableSet(GvName(ticket, "hits"), hits); }
void ClearGv(ulong ticket)           { GlobalVariableDel(GvName(ticket, "hits")); }

string UrlEncode(string s)
  {
   uchar b[];
   int n = StringToCharArray(s, b, 0, WHOLE_ARRAY, CP_UTF8);
   string out = "";
   for(int i = 0; i < n; i++)
     {
      uchar c = b[i];
      if(c == 0)
         break;
      if((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
         c == '-' || c == '_' || c == '.' || c == '~')
         out += CharToString(c);
      else
         out += StringFormat("%%%02X", c);
     }
   return out;
  }

//+------------------------------------------------------------------+
//| Telegram                                                         |
//+------------------------------------------------------------------+
void SendTelegram(string text)
  {
   Print(text);
   if(!InpTelegram || InpTgToken == "" || InpTgChatId == "")
      return;
   if(MQLInfoInteger(MQL_TESTER))
      return;  // WebRequest is not allowed in the Strategy Tester
   string url  = "https://api.telegram.org/bot" + InpTgToken + "/sendMessage";
   string body = "chat_id=" + UrlEncode(InpTgChatId) +
                 "&parse_mode=HTML&disable_web_page_preview=true&text=" + UrlEncode(text);
   char post[], result[];
   string resHeaders;
   int n = StringToCharArray(body, post, 0, WHOLE_ARRAY, CP_UTF8);
   if(n > 0 && post[n - 1] == 0)
      ArrayResize(post, n - 1);
   ResetLastError();
   int code = WebRequest("POST", url, "Content-Type: application/x-www-form-urlencoded\r\n",
                         5000, post, result, resHeaders);
   if(code == -1)
     {
      int err = GetLastError();
      if(!g_tgWarned)
        {
         g_tgWarned = true;
         Alert("XAU EA: Telegram blocked (error ", err, "). In MT5 open Tools > Options > Expert Advisors, ",
               "tick 'Allow WebRequest for listed URL' and add https://api.telegram.org");
        }
      return;
     }
   if(code != 200)
      Print("Telegram error ", code, ": ", CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8));
  }

//+------------------------------------------------------------------+
//| Red USD news check (uses MT5's built-in economic calendar)       |
//| Returns true if a high-impact USD event is within the window.    |
//+------------------------------------------------------------------+
bool NewsBlocked(string &eventName, datetime &eventTime)
  {
   if(!InpNewsPause || MQLInfoInteger(MQL_TESTER))
      return false;
   datetime now = TimeTradeServer();
   MqlCalendarValue vals[];
   ResetLastError();
   int n = CalendarValueHistory(vals, now - InpNewsAfterMin * 60, now + InpNewsBeforeMin * 60, NULL, "USD");
   if(n < 0)
     {
      Print("News calendar not available (error ", GetLastError(), "), trading without news pause");
      return false;
     }
   for(int i = 0; i < n; i++)
     {
      MqlCalendarEvent ev;
      if(!CalendarEventById(vals[i].event_id, ev))
         continue;
      if(ev.importance != CALENDAR_IMPORTANCE_HIGH)
         continue;
      eventName = ev.name;
      eventTime = vals[i].time;
      return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
//| Find this robot's open position on the gold symbol               |
//+------------------------------------------------------------------+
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
//| Init / deinit                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_sym = (InpSymbol == "") ? _Symbol : InpSymbol;
   if(!SymbolSelect(g_sym, true))
     {
      Alert("XAU EA: symbol '", g_sym, "' not found. Check the gold symbol name in Market Watch ",
            "(Exness: XAUUSDm on Standard, XAUUSD on Pro/Raw) and set it in the Inputs tab.");
      return INIT_PARAMETERS_INCORRECT;
     }
   g_digits = (int)SymbolInfoInteger(g_sym, SYMBOL_DIGITS);

   if(!(InpTP1USD < InpTP2USD && InpTP2USD < InpTP3USD) || InpTP1USD <= 0 || InpStopUSD <= 0)
     {
      Alert("XAU EA: TP1 < TP2 < TP3 and stop loss must be above 0.");
      return INIT_PARAMETERS_INCORRECT;
     }

   double step = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_STEP);
   double minv = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MIN);
   g_part = MathFloor(InpLots / 3.0 / step + 1e-9) * step;
   g_part = NormalizeDouble(g_part, 8);
   if(g_part < minv)
     {
      Alert("XAU EA: lot size ", DoubleToString(InpLots, 2), " is too small to split into 3 parts. ",
            "Use at least ", DoubleToString(minv * 3, 2), " lots.");
      return INIT_PARAMETERS_INCORRECT;
     }

   g_hFast  = iMA(g_sym, InpTimeframe, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hSlow  = iMA(g_sym, InpTimeframe, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hTrend = iMA(g_sym, InpTimeframe, InpTrendEMA, 0, MODE_EMA, PRICE_CLOSE);
   g_hRsi   = iRSI(g_sym, InpTimeframe, InpRSIPeriod, PRICE_CLOSE);
   if(g_hFast == INVALID_HANDLE || g_hSlow == INVALID_HANDLE || g_hTrend == INVALID_HANDLE || g_hRsi == INVALID_HANDLE)
     {
      Alert("XAU EA: could not create indicators.");
      return INIT_FAILED;
     }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippagePts);
   trade.SetTypeFillingBySymbol(g_sym);

   g_lastBar = 0;  // the first candle seen is only remembered, old signals are never traded
   EventSetTimer(1);

   string acct = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_DEMO) ? "DEMO" : "REAL";
   SendTelegram("<b>XAU robot started</b> on " + g_sym + " (" + acct + " account)\n" +
                "Lots " + DoubleToString(InpLots, 2) + ", SL $" + DoubleToString(InpStopUSD, 2) +
                ", TPs $" + DoubleToString(InpTP1USD, 2) + " / $" + DoubleToString(InpTP2USD, 2) +
                " / $" + DoubleToString(InpTP3USD, 2));
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   IndicatorRelease(g_hFast);
   IndicatorRelease(g_hSlow);
   IndicatorRelease(g_hTrend);
   IndicatorRelease(g_hRsi);
  }

void OnTick()  { Run(); }
void OnTimer() { Run(); }

void Run()
  {
   if(FindPosition() != 0)
      ManageTrade();
   CheckSignal();
  }

//+------------------------------------------------------------------+
//| New closed candle -> look for a signal                           |
//+------------------------------------------------------------------+
void CheckSignal()
  {
   datetime t0 = iTime(g_sym, InpTimeframe, 0);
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
      Print("Trade still open, skipping new signals");
      return;
     }

   double f[], s[], tr[], r[];
   ArraySetAsSeries(f, true);
   ArraySetAsSeries(s, true);
   ArraySetAsSeries(tr, true);
   ArraySetAsSeries(r, true);
   // index 0 = last closed candle, index 1 = the candle before it
   if(CopyBuffer(g_hFast, 0, 1, 2, f) != 2 || CopyBuffer(g_hSlow, 0, 1, 2, s) != 2 ||
      CopyBuffer(g_hTrend, 0, 1, 1, tr) != 1 || CopyBuffer(g_hRsi, 0, 1, 1, r) != 1)
     {
      g_lastBar = prev;  // data not ready yet, try again on the next tick
      return;
     }
   double close1 = iClose(g_sym, InpTimeframe, 1);

   bool up   = f[1] <= s[1] && f[0] > s[0];
   bool down = f[1] >= s[1] && f[0] < s[0];
   int dir = 0;
   if(up && close1 > tr[0] && r[0] > InpRSILevel)
      dir = 1;
   else if(down && close1 < tr[0] && r[0] < InpRSILevel)
      dir = -1;
   if(dir == 0)
     {
      Print("No signal on candle ", TimeToString(iTime(g_sym, InpTimeframe, 1)));
      return;
     }
   OpenTrade(dir, r[0]);
  }

//+------------------------------------------------------------------+
//| Open a trade with SL and the final TP at the broker              |
//+------------------------------------------------------------------+
void OpenTrade(int dir, double rsi)
  {
   string side = dir > 0 ? "BUY" : "SELL";
   string newsName;
   datetime newsTime;
   if(NewsBlocked(newsName, newsTime))
     {
      SendTelegram(side + " signal on " + g_sym + " skipped: red USD news \"" + newsName + "\" at " +
                   TimeToString(newsTime + (TimeGMT() - TimeTradeServer()) + 7 * 3600, TIME_MINUTES) +
                   " Phnom Penh time. No new trades " + IntegerToString(InpNewsBeforeMin) + " min before to " +
                   IntegerToString(InpNewsAfterMin) + " min after.");
      return;
     }
   double ask = SymbolInfoDouble(g_sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(g_sym, SYMBOL_BID);
   if(ask - bid > InpMaxSpreadUSD)
     {
      SendTelegram(side + " signal on " + g_sym + " skipped: spread $" + DoubleToString(ask - bid, 2) +
                   " is above the $" + DoubleToString(InpMaxSpreadUSD, 2) + " limit.");
      return;
     }
   double px = dir > 0 ? ask : bid;
   double sl = Norm(px - dir * InpStopUSD);
   double tp = Norm(px + dir * InpTP3USD);
   bool ok = dir > 0 ? trade.Buy(InpLots, g_sym, 0, sl, tp, "XAU EA")
                     : trade.Sell(InpLots, g_sym, 0, sl, tp, "XAU EA");
   uint rc = trade.ResultRetcode();
   if(!ok || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED && rc != TRADE_RETCODE_DONE_PARTIAL))
     {
      SendTelegram(side + " signal on " + g_sym + " but the order failed: " +
                   IntegerToString(rc) + " " + trade.ResultRetcodeDescription());
      return;
     }

   // Re-set SL/TP from the actual fill price so every level is measured from the real entry
   ulong ticket = FindPosition();
   if(ticket == 0)
      return;
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   sl = Norm(entry - dir * InpStopUSD);
   tp = Norm(entry + dir * InpTP3USD);
   if(MathAbs(PositionGetDouble(POSITION_SL) - sl) > SymbolInfoDouble(g_sym, SYMBOL_POINT) / 2 ||
      MathAbs(PositionGetDouble(POSITION_TP) - tp) > SymbolInfoDouble(g_sym, SYMBOL_POINT) / 2)
      trade.PositionModify(ticket, sl, tp);
   SetHits(ticket, 0);

   string msg = (dir > 0 ? E_GREEN() + " <b>BUY placed  " : E_RED() + " <b>SELL placed  ") + g_sym + "</b>\n" +
                "Entry: <b>$" + Px(entry) + "</b>  (" + DoubleToString(PositionGetDouble(POSITION_VOLUME), 2) + " lots)\n" +
                "Stop loss: <b>$" + Px(sl) + "</b>  (-" + Pips(InpStopUSD) + " pips)\n" +
                "TP1: <b>$" + Px(entry + dir * InpTP1USD) + "</b>  (+" + Pips(InpTP1USD) + " pips)\n" +
                "TP2: <b>$" + Px(entry + dir * InpTP2USD) + "</b>  (+" + Pips(InpTP2USD) + " pips)\n" +
                "TP3: <b>$" + Px(entry + dir * InpTP3USD) + "</b>  (+" + Pips(InpTP3USD) + " pips)\n" +
                "RSI " + DoubleToString(rsi, 1) + "\n" +
                "Time: " + PhnomPenhTime() + "\n<i>Automated trade, not financial advice.</i>";
   SendTelegram(msg);
  }

//+------------------------------------------------------------------+
//| Partial closes at TP1/TP2/TP3 and stop moves                     |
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
   double price = buy ? SymbolInfoDouble(g_sym, SYMBOL_BID) : SymbolInfoDouble(g_sym, SYMBOL_ASK);
   if(price <= 0)
      return;
   double tps[3];
   tps[0] = entry + dir * InpTP1USD;
   tps[1] = entry + dir * InpTP2USD;
   tps[2] = entry + dir * InpTP3USD;
   int hits = GetHits(ticket);
   string side = buy ? "BUY" : "SELL";

   while(hits < 3 && (price - tps[hits]) * dir >= 0)
     {
      if(hits < 2 && vol - g_part > SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MIN) / 2)
        {
         if(!trade.PositionClosePartial(ticket, g_part))
           {
            Print("Partial close failed: ", trade.ResultRetcodeDescription());
            return;
           }
         hits++;
         SetHits(ticket, hits);
         vol -= g_part;
         SendTelegram(E_TARGET() + (hits == 2 ? E_TARGET() : "") + " <b>" + side + " " + g_sym +
                      " TP" + IntegerToString(hits) + " hit</b>\n" +
                      "Closed " + DoubleToString(g_part, 2) + " lots at $" + Px(price) + ". " +
                      "Stop moved to " + (hits == 1 ? "entry $" + Px(entry) : "TP1 $" + Px(tps[0])) + ".\n" +
                      "Next target TP" + IntegerToString(hits + 1) + " $" + Px(tps[hits]) + ".");
         if(!PositionSelectByTicket(ticket))
            return;
        }
      else
        {
         // last part (TP3), or the remaining volume is too small to split further
         SetHits(ticket, 3);
         if(!trade.PositionClose(ticket))
           {
            SetHits(ticket, hits);
            Print("Close failed: ", trade.ResultRetcodeDescription());
            return;
           }
         SendTelegram(E_TARGET() + E_TARGET() + E_TARGET() + " <b>" + side + " " + g_sym + " TP3 hit</b>\n" +
                      "All targets reached, trade closed at $" + Px(price) + ".");
         ClearGv(ticket);
         return;
        }
     }

   // Make sure the stop is where it should be for the TPs already taken
   if(hits >= 1)
     {
      double want = Norm(hits == 1 ? entry : tps[0]);
      bool slBehind = (curSL == 0) || ((want - curSL) * dir > SymbolInfoDouble(g_sym, SYMBOL_POINT) / 2);
      if(slBehind)
        {
         if((price - want) * dir <= 0)
           {
            // price is already past the new stop level: close at market
            if(trade.PositionClose(ticket))
               SendTelegram(E_WHITE() + " <b>" + side + " " + g_sym + " closed at $" + Px(price) +
                            "</b>\nPrice came back to the moved stop.");
            ClearGv(ticket);
            return;
           }
         if(!trade.PositionModify(ticket, want, curTP))
            Print("Stop move failed: ", trade.ResultRetcodeDescription());
        }
     }
  }

//+------------------------------------------------------------------+
//| Alerts when the broker closes the trade at SL or TP              |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic)
      return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != g_sym)
      return;
   long entryType = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entryType != DEAL_ENTRY_OUT && entryType != DEAL_ENTRY_OUT_BY)
      return;
   long reason = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   ulong posId = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   double price  = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                   HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   long dealType = HistoryDealGetInteger(trans.deal, DEAL_TYPE);
   string side = (dealType == DEAL_TYPE_SELL) ? "BUY" : "SELL";  // closing a BUY is a SELL deal
   string pl = "Result of this part: " + (profit >= 0 ? "+$" : "-$") + DoubleToString(MathAbs(profit), 2);
   int hits = GetHits(posId);

   if(reason == DEAL_REASON_SL)
     {
      string head;
      if(hits == 0)
         head = E_CROSS() + " <b>" + side + " " + g_sym + " STOP LOSS hit</b>";
      else if(hits == 1)
         head = E_WHITE() + " <b>" + side + " " + g_sym + " closed at break-even</b>\nTP1 was taken earlier.";
      else
         head = E_CHECK() + " <b>" + side + " " + g_sym + " closed at TP1 (trailing stop)</b>\nTP2 was taken earlier.";
      SendTelegram(head + "\nClosed at $" + Px(price) + ". " + pl);
      ClearGv(posId);
     }
   else if(reason == DEAL_REASON_TP)
     {
      SendTelegram(E_TARGET() + E_TARGET() + E_TARGET() + " <b>" + side + " " + g_sym + " TP3 hit</b>\n" +
                   "All targets reached, trade closed at $" + Px(price) + ". " + pl);
      ClearGv(posId);
     }
   else if(reason == DEAL_REASON_SO)
     {
      SendTelegram(E_CROSS() + " <b>" + side + " " + g_sym + " closed by STOP OUT</b> (low margin) at $" +
                   Px(price) + ". " + pl);
      ClearGv(posId);
     }
   else if(reason == DEAL_REASON_CLIENT || reason == DEAL_REASON_MOBILE || reason == DEAL_REASON_WEB)
     {
      SendTelegram(side + " " + g_sym + " closed by hand at $" + Px(price) + ". " + pl);
     }
  }
//+------------------------------------------------------------------+
