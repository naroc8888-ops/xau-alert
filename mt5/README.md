# XAU auto-entry robot for Exness MT5 (Windows and Mac)

This robot trades gold by itself inside the Exness MetaTrader 5 app. It uses the same rules as the Telegram signal bot:

- It checks every closed 15-minute candle.
- **BUY** when EMA 9 crosses above EMA 21, price is above EMA 50 and RSI is above 50.
- **SELL** when EMA 9 crosses below EMA 21, price is below EMA 50 and RSI is below 50.
- Stop loss $15. TP1 +$5, TP2 +$7, TP3 +$10.
- It closes 1/3 of the trade at each TP. After TP1 the stop moves to the entry price. After TP2 the stop moves to TP1.
- Only one trade at a time.
- No new trades from 30 minutes before to 30 minutes after red (high-impact) USD news. It uses MT5's own news calendar. An open trade keeps running.

> **Always test on an Exness DEMO account first, for at least 1 to 2 weeks.** Automated trading can lose money. This is not financial advice.

## What you need to know first

- MT5 must stay open and your computer must stay awake, or the robot can't trade.
  - **Windows:** Settings > System > Power & battery > Screen and sleep: set "When plugged in, put my device to sleep after" to **Never**.
  - **Mac:** System Settings > Lock Screen / Battery: stop the Mac from sleeping while plugged in.
- Run the robot on **one computer only**. If it runs on your PC and your Mac at the same time on the same account, it can open two trades.
- The stop loss and TP3 are saved at Exness, so they still work if your computer is off. TP1 and TP2 partial closes and the stop moves only happen while MT5 is running.
- Use a lot size that splits into 3 equal parts: 0.03, 0.06, 0.09 and so on. The smallest is 0.03.
- Rough risk with 0.03 lots: a full stop loss costs about $45. With 0.06 lots, about $90.

## Step 0 (Windows): Install MT5

1. In your Exness Personal Area, go to **Trading** (or Platforms) and download **MetaTrader 5 for Windows**. Or download it from the Exness website's MetaTrader 5 page.
2. Run the installer and open MetaTrader 5.
3. Click **File > Login to Trade Account**. Type your Exness MT5 account number and password, and pick the server shown for that account in your Exness Personal Area (for example *Exness-MT5Trial* for demo).

## Step 1: Open a demo account

1. In the Exness website or app, open a **Demo** MT5 account (Standard).
2. In MT5, log in to that demo account (File > Login to Trade Account).

## Step 2: Put the robot file into MT5

1. Download `XAU_Signal_EA.mq5` from the [GitHub page](https://github.com/naroc8888-ops/xau-alert/blob/claude/project-thread-csufnc/mt5/XAU_Signal_EA.mq5) (click the download button at the top right of the code).
2. In MT5, click **File > Open Data Folder**. A File Explorer (Windows) or Finder (Mac) window opens.
3. Open the folder **MQL5**, then **Experts**.
4. Drag `XAU_Signal_EA.mq5` into the **Experts** folder.

## Step 3: Compile it

1. In MT5, click **Tools > MetaQuotes Language Editor**, or press **F4** on Windows (this opens MetaEditor).
2. On the left (Navigator), open **Experts** and double-click **XAU_Signal_EA.mq5**.
3. Click **Compile** in the top toolbar.
4. At the bottom, it should say **0 errors**. If it shows errors, take a screenshot and send it to me.
5. Close MetaEditor.

## Step 4: Turn on Algo Trading

1. In MT5, click the **Algo Trading** button in the top toolbar so it turns **green**.
2. Go to **Tools > Options > Expert Advisors** (Windows: Ctrl+O; on Mac it may be **MetaTrader 5 > Settings**) and tick **Allow algorithmic trading**.

## Step 5: Attach the robot to a gold chart

1. In **Market Watch**, find **XAUUSDm** (right-click > Symbols if you don't see it). Right-click it > **Chart Window**.
2. Set the chart to **M15** (any timeframe works, but M15 is easiest to watch).
3. In **Navigator** (View > Navigator, or Ctrl+N on Windows), open **Expert Advisors**, and drag **XAU_Signal_EA** onto the chart.
4. In the window that opens:
   - **Common** tab: tick **Allow Algo Trading**.
   - **Inputs** tab: check the settings (see below). If your gold symbol is called **XAUUSD** (Pro or Raw accounts), change *Gold symbol* to `XAUUSD`.
5. Click **OK**. A small hat icon appears at the top right of the chart. If it is blue, the robot is running.

You can see what the robot is doing in the **Toolbox** at the bottom, on the **Experts** tab.

## Step 6 (optional): Telegram alerts from the robot

1. Go to **Tools > Options > Expert Advisors** and tick **Allow WebRequest for listed URL**.
2. Add this address to the list: `https://api.telegram.org` and click OK.
3. Right-click the chart > **Expert List** > select the robot > **Properties** > **Inputs**:
   - *Send Telegram alerts*: `true`
   - *Bot token*: the same bot token your signal bot uses
   - *Chat or channel id*: the same chat id your signal bot uses
4. Click OK. You should get a "XAU robot started" message in Telegram.

## Settings (Inputs tab)

| Setting | Default | What it does |
|---|---|---|
| Gold symbol | XAUUSDm | Exness Standard name for gold. Use XAUUSD on Pro/Raw. |
| Total lot size | 0.03 | Split into 3 equal parts, one closed at each TP. |
| Stop loss distance | 15 | $15 below a BUY entry, $15 above a SELL entry. |
| TP1 / TP2 / TP3 | 5 / 7 / 10 | Targets in $ from the entry price. |
| Max spread | 1.0 | Skips a signal if the spread is wider than $1 (for example during news). |
| News pause | true | No new trades 30 min before to 30 min after red USD news. |
| Minutes before / after | 30 / 30 | Size of the news pause window. |
| Magic number | 920921 | ID for this robot's trades. Leave it as is. |

## Turning it off

Click the **Algo Trading** button so it turns red (stops all robots), or right-click the chart > **Expert List** > **Remove**.

## Good to know

- In the **Experts** tab you'll see a line when a signal is skipped because of news.
- When the robot starts, it waits for the next 15-minute candle to close. It never jumps into an old signal.
- If you close a trade by hand, the robot leaves it closed and waits for the next signal.
- The robot's signals use Exness prices, so they can be a little different from the Telegram bot's signals, which use another price feed.
