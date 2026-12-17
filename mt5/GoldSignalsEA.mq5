//+------------------------------------------------------------------+
//| GoldSignalsEA.mq5                                                |
//| Sends XAUUSD BUY/SELL signals, TP/SL hits and stats to Telegram. |
//| Signals only: this EA never opens or closes trades.             |
//+------------------------------------------------------------------+
#property copyright "Naro"
#property version   "1.00"

input string InpBotToken   = "";      // Telegram bot token (from @BotFather)
input string InpChatId     = "@goldnews8888"; // Telegram channel
input ENUM_TIMEFRAMES InpTF = PERIOD_M5; // Signal timeframe
input double InpSL         = 15.0;    // Stop loss distance ($)
input double InpTP1        = 5.0;     // TP1 distance ($)
input double InpTP2        = 7.0;     // TP2 distance ($)
input double InpTP3        = 10.0;    // TP3 distance ($)
input int    InpNewsBlock  = 30;      // No new signals this many minutes before/after red USD news
input double InpPip        = 0.10;    // Pip size for gold
input int    InpTimeOffset = 7;       // Your time zone vs UTC (Phnom Penh = 7)

int hFast, hSlow, hTrend, hRsi, hAtr, hH1;
datetime lastBar = 0;
string GV = "GoldSig_";

// ---- open trade state (kept in global variables so a restart keeps it) ----
bool   tOpen = false; int tDir = 0; double tEntry, tSL, tTP[3]; int tHits = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   hFast  = iMA(_Symbol, InpTF, 9, 0, MODE_EMA, PRICE_CLOSE);
   hSlow  = iMA(_Symbol, InpTF, 21, 0, MODE_EMA, PRICE_CLOSE);
   hTrend = iMA(_Symbol, InpTF, 50, 0, MODE_EMA, PRICE_CLOSE);
   hRsi   = iRSI(_Symbol, InpTF, 14, PRICE_CLOSE);
   hAtr   = iATR(_Symbol, InpTF, 14);
   hH1    = iMA(_Symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
   if(hFast==INVALID_HANDLE || hSlow==INVALID_HANDLE || hTrend==INVALID_HANDLE ||
      hRsi==INVALID_HANDLE || hAtr==INVALID_HANDLE || hH1==INVALID_HANDLE)
      return(INIT_FAILED);
   if(StringLen(InpBotToken) < 20)
   {
      Alert("GoldSignalsEA: please enter your Telegram bot token in the Inputs tab.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   LoadTrade();
   lastBar = iTime(_Symbol, InpTF, 0);   // don't fire on an old candle when attached
   EventSetTimer(5);
   Print("GoldSignalsEA started on ", _Symbol);
   return(INIT_SUCCEEDED);
}
void OnDeinit(const int reason) { EventKillTimer(); }

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
double Buf(int h, int shift, int count = 1)
{
   double v[]; ArraySetAsSeries(v, true);
   if(CopyBuffer(h, 0, shift, count, v) < count) return(EMPTY_VALUE);
   return(v[count-1]);
}
string Money(double v) { return("$" + DoubleToString(v, 2)); }
string LocalTime()
{
   datetime t = TimeGMT() + InpTimeOffset * 3600;
   return(TimeToString(t, TIME_DATE|TIME_MINUTES) + " (Phnom Penh)");
}
string UrlEncode(string s)
{
   uchar b[]; StringToCharArray(s, b, 0, WHOLE_ARRAY, CP_UTF8);
   string out = "";
   for(int i = 0; i < ArraySize(b) - 1; i++)
   {
      uchar c = b[i];
      if((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='-'||c=='_'||c=='.'||c=='~')
         out += CharToString(c);
      else out += StringFormat("%%%02X", c);
   }
   return(out);
}
bool Send(string text)
{
   string url = "https://api.telegram.org/bot" + InpBotToken + "/sendMessage";
   string body = "chat_id=" + UrlEncode(InpChatId) + "&parse_mode=HTML&disable_web_page_preview=true&text=" + UrlEncode(text);
   char data[], result[]; string hdrs;
   StringToCharArray(body, data, 0, StringLen(body));
   for(int attempt = 0; attempt < 3; attempt++)
   {
      ResetLastError();
      int code = WebRequest("POST", url, "Content-Type: application/x-www-form-urlencoded\r\n", 10000, data, result, hdrs);
      if(code == 200) return(true);
      if(code == -1)
      {
         Print("Telegram send failed, error ", GetLastError(),
               ". Add https://api.telegram.org in Tools > Options > Expert Advisors > Allow WebRequest.");
         return(false);
      }
      Print("Telegram HTTP ", code, ": ", CharArrayToString(result));
      Sleep(2000);
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Red-impact USD news from MT5's built-in economic calendar        |
//+------------------------------------------------------------------+
bool NewsNear(int minutes, string &title, datetime &when)
{
   MqlCalendarValue vals[];
   datetime now = TimeTradeServer();
   if(CalendarValueHistory(vals, now - minutes*60, now + minutes*60, NULL, "USD") <= 0) return(false);
   for(int i = 0; i < ArraySize(vals); i++)
   {
      MqlCalendarEvent ev;
      if(!CalendarEventById(vals[i].event_id, ev)) continue;
      if(ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;
      title = ev.name; when = vals[i].time;
      return(true);
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Stats (kept in terminal global variables)                        |
//+------------------------------------------------------------------+
double G(string k) { return(GlobalVariableCheck(GV+k) ? GlobalVariableGet(GV+k) : 0); }
void   S(string k, double v) { GlobalVariableSet(GV+k, v); }
string StatsText()
{
   int tp1=(int)G("tp1"), tp2=(int)G("tp2"), tp3=(int)G("tp3"), sl=(int)G("sl");
   int total = tp1+tp2+tp3+sl, wins=(int)G("wins"), losses=(int)G("losses");
   string rate = total > 0 ? StringFormat("%.0f%%", 100.0*wins/total) : "-";
   int r1 = tp1+tp2+tp3, r2 = tp2+tp3, r3 = tp3;
   string s = StringFormat("📊 <b>Stats:</b> %d win / %d loss  (win rate %s)\n", wins, losses, rate);
   s += StringFormat("TP1: %d / %d signals  (%s)\n", r1, total, total > 0 ? StringFormat("%.0f%%",100.0*r1/total) : "-");
   s += StringFormat("TP2: %d / %d signals  (%s)\n", r2, total, total > 0 ? StringFormat("%.0f%%",100.0*r2/total) : "-");
   s += StringFormat("TP3: %d / %d signals  (%s)\n", r3, total, total > 0 ? StringFormat("%.0f%%",100.0*r3/total) : "-");
   double won = G("pips_won"), lost = G("pips_lost");
   s += StringFormat("Pips won: +%.0f  |  Pips lost: -%.0f\nNet: <b>%+.0f pips</b>", won, lost, won - lost);
   return(s);
}

void SaveTrade()
{
   S("open", tOpen ? 1 : 0); S("dir", tDir); S("entry", tEntry); S("slp", tSL);
   S("tp1p", tTP[0]); S("tp2p", tTP[1]); S("tp3p", tTP[2]); S("hits", tHits);
}
void LoadTrade()
{
   tOpen = G("open") == 1; tDir = (int)G("dir"); tEntry = G("entry"); tSL = G("slp");
   tTP[0] = G("tp1p"); tTP[1] = G("tp2p"); tTP[2] = G("tp3p"); tHits = (int)G("hits");
}

//+------------------------------------------------------------------+
//| Confidence score and risk level (rule-based, not a probability)  |
//+------------------------------------------------------------------+
void Assess(int d, int &score, string &risk, string &notes)
{
   score = 40; notes = "";
   double c1 = iClose(_Symbol, InpTF, 1), e50 = Buf(hTrend, 1), e50o = Buf(hTrend, 6);
   double atr = Buf(hAtr, 1), rsi = Buf(hRsi, 1);
   double atrAvg = 0; double a[]; ArraySetAsSeries(a, true);
   if(CopyBuffer(hAtr, 0, 1, 100, a) == 100) { for(int i=0;i<100;i++) atrAvg += a[i]; atrAvg /= 100; }
   double vol = atrAvg > 0 ? atr/atrAvg : 1.0;

   double dist = atr > 0 ? d*(c1 - e50)/atr : 0;
   if(dist > 0) { score += (int)MathMin(15, MathRound(dist*5)); notes += "✅ Price on the right side of EMA 50\n"; }
   if(d*(e50 - e50o) > 0) { score += 10; notes += "✅ Short-term trend slope agrees\n"; }
   else { score -= 5; notes += "⚠️ Short-term trend slope is flat/against\n"; }
   double rs = d > 0 ? rsi : 100 - rsi;
   if(rs >= 55 && rs <= 70) { score += 10; notes += StringFormat("✅ RSI %.0f shows healthy momentum\n", rsi); }
   else if(rs > 75) { score -= 10; notes += StringFormat("⚠️ RSI %.0f is stretched\n", rsi); }
   double h1c = iClose(_Symbol, PERIOD_H1, 1), h1e = Buf(hH1, 1);
   if(h1e != EMPTY_VALUE)
   {
      if(d*(h1c - h1e) > 0) { score += 15; notes += "✅ 1-hour trend agrees\n"; }
      else { score -= 15; notes += "⚠️ 1-hour trend is against this trade\n"; }
   }
   if(vol > 1.5) { score -= 10; notes += StringFormat("⚠️ Volatility is high (%.1fx normal)\n", vol); }
   string nt; datetime nw; bool later = NewsNear(180, nt, nw);
   score = (int)MathMax(5, MathMin(95, score));
   if(vol > 1.5 || score < 45) risk = "🔴 HIGH";
   else if(score >= 70 && vol < 1.1 && !later) risk = "🟢 LOW";
   else risk = "🟡 MEDIUM";
   if(later) notes += "⚠️ Red news later: " + nt + "\n";
}

//+------------------------------------------------------------------+
//| Signal check on each new closed candle                           |
//+------------------------------------------------------------------+
void CheckSignal()
{
   if(tOpen) return;                                   // one trade at a time
   string nt; datetime nw;
   if(NewsNear(InpNewsBlock, nt, nw)) { Print("News window (", nt, "): no new signals"); return; }

   // cross on candle 2, confirmed by candle 1 closing further in the same direction
   double f3 = Buf(hFast, 3), s3 = Buf(hSlow, 3), f2 = Buf(hFast, 2), s2 = Buf(hSlow, 2);
   double t2 = Buf(hTrend, 2), r2 = Buf(hRsi, 2);
   double c2 = iClose(_Symbol, InpTF, 2), c1 = iClose(_Symbol, InpTF, 1);
   if(f3==EMPTY_VALUE || s3==EMPTY_VALUE || t2==EMPTY_VALUE || r2==EMPTY_VALUE) return;
   int d = 0;
   if(f3 <= s3 && f2 > s2 && c2 > t2 && r2 > 50 && c1 > c2) d = 1;
   if(f3 >= s3 && f2 < s2 && c2 < t2 && r2 < 50 && c1 < c2) d = -1;
   if(d == 0) return;

   double entry = SymbolInfoDouble(_Symbol, d > 0 ? SYMBOL_ASK : SYMBOL_BID);
   tDir = d; tEntry = entry; tSL = entry - d*InpSL;
   tTP[0] = entry + d*InpTP1; tTP[1] = entry + d*InpTP2; tTP[2] = entry + d*InpTP3;
   tHits = 0; tOpen = true; SaveTrade();

   int score; string risk, notes; Assess(d, score, risk, notes);
   string msg = (d > 0 ? "🟢 <b>BUY SIGNAL  XAUUSD</b>\n" : "🔴 <b>SELL SIGNAL  XAUUSD</b>\n");
   msg += "Entry: <b>" + Money(entry) + "</b>\n";
   msg += StringFormat("Stop loss: <b>%s</b>  (-%.0f pips)\n", Money(tSL), InpSL/InpPip);
   msg += StringFormat("TP1: <b>%s</b>  (+%.0f pips)\n", Money(tTP[0]), InpTP1/InpPip);
   msg += StringFormat("TP2: <b>%s</b>  (+%.0f pips)\n", Money(tTP[1]), InpTP2/InpPip);
   msg += StringFormat("TP3: <b>%s</b>  (+%.0f pips)\n\n", Money(tTP[2]), InpTP3/InpPip);
   msg += StringFormat("Confidence: <b>%d%%</b>   |   Risk: <b>%s</b>\n", score, risk) + notes + "\n";
   msg += "Time: " + LocalTime() + "\n<i>Confidence is a rule-based score, not a win probability. Not financial advice.</i>";
   Send(msg);
}

//+------------------------------------------------------------------+
//| Watch the open trade on every price update                       |
//+------------------------------------------------------------------+
void CloseTrade(string head, double price)
{
   double tps[3]; tps[0] = InpTP1; tps[1] = InpTP2; tps[2] = InpTP3;
   double stopP = (tSL - tEntry) * tDir;
   double sum = 0;
   for(int k = 0; k < 3; k++) sum += (k < tHits) ? tps[k] : stopP;
   double pips = sum / 3.0 / InpPip;
   string key = tHits == 0 ? "sl" : StringFormat("tp%d", tHits);
   S(key, G(key) + 1);
   if(pips > 0) S("wins", G("wins") + 1); else S("losses", G("losses") + 1);
   if(pips >= 0) S("pips_won", G("pips_won") + pips); else S("pips_lost", G("pips_lost") - pips);
   tOpen = false; SaveTrade();
   double move = (price - tEntry) * tDir;
   string msg = head + StringFormat("\nResult: <b>%+.0f pips</b>\nPrice: <b>%s</b>  (%+.0f pips)\nEntry: %s\nTime: %s\n\n",
                                    pips, Money(price), move/InpPip, Money(tEntry), LocalTime());
   Send(msg + StatsText());
}
void WatchTrade()
{
   if(!tOpen) return;
   double price = SymbolInfoDouble(_Symbol, tDir > 0 ? SYMBOL_BID : SYMBOL_ASK);  // price you would close at
   string side = tDir > 0 ? "BUY" : "SELL";
   if((tDir > 0 && price <= tSL) || (tDir < 0 && price >= tSL))
   {
      string head = "❌ <b>" + side + " XAUUSD STOP LOSS hit</b>";
      if(tHits > 0) head += StringFormat("\nTP%d was taken earlier.", tHits);
      CloseTrade(head, price);
      return;
   }
   int hits = tHits;
   while(hits < 3 && ((tDir > 0 && price >= tTP[hits]) || (tDir < 0 && price <= tTP[hits]))) hits++;
   if(hits == tHits) return;
   tHits = hits; SaveTrade();
   if(hits == 3) { CloseTrade("🎯🎯🎯 <b>" + side + " XAUUSD TP3 hit</b>\nAll targets reached, trade closed.", price); return; }
   string icons = hits == 1 ? "🎯" : "🎯🎯";
   double move = (price - tEntry) * tDir;
   Send(StringFormat("%s <b>%s XAUUSD TP%d hit</b>\nNext target TP%d %s.\nPrice: <b>%s</b>  (%+.0f pips)\nEntry: %s\nTime: %s",
                     icons, side, hits, hits + 1, Money(tTP[hits]), Money(price), move/InpPip, Money(tEntry), LocalTime()));
}

//+------------------------------------------------------------------+
void OnTick()
{
   WatchTrade();
   datetime bar = iTime(_Symbol, InpTF, 0);
   if(bar != lastBar) { lastBar = bar; CheckSignal(); }
}
void OnTimer() { OnTick(); }   // keeps checking even when ticks are slow
//+------------------------------------------------------------------+
