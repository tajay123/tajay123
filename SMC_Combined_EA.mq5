//+------------------------------------------------------------------+
//|                                              SMC_Combined_EA.mq5 |
//|  10RR (OB + trend line engine) merged with SMC Sweep/iFVG/CISD   |
//|                                                                  |
//|  STRATEGY 1 - OB retest (magic InpMagic)                         |
//|   Swing structure -> BOS/CHOCH -> order block -> first retest    |
//|   in the bias direction with a confirming candle.                |
//|                                                                  |
//|  STRATEGY 2 - Trend line break / retest (magic InpTLMagic)       |
//|   SELL when a rising support line breaks, BUY when a falling     |
//|   resistance line breaks. Scaling, partials, trailing.           |
//|                                                                  |
//|  STRATEGY 3 - HTF FVG > Sweep > iFVG > CISD (magic InpSciMagic)  |
//|   Entry on the CISD close, SL beyond the sweep extreme.          |
//|                                                                  |
//|  Shared: daily loss, max drawdown, Friday close, news, kill      |
//|  zones, spread, session, one-position rules, trade box visuals,  |
//|  stats and dashboard panel.                                      |
//|                                                                  |
//|  Educational tool. Test on a demo account first.                 |
//+------------------------------------------------------------------+
#property copyright "SMC Combined"
#property version   "3.05"
#property description "BOS/CHOCH order blocks, trend line break/retest and HTF FVG > Sweep > iFVG > CISD in one EA."
#property description "Three magic numbers, shared risk guards, full on-chart visuals."

#include <Trade\Trade.mqh>

//--- object name prefixes
#define PFX_A "SMCA_"      // analysis objects (redrawn every bar)
#define PFX_T "SMCT_"      // trade objects (persist)
#define PFX_P "SMCP_"      // dashboard panel
#define PFX   "TLB_"       // trend line engine objects
#define OB_SEARCH 8        // bars searched back for the OB candle

enum ENUM_TL_ENTRY { TLE_BREAK = 0, TLE_RETEST = 1, TLE_BOTH = 2 };
enum ENUM_TRAIL_MODE { TRAIL_OFF = 0, TRAIL_ATR = 1, TRAIL_SWING = 2, TRAIL_BOTH = 3 };
enum ENUM_SCI_TP { SCI_TP_RR = 0, SCI_TP_LIQUIDITY = 1 };

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "=== Strategies ==="
input bool   InpUseOB         = true;      // 1. Order block retest
input bool   InpUseTL         = true;      // 2. Trend line break / retest
input bool   InpUseSCI        = true;      // 3. HTF FVG > Sweep > iFVG > CISD

input group "=== Trading (OB + SCI) ==="
input bool   InpAutoTrade     = true;      // Auto trade (false = visuals only)
input double InpRiskPercent   = 1.0;       // Risk per trade (% of balance)
input double InpFixedLot      = 0.0;       // Fixed lot (0 = use risk %)
input double InpRR            = 2.0;       // OB Reward : Risk
input double InpSLBufferATR   = 0.25;      // SL buffer beyond zone (x ATR)
input double InpMaxSLATR      = 3.0;       // OB: skip if SL distance > x ATR
input int    InpMaxSpread     = 50;        // Max spread in points, all strategies (0 = off)
input int    InpMaxTradesDay  = 3;         // Max OB+SCI entries per day (0 = off)
input bool   InpOnePosition   = true;      // Only one position at a time (all strategies)
input int    InpSlippage      = 30;        // Max slippage (points)
input int    InpOBOrderBars   = 5;         // Cancel OB pending order after N bars (0 = no expiry)
input long   InpMagic         = 5202601;   // Order block magic number

input group "=== Session filter (server time) ==="
input bool   InpUseSession    = false;     // Use session filter
input int    InpStartHour     = 7;         // Start hour
input int    InpEndHour       = 20;        // End hour

input group "=== Market structure (OB) ==="
input int    InpLookbackBars  = 400;       // Bars analysed
input int    InpSwingStrength = 3;         // Swing strength (bars each side)
input int    InpOBMaxAge      = 120;       // Order block max age (bars)
input bool   InpOBBodyOnly    = false;     // Order block = candle body only
input bool   InpOBUseTrend    = false;     // OB trades only with HTF trend (TL 3 EMA settings)
input bool   InpRequireFVG    = false;     // Require FVG in the impulse leg
input bool   InpRequireSweep  = false;     // Require liquidity sweep before the move
input double InpFVGMinATR     = 0.10;      // Min FVG size (x ATR)
input int    InpFVGLookback   = 100;       // FVG lookback (bars)
input double InpEqTolATR      = 0.12;      // Equal highs/lows tolerance (x ATR)

input group "=== Trend lines (visual / OB confluence) ==="
input bool   InpShowTrendLines = true;     // Draw support / resistance trend lines (when TL strategy off)
input bool   InpTLFilter       = false;    // OB trades only with trend-line confluence
input int    InpTLMinBars      = 6;        // Min bars between the two anchor swings
input int    InpTLSearch       = 6;        // Swings searched back for a valid line
input int    InpTLBreakAge     = 40;       // Broken line is kept/used for this many bars
input color  InpColTLUp        = C'60,200,150';   // Rising support line colour
input color  InpColTLDn        = C'255,120,120';  // Falling resistance line colour

input group "=== SCI: Sweep / iFVG / CISD ==="
input long   InpSciMagic      = 5202603;   // SCI magic number
input double InpSciRR         = 2.0;       // SCI Reward : Risk
input double InpSciMaxSLATR   = 4.0;       // SCI: skip if SL distance > x ATR
input ENUM_TIMEFRAMES InpSciHtf = PERIOD_H1; // Step 1: higher-TF FVG timeframe
input int    InpSciHtfBars    = 72;        // HTF bars scanned for FVG
input bool   InpSciNeedHtf    = true;      // Require HTF FVG tap (step 1)
input int    InpSciScanBars   = 120;       // Entry-TF bars scanned for swings
input int    InpSciSwing      = 3;         // Swing strength for liquidity
input int    InpSciSweepWin   = 25;        // Max bars since sweep candle
input bool   InpSciWickOnly   = true;      // Sweep candle must close back inside
input int    InpSciIfvgBack   = 10;        // iFVG may form N bars before sweep
input double InpSciMinFvgPts  = 10;        // Min FVG size (points)
input bool   InpSciNeedBias   = false;     // Only trade with SMC structure bias
input ENUM_SCI_TP InpSciTpMode = SCI_TP_LIQUIDITY; // TP mode
input double InpSciMinRR      = 1.5;       // Min RR for liquidity TP
input int    InpSciTpBack     = 100;       // Bars back for liquidity target
input group "=== OB/SCI management ==="
input double InpMgmtBeAtR       = 1.0;    // Move SL to BE at N x R (0 = off)
input bool   InpMgmtPartial     = true;   // Partial take profit
input double InpMgmtPartialAtR  = 1.5;    // Take partial at this R
input double InpMgmtPartialPct  = 50.0;   // % of each position to close
input bool   InpMgmtTrail       = true;   // Trail SL with ATR
input double InpMgmtTrailStartR = 2.0;    // Start trailing after this many R
input double InpMgmtTrailATR    = 1.5;    // ATR trail distance

input group "=== Visuals ==="
input bool   InpShowStructure = true;      // Show BOS / CHOCH
input bool   InpShowOB        = true;      // Show order blocks
input bool   InpShowFVG       = true;      // Show fair value gaps
input bool   InpShowLiquidity = true;      // Show EQH / EQL / sweeps
input bool   InpShowSCI       = true;      // Show SCI 4-step model
input bool   InpShowPanel     = true;      // Show dashboard panel
input bool   InpApplyTheme    = true;      // Apply dark chart theme
input bool   InpKeepTradeVisuals = true;   // Keep trade boxes when EA is removed
input int    InpMaxEvents     = 14;        // Max BOS/CHOCH labels shown
input int    InpMaxZones      = 6;         // Max order blocks shown
input int    InpMaxFVG        = 8;         // Max FVGs shown
input int    InpFontSize      = 8;         // Label font size
input color  InpColDemand     = C'0,90,90';     // Demand OB colour
input color  InpColSupply     = C'100,25,35';   // Supply OB colour
input color  InpColFVG        = C'55,55,75';    // FVG colour
input color  InpColBOS        = C'120,170,255'; // BOS colour
input color  InpColCHOCH      = C'255,190,60';  // CHOCH colour
input color  InpColLiq        = clrGold;        // Liquidity colour
input color  InpColTPBox      = C'10,80,45';    // Reward box colour
input color  InpColSLBox      = C'95,25,30';    // Risk box colour
input color  InpColWin        = C'60,220,130';  // Win / buy colour
input color  InpColLoss       = C'255,90,90';   // Loss / sell colour
input color  InpColSciHtf     = C'35,65,100';   // SCI: HTF FVG colour
input color  InpColSciIfvg    = C'20,80,90';    // SCI: iFVG colour
input color  InpColSciLine    = clrSilver;      // SCI: line / text colour

input group "=== TL 1. Trendline detection & quality ==="
input int    InpTLSwingStrength = 3;      // Bars each side to confirm a swing
input int    InpTLLookbackBars  = 150;    // Bars scanned for swings
input int    InpMinSwingGap     = 5;      // Min bars between the 2 anchor swings
input double InpLineTolATR      = 0.10;   // Touch / validity tolerance (x ATR)
input int    InpMinTouches      = 3;      // Min touches incl. the 2 anchors (2 = any line)
input double InpMaxSlopeATR     = 0.50;   // Max slope: ATR per bar (0 = off)
input int    InpATRPeriod       = 14;     // ATR period

input group "=== TL 2. Entry mode ==="
input ENUM_TL_ENTRY InpTLEntryMode = TLE_BOTH; // BREAK close / RETEST rejection / BOTH
input bool   InpTradeSells      = true;   // Allow sells (support line break)
input bool   InpTradeBuys       = true;   // Allow buys (resistance line break)
input double InpBreakBufferATR  = 0.05;   // Close must be beyond line by (x ATR)
input bool   InpRequireReject   = true;   // Break entry needs rejection candle
input int    InpRetestMaxBars   = 12;     // Bars to wait for the retest
input double InpMaxChaseATR     = 1.0;    // Skip if price already this far past line (x ATR)

input group "=== TL 3. Trend filter (higher timeframe) ==="
input bool   InpUseTrend        = true;   // Trade TL only with HTF trend
input ENUM_TIMEFRAMES InpTrendTF = PERIOD_H1; // HTF
input int    InpTrendFast       = 50;     // Fast EMA
input int    InpTrendSlow       = 200;    // Slow EMA
input bool   InpTrendNeedPrice  = true;   // Also need HTF close on trend side of fast EMA

input group "=== TL 4. ICT confluence (optional) ==="
input bool   InpUseSweep        = false;  // Need liquidity sweep before the break
input int    InpSweepRange      = 20;     // Prior range (bars) that must be swept
input int    InpSweepBars       = 8;      // Sweep must have happened within N bars
input bool   InpUseFVG          = false;  // Need a fair value gap in trade direction
input int    InpFVGBars         = 8;      // Look for FVG within N bars
input double InpTLFVGMinATR     = 0.10;   // Min FVG size (x ATR)
input bool   InpUseKillzones    = false;  // Kill zones only (all strategies)
input int    InpGMTOffset       = 2;      // Broker server time minus GMT (hours)
input int    InpKZ1Start        = 7;      // Kill zone 1 start (GMT) - London
input int    InpKZ1End          = 10;     // Kill zone 1 end   (GMT)
input int    InpKZ2Start        = 12;     // Kill zone 2 start (GMT) - New York
input int    InpKZ2End          = 15;     // Kill zone 2 end   (GMT)

input group "=== TL 5. Position size & scaling ==="
input double InpTLLots            = 0.10;   // First entry lot
input double InpTLRiskPercent     = 0.0;    // >0 = risk % of balance for first entry
input double InpTLSLBufferATR     = 0.30;   // SL beyond line/rejection extreme (x ATR)
input double InpTLRR              = 0.0;    // Take profit in R (0 = none)
input int    InpMaxPositions      = 1;      // Max positions per trade (1 = no scaling)
input double InpAddStepR          = 1.0;    // Add when price is this many R past last entry
input double InpAddLots           = 0.30;   // Add lot (0 = same as first)
input double InpMaxTotalRiskPct   = 2.0;    // Cap on total open risk % of balance (0 = off)
input bool   InpMoveSLtoBE        = false;  // On add, move all SL to first entry

input group "=== TL 6. Exits ==="
input bool   InpExitOnReclaim   = true;   // Close all if price closes back through line
input bool   InpUsePartial      = true;   // Partial take profit
input double InpPartialAtR      = 1.5;    // Take partial at this R
input double InpPartialPct      = 50.0;   // % of each position to close
input bool   InpBEonPartial     = true;   // Move SL to breakeven after partial
input ENUM_TRAIL_MODE InpTrailMode = TRAIL_BOTH; // Trail: ATR / swing structure / both
input double InpTrailStartR     = 1.5;    // Start trailing after this many R
input double InpTrailATRMult    = 2.0;    // ATR trail distance
input bool   InpFridayClose     = true;   // Flat before the weekend (all strategies)
input int    InpFridayHour      = 20;     // Friday server hour to close / stop entries

input group "=== Protection (ALL strategies) ==="
input double InpDailyLossPct    = 3.0;    // Stop trading for the day at -X% (0 = off)
input bool   InpCloseOnDailyLoss= true;   // Also close open trades at that point
input double InpMaxDDPct        = 15.0;   // Halt EA at X% equity drawdown from peak (0 = off)
input bool   InpResetHalt       = false;  // Set true once to clear a drawdown halt
input bool   InpUseNews         = true;   // Block entries around high-impact news (live only)
input string InpNewsCurrencies  = "USD";  // Currencies, comma separated
input int    InpNewsBeforeMin   = 30;     // Minutes before event
input int    InpNewsAfterMin    = 30;     // Minutes after event

input group "=== TL: visuals ==="
input bool   InpDrawLines       = true;
input bool   InpDrawSwings      = true;
input color  InpSupportColor    = clrDodgerBlue;
input color  InpResistColor     = clrOrangeRed;
input color  InpSellColor       = clrRed;
input color  InpBuyColor        = clrLime;
input color  InpTLFVGColor      = clrDimGray;

input long   InpTLMagic         = 7770002; // Trend line magic number

//+------------------------------------------------------------------+
//| Data structures                                                  |
//+------------------------------------------------------------------+
struct SwingPt
  {
   double price;
   int    idx;
   bool   valid;
   bool   swept;
  };

struct SMC_OB
  {
   datetime tStart;
   double   top;
   double   bot;
   bool     bullish;
   bool     hasFVG;
   bool     hasSweep;
   bool     touched;
   bool     invalid;
   int      startIdx;
   int      breakIdx;
   int      touchIdx;
   int      invalidIdx;
  };

struct SMC_Event
  {
   datetime t1;
   datetime t2;
   double   price;
   bool     bullish;
   bool     choch;
  };

struct SMC_FVG
  {
   datetime t1;
   double   top;
   double   bot;
   bool     bullish;
  };

struct SMC_EQ
  {
   datetime t1;
   datetime t2;
   double   price;
   bool     isHigh;
  };

struct SMC_Sweep
  {
   datetime t;
   double   price;
   bool     isHigh;
  };

struct TLine
  {
   bool     valid;
   bool     ascending;
   bool     broken;
   datetime t1;
   double   p1;
   datetime t2;
   double   p2;
   double   slope;
   datetime tBrk;
   double   pBrk;
   int      brkIdx;
  };

struct TradeViz
  {
   ulong    ticket;
   ulong    id;
   bool     isBuy;
   datetime tOpen;
   double   entry;
   double   sl;
   double   tp;
   double   lots;
   bool     closed;
   bool     drawnFinal;
   datetime tClose;
   double   exitPrice;
   double   profit;
  };

//--- SCI setup (all prices REAL). dir: +1 = sell setup, -1 = buy setup
struct SCI_Setup
  {
   bool     htf, sweep, ifvg, cisd, trigger, fvgFound;
   int      stages;
   datetime tSwing, tSweep, tExt, tHtf, tIfvg;
   double   pSwing, pExt;
   double   hZhi, hZlo;
   double   fHi, fLo;
   double   cisdLvl;
   double   sl, liq, entry, tp;
  };

struct SLine { bool ok; datetime t1; double p1; datetime t2; double p2; int touches; };
struct SPend { bool on; int dir; SLine line; int bars; };

//+------------------------------------------------------------------+
//| Globals                                                          |
//+------------------------------------------------------------------+
CTrade     g_trade;                // OB + SCI orders (magic set per call)
CTrade     trade;                  // trend line engine orders
datetime   g_lastBar = 0;

SMC_OB     g_ob[];     int g_obCnt  = 0;
SMC_Event  g_ev[];     int g_evCnt  = 0;
SMC_FVG    g_fvg[];    int g_fvgCnt = 0;
SMC_EQ     g_eq[];     int g_eqCnt  = 0;
SMC_Sweep  g_sw[];     int g_swCnt  = 0;
TradeViz   g_tv[];     int g_tvCnt  = 0;
ulong      gMgmtDone[];   // OB/SCI position tickets already partially closed

TLine      g_tlUp;
TLine      g_tlDn;

int        g_trend     = 0;
string     g_lastEvent = "none";
double     g_atr       = 0.0;
datetime   g_tLast     = 0;
int        g_lastIdx   = 0;
int        g_nDemand   = 0;
int        g_nSupply   = 0;

int        g_sigDir    = 0;
int        g_sigOB     = -1;
datetime   g_sigTime   = 0;
double     g_sigPrice  = 0.0;

int        g_wins      = 0;
int        g_losses    = 0;
double     g_net       = 0.0;

SCI_Setup  g_sciSell;
SCI_Setup  g_sciBuy;
datetime   g_sciLastSell = 0;
datetime   g_sciLastBuy  = 0;

int      hATR = INVALID_HANDLE, hFast = INVALID_HANDLE, hSlow = INVALID_HANDLE;
datetime gAddTryBar = 0;

SLine gSup, gRes;
SPend gPend;

int      gDir = 0;
double   gRisk = 0, gFirstEntry = 0, gLastEntry = 0;
bool     gPartialDone = false;
datetime gLineT1 = 0, gLineT2 = 0;
double   gLineP1 = 0, gLineP2 = 0;
datetime gUsedKeySell = 0, gUsedKeyBuy = 0;

int      gTrend = 0;
bool     gNewsBlock = false;
int      gDay = -1;
datetime gDayStart = 0;
double   gDayBal = 0;
bool     gDayHalt = false;
double   gPeakEq = 0;
double   gStartBal = 0;
datetime gEaStart = 0;
bool     gHalted = false;
string   gStatus = "Starting";

//+------------------------------------------------------------------+
//| Utility                                                          |
//+------------------------------------------------------------------+
bool CanDraw()
  {
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return false;
   return true;
  }

bool InSession()
  {
   if(!InpUseSession)
      return true;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpStartHour <= InpEndHour)
      return (dt.hour >= InpStartHour && dt.hour < InpEndHour);
   return (dt.hour >= InpStartHour || dt.hour < InpEndHour);
  }

bool UseOB()  { return InpUseOB; }
bool UseTL()  { return InpUseTL; }
bool UseSCI() { return InpUseSCI; }
bool IsOurMagic(long m) { return (m == InpMagic || m == InpTLMagic || m == InpSciMagic); }

bool SpreadOK()
  {
   if(InpMaxSpread <= 0)
      return true;
   return SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) <= InpMaxSpread;
  }

bool IsNetting()
  {
   return (AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
  }

int CountByMagic(long magic)
  {
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == magic)
         cnt++;
     }
   return cnt;
  }

int PendingByMagic(long magic)
  {
   int cnt = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) == magic)
         cnt++;
     }
   return cnt;
  }

void RemoveOrderTicket(ulong tk)
  {
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action = TRADE_ACTION_REMOVE;
   req.order  = tk;
   if(!OrderSend(req, res))
      Print("SMC: order remove failed, retcode ", res.retcode);
  }

void RemovePending(long magic, ulong except = 0)
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0 || tk == except)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) == magic)
         RemoveOrderTicket(tk);
     }
  }

// cancel our pending orders once they are too old
void ManagePending()
  {
   if(InpOBOrderBars <= 0)
      return;
   datetime now = TimeCurrent();
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(!IsOurMagic(OrderGetInteger(ORDER_MAGIC)))
         continue;
      datetime setup = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      if(now - setup > (datetime)(InpOBOrderBars * PeriodSeconds()))
         RemoveOrderTicket(tk);
     }
  }

// true if ANOTHER strategy's open trade or pending order forbids a new entry.
// Always enforced on netting accounts, where they would merge into one position.
bool OtherEngineBlocks(long myMagic)
  {
   if(!InpOnePosition && !IsNetting())
      return false;
   if(myMagic != InpMagic    && (CountByMagic(InpMagic)    > 0 || PendingByMagic(InpMagic)    > 0)) return true;
   if(myMagic != InpTLMagic  && (CountByMagic(InpTLMagic)  > 0 || PendingByMagic(InpTLMagic)  > 0)) return true;
   if(myMagic != InpSciMagic && (CountByMagic(InpSciMagic) > 0 || PendingByMagic(InpSciMagic) > 0)) return true;
   return false;
  }

void CloseEverything(const string why)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(!IsOurMagic(PositionGetInteger(POSITION_MAGIC)))
         continue;
      if(!g_trade.PositionClose(tk))
         Print("SMC: close failed (", why, ") retcode ", g_trade.ResultRetcode());
     }
   RemovePending(InpMagic);
   RemovePending(InpTLMagic);
   RemovePending(InpSciMagic);
   gPend.on = false;
   gStatus = "Closed all: " + why;
  }

double VolStep() { double s = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP); return s > 0 ? s : 0.01; }
double VolMin()  { return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN); }
double VolMax()  { return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX); }

double NormLots(double lots)
  {
   double step = VolStep();
   lots = MathFloor(lots / step + 1e-9) * step;
   lots = MathMax(VolMin(), MathMin(VolMax(), lots));
   return NormalizeDouble(lots, 8);
  }

// lots that risk 'money' over distance 'dist'; 0 if below min volume
double LotsForRisk(double money, double dist)
  {
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tv <= 0 || ts <= 0 || dist <= 0 || money <= 0)
      return 0;
   double perLot = dist / ts * tv;
   double lots = MathFloor(money / perLot / VolStep() + 1e-9) * VolStep();
   if(lots < VolMin())
      return 0;
   return NormalizeDouble(MathMin(lots, VolMax()), 8);
  }

double MoneyPerLot(double dist)
  {
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0)
      return 0;
   return dist / ts * tv;
  }

double MinStopDist()
  {
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   long lvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   return (double)lvl * pt + (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) * pt;
  }

bool MarginOK(int dir, double lots, double price)
  {
   double margin = 0.0;
   ENUM_ORDER_TYPE ot = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(OrderCalcMargin(ot, _Symbol, lots, price, margin))
      if(margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
         return false;
   return true;
  }

string GVKey(const string k)
  {
   return "SMC_" + k + "_" + (string)AccountInfoInteger(ACCOUNT_LOGIN) + "_" + (string)InpTLMagic;
  }
string RiskKey() { return GVKey("risk_" + _Symbol); }
string HaltKey() { return GVKey("halt"); }
string PeakKey() { return GVKey("peak"); }

double LineValue(const SLine &L, datetime t)
  {
   if(L.t2 == L.t1)
      return L.p2;
   return L.p1 + (L.p2 - L.p1) * (double)(t - L.t1) / (double)(L.t2 - L.t1);
  }

double LineValue4(datetime t1, double p1, datetime t2, double p2, datetime t)
  {
   if(t2 == t1)
      return p2;
   return p1 + (p2 - p1) * (double)(t - t1) / (double)(t2 - t1);
  }

void MgmtForget(ulong tk)
  {
   int n = ArraySize(gMgmtDone);
   for(int i = 0; i < n; i++)
     {
      if(gMgmtDone[i] == tk)
        {
         gMgmtDone[i] = gMgmtDone[n - 1];
         ArrayResize(gMgmtDone, n - 1);
         return;
        }
     }
  }

//+------------------------------------------------------------------+
//| Drawing helpers                                                  |
//+------------------------------------------------------------------+
void ObjRect(const string name, datetime t1, double p1, datetime t2, double p2, color clr)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   else
     {
      ObjectMove(0, name, 0, t1, p1);
      ObjectMove(0, name, 1, t2, p2);
     }
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FILL, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

void ObjLine(const string name, datetime t1, double p1, datetime t2, double p2,
             color clr, ENUM_LINE_STYLE style, int width)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2);
   else
     {
      ObjectMove(0, name, 0, t1, p1);
      ObjectMove(0, name, 1, t2, p2);
     }
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

void ObjTrend(const string name, datetime t1, double p1, datetime t2, double p2,
              color clr, ENUM_LINE_STYLE style, int width, bool ray)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2);
   else
     {
      ObjectMove(0, name, 0, t1, p1);
      ObjectMove(0, name, 1, t2, p2);
     }
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, ray);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

void ObjText(const string name, datetime t, double p, const string txt,
             color clr, int size, ENUM_ANCHOR_POINT anchor)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TEXT, 0, t, p);
   else
      ObjectMove(0, name, 0, t, p);
   ObjectSetString(0, name, OBJPROP_TEXT, txt);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

void ObjArrow(const string name, ENUM_OBJECT type, datetime t, double p, color clr)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, type, 0, t, p);
   else
      ObjectMove(0, name, 0, t, p);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

void ApplyTheme()
  {
   ChartSetInteger(0, CHART_MODE, CHART_CANDLES);
   ChartSetInteger(0, CHART_SHOW_GRID, false);
   ChartSetInteger(0, CHART_COLOR_BACKGROUND, clrBlack);
   ChartSetInteger(0, CHART_COLOR_FOREGROUND, C'150,150,160');
   ChartSetInteger(0, CHART_COLOR_CHART_LINE, C'150,150,160');
   ChartSetInteger(0, CHART_COLOR_CHART_UP, C'38,166,154');
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN, C'239,83,80');
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL, C'38,166,154');
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR, C'239,83,80');
  }

//+------------------------------------------------------------------+
//| Record push helpers                                              |
//+------------------------------------------------------------------+
void PushOB(const SMC_OB &z)
  {
   ArrayResize(g_ob, g_obCnt + 1);
   g_ob[g_obCnt] = z;
   g_obCnt++;
  }

void PushEvent(datetime t1, datetime t2, double price, bool bullish, bool choch)
  {
   SMC_Event e;
   e.t1 = t1;
   e.t2 = t2;
   e.price = price;
   e.bullish = bullish;
   e.choch = choch;
   ArrayResize(g_ev, g_evCnt + 1);
   g_ev[g_evCnt] = e;
   g_evCnt++;
  }

void PushFVG(datetime t1, double top, double bot, bool bullish)
  {
   SMC_FVG f;
   f.t1 = t1;
   f.top = top;
   f.bot = bot;
   f.bullish = bullish;
   ArrayResize(g_fvg, g_fvgCnt + 1);
   g_fvg[g_fvgCnt] = f;
   g_fvgCnt++;
  }

void PushEQ(datetime t1, datetime t2, double price, bool isHigh)
  {
   SMC_EQ q;
   q.t1 = t1;
   q.t2 = t2;
   q.price = price;
   q.isHigh = isHigh;
   ArrayResize(g_eq, g_eqCnt + 1);
   g_eq[g_eqCnt] = q;
   g_eqCnt++;
  }

void PushSweep(datetime t, double price, bool isHigh)
  {
   SMC_Sweep s;
   s.t = t;
   s.price = price;
   s.isHigh = isHigh;
   ArrayResize(g_sw, g_swCnt + 1);
   g_sw[g_swCnt] = s;
   g_swCnt++;
  }

//+------------------------------------------------------------------+
//| Market analysis helpers                                          |
//+------------------------------------------------------------------+
double CalcATR(const MqlRates &r[], int endIdx, int period)
  {
   double sum = 0.0;
   int    cnt = 0;
   for(int i = endIdx; i > endIdx - period && i >= 1; i--)
     {
      double tr = MathMax(r[i].high - r[i].low,
                  MathMax(MathAbs(r[i].high - r[i - 1].close),
                          MathAbs(r[i].low  - r[i - 1].close)));
      sum += tr;
      cnt++;
     }
   if(cnt == 0)
      return 0.0;
   return sum / cnt;
  }

bool IsSwingHigh(const MqlRates &r[], int i, int s)
  {
   for(int k = 1; k <= s; k++)
     {
      if(r[i].high <= r[i - k].high)
         return false;
      if(r[i].high <  r[i + k].high)
         return false;
     }
   return true;
  }

bool IsSwingLow(const MqlRates &r[], int i, int s)
  {
   for(int k = 1; k <= s; k++)
     {
      if(r[i].low >= r[i - k].low)
         return false;
      if(r[i].low >  r[i + k].low)
         return false;
     }
   return true;
  }

//--- build an order block after a structure break at bar j
void BuildOB(const MqlRates &r[], int sIdx, int j, bool bullish, int lastSweep)
  {
   int L = sIdx;
   if(bullish)
     {
      double lowest = r[sIdx].low;
      for(int k = sIdx; k <= j; k++)
         if(r[k].low < lowest)
           {
            lowest = r[k].low;
            L = k;
           }
     }
   else
     {
      double highest = r[sIdx].high;
      for(int k = sIdx; k <= j; k++)
         if(r[k].high > highest)
           {
            highest = r[k].high;
            L = k;
           }
     }

   int ob   = L;
   int stop = MathMax(0, L - OB_SEARCH);
   for(int k = L; k >= stop; k--)
     {
      bool cand = bullish ? (r[k].close < r[k].open) : (r[k].close > r[k].open);
      if(cand)
        {
         ob = k;
         break;
        }
     }

   SMC_OB z;
   z.startIdx   = ob;
   z.breakIdx   = j;
   z.tStart     = r[ob].time;
   z.bullish    = bullish;
   z.touched    = false;
   z.touchIdx   = -1;
   z.invalid    = false;
   z.invalidIdx = -1;

   if(InpOBBodyOnly)
     {
      z.top = MathMax(r[ob].open, r[ob].close);
      z.bot = MathMin(r[ob].open, r[ob].close);
     }
   else
     {
      z.top = r[ob].high;
      z.bot = r[ob].low;
     }
   if(z.top - z.bot < _Point * 2)
     {
      z.top = r[ob].high;
      z.bot = r[ob].low;
     }

   z.hasFVG = false;
   for(int k = ob + 1; k <= j - 1; k++)
     {
      if(bullish && r[k + 1].low > r[k - 1].high)
        {
         z.hasFVG = true;
         break;
        }
      if(!bullish && r[k + 1].high < r[k - 1].low)
        {
         z.hasFVG = true;
         break;
        }
     }

   z.hasSweep = (lastSweep >= sIdx);

   PushOB(z);
  }

//--- trend line (visual / OB confluence) from the latest qualifying pair of swings
void BuildTL(const MqlRates &r[], int last, const double &pr[], const int &ix[],
             bool ascending, TLine &out)
  {
   out.valid     = false;
   out.ascending = ascending;
   out.broken    = false;
   out.t1        = 0;
   out.p1        = 0.0;
   out.t2        = 0;
   out.p2        = 0.0;
   out.slope     = 0.0;
   out.tBrk      = 0;
   out.pBrk      = 0.0;
   out.brkIdx    = -1;

   int c = ArraySize(pr);
   int oldest = (int)MathMax(0, c - 1 - InpTLSearch);
   for(int b = c - 1; b > oldest; b--)
     {
      for(int a = b - 1; a >= oldest; a--)
        {
         int ia = ix[a];
         int ib = ix[b];
         if(ib - ia < InpTLMinBars)
            continue;

         bool ok = ascending ? (pr[b] > pr[a]) : (pr[b] < pr[a]);
         if(!ok)
            continue;

         double slope = (pr[b] - pr[a]) / (double)(ib - ia);

         bool clean = true;
         for(int x = ia + 1; x < ib; x++)
           {
            double lv = pr[a] + slope * (x - ia);
            if(ascending ? (r[x].close < lv) : (r[x].close > lv))
              {
               clean = false;
               break;
              }
           }
         if(!clean)
            continue;

         int brk = -1;
         for(int x = ib + 1; x <= last; x++)
           {
            double lv = pr[a] + slope * (x - ia);
            if(ascending ? (r[x].close < lv) : (r[x].close > lv))
              {
               brk = x;
               break;
              }
           }
         if(brk >= 0 && last - brk > InpTLBreakAge)
            continue;

         out.valid  = true;
         out.t1     = r[ia].time;
         out.p1     = pr[a];
         out.t2     = r[ib].time;
         out.p2     = pr[b];
         out.slope  = slope;
         out.broken = (brk >= 0);
         if(brk >= 0)
           {
            out.tBrk   = r[brk].time;
            out.pBrk   = pr[a] + slope * (brk - ia);
            out.brkIdx = brk;
           }
         return;
        }
     }
  }

bool TLConfirm(int dir)
  {
   if(!g_tlUp.valid && !g_tlDn.valid)
      return true;
   if(dir > 0)
      return ((g_tlUp.valid && !g_tlUp.broken) || (g_tlDn.valid && g_tlDn.broken));
   return ((g_tlDn.valid && !g_tlDn.broken) || (g_tlUp.valid && g_tlUp.broken));
  }

string TLStatus()
  {
   string a = !g_tlUp.valid ? "support none" : (g_tlUp.broken ? "support BROKEN" : "support rising");
   string b = !g_tlDn.valid ? "resist none" : (g_tlDn.broken ? "resist BROKEN" : "resist falling");
   return a + " | " + b;
  }

//+------------------------------------------------------------------+
//| Main analysis: rebuilds everything from the last N closed bars   |
//+------------------------------------------------------------------+
bool Analyze()
  {
   ArrayResize(g_ob, 0);   g_obCnt  = 0;
   ArrayResize(g_ev, 0);   g_evCnt  = 0;
   ArrayResize(g_fvg, 0);  g_fvgCnt = 0;
   ArrayResize(g_eq, 0);   g_eqCnt  = 0;
   ArrayResize(g_sw, 0);   g_swCnt  = 0;
   g_trend     = 0;
   g_lastEvent = "none";
   g_sigDir    = 0;
   g_sigOB     = -1;
   g_nDemand   = 0;
   g_nSupply   = 0;
   g_tlUp.valid = false;
   g_tlDn.valid = false;

   MqlRates r[];
   ArraySetAsSeries(r, false);
   int n = CopyRates(_Symbol, _Period, 0, InpLookbackBars, r);
   int S = InpSwingStrength;
   if(n < 4 * S + 30)
      return false;

   int last = n - 2;                 // last closed bar
   g_lastIdx = last;
   g_tLast   = r[n - 1].time;
   g_atr     = CalcATR(r, last, InpATRPeriod);
   if(g_atr <= 0.0)
      return false;

   double tol = g_atr * InpEqTolATR;

   SwingPt swH, swL;
   swH.valid = false; swH.idx = -1; swH.price = 0.0; swH.swept = false;
   swL.valid = false; swL.idx = -1; swL.price = 0.0; swL.swept = false;
   bool hBroken = true;
   bool lBroken = true;
   int  trend = 0;
   int  lastSweepHi = -1;
   int  lastSweepLo = -1;

   double shP[]; int shI[];
   double slP[]; int slI[];
   ArrayResize(shP, 0); ArrayResize(shI, 0);
   ArrayResize(slP, 0); ArrayResize(slI, 0);

   for(int j = S; j <= last; j++)
     {
      int i = j - S;
      if(i >= S)
        {
         if(IsSwingHigh(r, i, S))
           {
            int c = ArraySize(shP);
            for(int q = c - 1; q >= 0 && q >= c - 4; q--)
              {
               if(MathAbs(shP[q] - r[i].high) <= tol && i - shI[q] >= 3)
                 {
                  PushEQ(r[shI[q]].time, r[i].time, MathMax(shP[q], r[i].high), true);
                  break;
                 }
              }
            ArrayResize(shP, c + 1);
            ArrayResize(shI, c + 1);
            shP[c] = r[i].high;
            shI[c] = i;
            swH.price = r[i].high;
            swH.idx   = i;
            swH.valid = true;
            swH.swept = false;
            hBroken   = false;
           }
         if(IsSwingLow(r, i, S))
           {
            int c2 = ArraySize(slP);
            for(int q = c2 - 1; q >= 0 && q >= c2 - 4; q--)
              {
               if(MathAbs(slP[q] - r[i].low) <= tol && i - slI[q] >= 3)
                 {
                  PushEQ(r[slI[q]].time, r[i].time, MathMin(slP[q], r[i].low), false);
                  break;
                 }
              }
            ArrayResize(slP, c2 + 1);
            ArrayResize(slI, c2 + 1);
            slP[c2] = r[i].low;
            slI[c2] = i;
            swL.price = r[i].low;
            swL.idx   = i;
            swL.valid = true;
            swL.swept = false;
            lBroken   = false;
           }
        }

      if(swH.valid && !hBroken)
        {
         if(r[j].close > swH.price)
           {
            bool choch = (trend == -1);
            hBroken = true;
            trend   = 1;
            PushEvent(r[swH.idx].time, r[j].time, swH.price, true, choch);
            BuildOB(r, swH.idx, j, true, lastSweepLo);
            g_lastEvent = StringFormat("Bullish %s @ %s", choch ? "CHOCH" : "BOS",
                                       DoubleToString(swH.price, _Digits));
           }
         else if(!swH.swept && r[j].high > swH.price)
           {
            swH.swept   = true;
            lastSweepHi = j;
            PushSweep(r[j].time, r[j].high, true);
           }
        }

      if(swL.valid && !lBroken)
        {
         if(r[j].close < swL.price)
           {
            bool choch2 = (trend == 1);
            lBroken = true;
            trend   = -1;
            PushEvent(r[swL.idx].time, r[j].time, swL.price, false, choch2);
            BuildOB(r, swL.idx, j, false, lastSweepHi);
            g_lastEvent = StringFormat("Bearish %s @ %s", choch2 ? "CHOCH" : "BOS",
                                       DoubleToString(swL.price, _Digits));
           }
         else if(!swL.swept && r[j].low < swL.price)
           {
            swL.swept   = true;
            lastSweepLo = j;
            PushSweep(r[j].time, r[j].low, false);
           }
        }

      for(int q = 0; q < g_obCnt; q++)
        {
         if(g_ob[q].invalid || g_ob[q].breakIdx >= j)
            continue;
         if(g_ob[q].bullish)
           {
            if(!g_ob[q].touched && r[j].low <= g_ob[q].top)
              {
               g_ob[q].touched  = true;
               g_ob[q].touchIdx = j;
              }
            if(r[j].close < g_ob[q].bot)
              {
               g_ob[q].invalid    = true;
               g_ob[q].invalidIdx = j;
              }
           }
         else
           {
            if(!g_ob[q].touched && r[j].high >= g_ob[q].bot)
              {
               g_ob[q].touched  = true;
               g_ob[q].touchIdx = j;
              }
            if(r[j].close > g_ob[q].top)
              {
               g_ob[q].invalid    = true;
               g_ob[q].invalidIdx = j;
              }
           }
        }
     }

   g_trend = trend;

   BuildTL(r, last, slP, slI, true,  g_tlUp);
   BuildTL(r, last, shP, shI, false, g_tlDn);

   int fStart = MathMax(1, last - InpFVGLookback);
   for(int k = fStart; k <= last - 1; k++)
     {
      double top = 0.0;
      double bot = 0.0;
      bool   bull = true;
      if(r[k + 1].low > r[k - 1].high)
        {
         bull = true;
         top  = r[k + 1].low;
         bot  = r[k - 1].high;
        }
      else if(r[k + 1].high < r[k - 1].low)
        {
         bull = false;
         top  = r[k - 1].low;
         bot  = r[k + 1].high;
        }
      else
         continue;

      if(top - bot < g_atr * InpFVGMinATR)
         continue;

      bool filled = false;
      for(int m = k + 2; m <= last; m++)
        {
         if(bull)
           {
            if(r[m].low < top)
               top = r[m].low;
            if(top <= bot)
              {
               filled = true;
               break;
              }
           }
         else
           {
            if(r[m].high > bot)
               bot = r[m].high;
            if(bot >= top)
              {
               filled = true;
               break;
              }
           }
        }
      if(!filled)
         PushFVG(r[k - 1].time, top, bot, bull);
     }

   int best = -1;
   for(int q = 0; q < g_obCnt; q++)
     {
      if(g_ob[q].invalid || last - g_ob[q].breakIdx > InpOBMaxAge)
         continue;
      if(g_ob[q].bullish)
         g_nDemand++;
      else
         g_nSupply++;

      if(!g_ob[q].touched || g_ob[q].touchIdx != last)
         continue;
      if(InpRequireFVG && !g_ob[q].hasFVG)
         continue;
      if(InpRequireSweep && !g_ob[q].hasSweep)
         continue;

      if(g_ob[q].bullish && trend == 1 && r[last].close > r[last].open)
         best = q;
      if(!g_ob[q].bullish && trend == -1 && r[last].close < r[last].open)
         best = q;
     }

   if(best >= 0)
     {
      g_sigOB   = best;
      g_sigTime = r[last].time;
      if(g_ob[best].bullish)
        {
         g_sigDir   = 1;
         g_sigPrice = r[last].low;
        }
      else
        {
         g_sigDir   = -1;
         g_sigPrice = r[last].high;
        }
     }
   return true;
  }

//+------------------------------------------------------------------+
//| SCI MODEL: HTF FVG > Sweep > iFVG > CISD                         |
//|  dir = +1 sell setup, -1 = buy setup. Series are mirrored for buys |
//+------------------------------------------------------------------+
string SciTfName(ENUM_TIMEFRAMES tf)
  {
   string x = EnumToString(tf);
   StringReplace(x, "PERIOD_", "");
   return x;
  }

double SciTp(const int dir, const double entry, const double sl, const double liq)
  {
   double risk = MathAbs(entry - sl);
   double tpRR = entry - dir * risk * InpSciRR;
   if(InpSciTpMode == SCI_TP_RR)
      return tpRR;
   double dist = (dir > 0) ? (entry - liq) : (liq - entry);
   if(dist >= risk * InpSciMinRR)
      return liq;
   return tpRR;
  }

int SciAnalyze(const int dir, SCI_Setup &s)
  {
   ZeroMemory(s);
   const int LR = InpSciSwing;
   const int n  = InpSciScanBars + LR + 5;
   const int hn = InpSciHtfBars + 5;

   MqlRates r[], h[];
   ArraySetAsSeries(r, true);
   ArraySetAsSeries(h, true);
   if(CopyRates(_Symbol, _Period, 0, n, r) < n)     return 0;
   if(CopyRates(_Symbol, InpSciHtf, 0, hn, h) < hn) return 0;
   if(g_atr <= 0.0)                                  return 0;

   double H[], L[], O[], C[], hH[], hL[], hC[];
   ArrayResize(H, n);  ArrayResize(L, n);  ArrayResize(O, n);  ArrayResize(C, n);
   ArrayResize(hH, hn); ArrayResize(hL, hn); ArrayResize(hC, hn);
   for(int i = 0; i < n; i++)
     {
      if(dir > 0) { H[i] = r[i].high;  L[i] = r[i].low;   O[i] = r[i].open;  C[i] = r[i].close; }
      else        { H[i] = -r[i].low;  L[i] = -r[i].high; O[i] = -r[i].open; C[i] = -r[i].close; }
     }
   for(int i = 0; i < hn; i++)
     {
      if(dir > 0) { hH[i] = h[i].high; hL[i] = h[i].low;   hC[i] = h[i].close; }
      else        { hH[i] = -h[i].low; hL[i] = -h[i].high; hC[i] = -h[i].close; }
     }

   const double buf    = g_atr * InpSLBufferATR;
   const double minFvg = InpSciMinFvgPts * _Point;
   int bestStages = 0;

   for(int k = LR + 1; k <= InpSciScanBars; k++)
     {
      bool sw = true;
      for(int j = 1; j <= LR; j++)
         if(!(H[k] > H[k - j] && H[k] > H[k + j]))
           {
            sw = false;
            break;
           }
      if(!sw)
         continue;

      int m = -1;
      for(int q = k - 1; q >= 1; q--)
         if(H[q] > H[k])
           {
            m = q;
            break;
           }
      if(m < 0 || m > InpSciSweepWin)
         continue;
      if(InpSciWickOnly && !(C[m] < H[k]))
         continue;

      SCI_Setup c;
      ZeroMemory(c);
      c.sweep  = true;
      c.pSwing = dir * H[k];
      c.tSwing = r[k].time;
      c.tSweep = r[m].time;

      int    eb  = m;
      double ext = H[m];
      for(int q = m - 1; q >= 1; q--)
         if(H[q] > ext)
           {
            ext = H[q];
            eb  = q;
           }
      c.pExt = dir * ext;
      c.tExt = r[eb].time;

      //--- Step 1: unmitigated HTF FVG reached by the sweep
      c.htf = !InpSciNeedHtf;
      for(int i = 1; i <= InpSciHtfBars; i++)
        {
         if(!(hL[i + 2] > hH[i] && hL[i + 2] - hH[i] >= minFvg))
            continue;
         double zlo = hH[i];
         double zhi = hL[i + 2];
         bool mit = false;
         for(int j = i - 1; j >= 1; j--)
            if(hC[j] > zhi)
              {
               mit = true;
               break;
              }
         if(mit)
            continue;
         if(h[i].time > r[eb].time)
            continue;
         if(ext >= zlo)
           {
            c.htf  = true;
            c.tHtf = h[i + 2].time;
            if(dir > 0) { c.hZlo = zlo;  c.hZhi = zhi; }
            else        { c.hZlo = -zhi; c.hZhi = -zlo; }
            break;
           }
        }

      //--- Step 3: iFVG
      double flo = 0.0;
      double fhi = 0.0;
      int    fi  = -1;
      int    iMax = MathMin(m + InpSciIfvgBack, n - 4);
      for(int i = 2; i <= iMax; i++)
         if(H[i + 2] < L[i] && L[i] - H[i + 2] >= minFvg)
           {
            flo = H[i + 2];
            fhi = L[i];
            fi  = i;
            break;
           }

      //--- Step 4: CISD level
      int sb = eb;
      if(!(C[sb] > O[sb]))
         sb = eb + 1;
      while(sb + 1 < n - 1 && C[sb + 1] > O[sb + 1])
         sb++;
      double cisd = O[sb];
      c.cisdLvl = dir * cisd;

      if(fi > 0)
        {
         c.fvgFound = true;
         c.tIfvg    = r[fi + 2].time;
         if(dir > 0) { c.fLo = flo;  c.fHi = fhi; }
         else        { c.fLo = -fhi; c.fHi = -flo; }

         bool inv = false;
         for(int j = fi - 1; j >= 1; j--)
            if(C[j] < flo)
              {
               inv = true;
               break;
              }
         c.ifvg = inv;

         bool both1 = (C[1] < flo && C[1] < cisd);
         bool both2 = (C[2] < flo && C[2] < cisd);
         c.cisd     = inv && C[1] < cisd;
         c.trigger  = c.htf && inv && both1 && !both2;
        }

      c.sl = dir * (ext + buf);
      double lowest = L[m];
      int    tb = MathMin(m + InpSciTpBack, n - 1);
      for(int q = m; q <= tb; q++)
         if(L[q] < lowest)
            lowest = L[q];
      c.liq   = dir * lowest;
      c.entry = dir * C[1];
      c.tp    = SciTp(dir, c.entry, c.sl, c.liq);

      c.stages = (c.htf ? 1 : 0) + 1 + (c.ifvg ? 1 : 0) + (c.cisd ? 1 : 0);
      if(c.stages > bestStages || (c.stages == bestStages && c.trigger && !s.trigger))
        {
         bestStages = c.stages;
         s = c;
         s.stages = c.stages;
        }
     }
   return bestStages;
  }

void DrawSCI(const int dir, const SCI_Setup &s)
  {
   if(s.stages < 2)
      return;
   const string tag    = (dir > 0) ? "XS_" : "XB_";
   const int    ps     = PeriodSeconds();
   const datetime tR   = g_tLast + (datetime)(ps * 6);
   const double off    = ((dir > 0) ? 1.0 : -1.0) * 20 * _Point;
   const ENUM_ANCHOR_POINT an = (dir > 0) ? ANCHOR_LOWER : ANCHOR_UPPER;

   if(s.htf && s.hZhi > 0.0)
     {
      ObjRect(PFX_A + tag + "H", s.tHtf, s.hZhi, tR, s.hZlo, InpColSciHtf);
      ObjText(PFX_A + tag + "HT", s.tHtf, (s.hZhi + s.hZlo) / 2.0, SciTfName(InpSciHtf) + " FVG",
              InpColSciLine, InpFontSize, ANCHOR_LEFT);
     }

   datetime tEnd = s.tSweep + (datetime)(ps * 8);
   ObjLine(PFX_A + tag + "L", s.tSwing, s.pSwing, tEnd, s.pSwing, InpColSciLine, STYLE_SOLID, 1);
   ObjText(PFX_A + tag + "LT", s.tSwing + (datetime)((s.tSweep - s.tSwing) / 2), s.pSwing + off,
           "Liquidity Sweep", InpColSciLine, InpFontSize, an);
   ObjText(PFX_A + tag + "U", s.tExt, s.pExt + off, "$$$", InpColSciLine, InpFontSize + 1, an);

   if(s.fvgFound)
     {
      ObjRect(PFX_A + tag + "F", s.tIfvg, s.fHi, tR, s.fLo, InpColSciIfvg);
      ObjText(PFX_A + tag + "FT", tR, (s.fHi + s.fLo) / 2.0, "iFVG", InpColSciLine, InpFontSize, ANCHOR_RIGHT);
     }

   ObjLine(PFX_A + tag + "C", s.tExt - (datetime)(ps * 6), s.cisdLvl, tR, s.cisdLvl,
           InpColSciLine, STYLE_SOLID, 1);
   ObjText(PFX_A + tag + "CT", tR, s.cisdLvl, "CISD", InpColSciLine, InpFontSize,
           (dir > 0) ? ANCHOR_RIGHT_UPPER : ANCHOR_RIGHT_LOWER);

   if(s.cisd)
     {
      datetime t1 = g_tLast - (datetime)ps;
      datetime t2 = g_tLast + (datetime)(ps * 10);
      ObjRect(PFX_A + tag + "RW", t1, s.entry, t2, s.tp, InpColTPBox);
      ObjRect(PFX_A + tag + "RK", t1, s.entry, t2, s.sl, InpColSLBox);
     }
  }

void SciAnalyzeAll()
  {
   SciAnalyze(+1, g_sciSell);
   SciAnalyze(-1, g_sciBuy);
  }

//+------------------------------------------------------------------+
//| Draw structure, zones, liquidity, trend lines, SCI               |
//+------------------------------------------------------------------+
void DrawTL(const TLine &t, const string nm, const string lbl)
  {
   if(!t.valid)
      return;
   color c = t.ascending ? InpColTLUp : InpColTLDn;

   if(!t.broken)
     {
      ObjTrend(nm, t.t1, t.p1, t.t2, t.p2, c, STYLE_SOLID, 2, true);
      ObjText(nm + "T", t.t1, t.p1, lbl, c, InpFontSize,
              t.ascending ? ANCHOR_UPPER : ANCHOR_LOWER);
     }
   else
     {
      ObjTrend(nm, t.t1, t.p1, t.tBrk, t.pBrk, c, STYLE_DASH, 1, false);
      ObjText(nm + "T", t.tBrk, t.pBrk,
              t.ascending ? "TL BREAK DOWN" : "TL BREAK UP", InpColCHOCH, InpFontSize,
              t.ascending ? ANCHOR_UPPER : ANCHOR_LOWER);
      ObjArrow(nm + "A", t.ascending ? OBJ_ARROW_DOWN : OBJ_ARROW_UP, t.tBrk, t.pBrk, InpColCHOCH);
     }
  }

void DrawAnalysis()
  {
   if(!CanDraw())
      return;

   ObjectsDeleteAll(0, PFX_A);
   int      ps     = PeriodSeconds();
   datetime tRight = g_tLast + ps * 4;

   if(InpShowFVG)
     {
      int drawn = 0;
      for(int i = g_fvgCnt - 1; i >= 0 && drawn < InpMaxFVG; i--)
        {
         string nm = PFX_A + "FVG" + IntegerToString(i);
         ObjRect(nm, g_fvg[i].t1, g_fvg[i].top, tRight, g_fvg[i].bot, InpColFVG);
         ObjText(nm + "T", tRight, (g_fvg[i].top + g_fvg[i].bot) / 2.0, "FVG",
                 clrSilver, InpFontSize - 1, ANCHOR_RIGHT);
         drawn++;
        }
     }

   if(InpShowOB)
     {
      int drawn = 0;
      for(int i = g_obCnt - 1; i >= 0 && drawn < InpMaxZones; i--)
        {
         if(g_ob[i].invalid || g_lastIdx - g_ob[i].breakIdx > InpOBMaxAge)
            continue;
         string nm = PFX_A + "OB" + IntegerToString(i);
         color  fc = g_ob[i].bullish ? InpColDemand : InpColSupply;
         ObjRect(nm, g_ob[i].tStart, g_ob[i].top, tRight, g_ob[i].bot, fc);

         string lbl = g_ob[i].bullish ? "Demand OB" : "Supply OB";
         if(g_ob[i].hasFVG)
            lbl += " +FVG";
         if(g_ob[i].hasSweep)
            lbl += " +Sweep";
         if(g_ob[i].touched)
            lbl += " (tested)";
         ObjText(nm + "T", tRight, (g_ob[i].top + g_ob[i].bot) / 2.0, lbl,
                 clrWhite, InpFontSize, ANCHOR_RIGHT);
         drawn++;
        }
     }

   if(InpShowStructure)
     {
      int from = MathMax(0, g_evCnt - InpMaxEvents);
      for(int e = from; e < g_evCnt; e++)
        {
         string nm = PFX_A + "EV" + IntegerToString(e);
         color  c  = g_ev[e].choch ? InpColCHOCH : InpColBOS;
         ObjLine(nm, g_ev[e].t1, g_ev[e].price, g_ev[e].t2, g_ev[e].price,
                 c, g_ev[e].choch ? STYLE_DASH : STYLE_SOLID, 1);
         datetime tm = (datetime)((long)g_ev[e].t1 + ((long)g_ev[e].t2 - (long)g_ev[e].t1) / 2);
         ObjText(nm + "T", tm, g_ev[e].price, g_ev[e].choch ? "CHOCH" : "BOS", c,
                 InpFontSize, g_ev[e].bullish ? ANCHOR_LOWER : ANCHOR_UPPER);
        }
     }

   if(InpShowLiquidity)
     {
      for(int q = 0; q < g_eqCnt; q++)
        {
         string nm = PFX_A + "EQ" + IntegerToString(q);
         ObjLine(nm, g_eq[q].t1, g_eq[q].price, g_eq[q].t2, g_eq[q].price,
                 InpColLiq, STYLE_DOT, 1);
         datetime tm = (datetime)((long)g_eq[q].t1 + ((long)g_eq[q].t2 - (long)g_eq[q].t1) / 2);
         ObjText(nm + "T", tm, g_eq[q].price, g_eq[q].isHigh ? "EQH" : "EQL",
                 InpColLiq, InpFontSize - 1, g_eq[q].isHigh ? ANCHOR_LOWER : ANCHOR_UPPER);
        }
      int fromS = MathMax(0, g_swCnt - 8);
      for(int s = fromS; s < g_swCnt; s++)
        {
         string nm = PFX_A + "SW" + IntegerToString(s);
         ObjText(nm, g_sw[s].t, g_sw[s].price, "x Sweep", InpColLiq, InpFontSize - 1,
                 g_sw[s].isHigh ? ANCHOR_LOWER : ANCHOR_UPPER);
        }
     }

   // the TL engine draws its own lines; these are the plain analysis lines
   if(InpShowTrendLines && !UseTL())
     {
      DrawTL(g_tlUp, PFX_A + "TLUP", "Support TL");
      DrawTL(g_tlDn, PFX_A + "TLDN", "Resistance TL");
     }

   if(InpShowSCI && UseSCI())
     {
      DrawSCI(+1, g_sciSell);
      DrawSCI(-1, g_sciBuy);
     }

   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Trade tracking + visuals                                         |
//+------------------------------------------------------------------+
int FindTV(ulong id)
  {
   for(int k = 0; k < g_tvCnt; k++)
      if(g_tv[k].id == id)
         return k;
   return -1;
  }

void RecalcStats()
  {
   g_wins   = 0;
   g_losses = 0;
   g_net    = 0.0;
   if(!HistorySelect(0, TimeCurrent() + 86400))
      return;
   int total = HistoryDealsTotal();

   ulong  ids[];
   double pl[], vin[], vout[];
   int    cnt = 0;
   for(int i = 0; i < total; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      if(!IsOurMagic(HistoryDealGetInteger(tk, DEAL_MAGIC)))
         continue;
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol)
         continue;
      if(HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN)
         continue;
      ulong id = (ulong)HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      bool known = false;
      for(int k = cnt - 1; k >= 0; k--)
         if(ids[k] == id)
           {
            known = true;
            break;
           }
      if(known)
         continue;
      ArrayResize(ids, cnt + 1, 256);
      ArrayResize(pl, cnt + 1, 256);
      ArrayResize(vin, cnt + 1, 256);
      ArrayResize(vout, cnt + 1, 256);
      ids[cnt] = id;
      pl[cnt] = 0.0;
      vin[cnt] = 0.0;
      vout[cnt] = 0.0;
      cnt++;
     }

   for(int i = 0; i < total; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      ulong id = (ulong)HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      for(int k = cnt - 1; k >= 0; k--)
        {
         if(ids[k] != id)
            continue;
         pl[k] += HistoryDealGetDouble(tk, DEAL_PROFIT)
                  + HistoryDealGetDouble(tk, DEAL_SWAP)
                  + HistoryDealGetDouble(tk, DEAL_COMMISSION)
                  + HistoryDealGetDouble(tk, DEAL_FEE);
         if(HistoryDealGetInteger(tk, DEAL_ENTRY) == DEAL_ENTRY_IN)
            vin[k] += HistoryDealGetDouble(tk, DEAL_VOLUME);
         else
            vout[k] += HistoryDealGetDouble(tk, DEAL_VOLUME);
         break;
        }
     }

   for(int k = 0; k < cnt; k++)
     {
      g_net += pl[k];
      if(vout[k] < vin[k] - 1e-8)
         continue;                          // still open
      if(pl[k] >= 0.0)
         g_wins++;
      else
         g_losses++;
     }
  }

bool ResolveClose(int k)
  {
   if(!HistorySelectByPosition(g_tv[k].id))
      return false;
   int    total  = HistoryDealsTotal();
   bool   found  = false;
   double profit = 0.0;
   double exVol  = 0.0;
   double exSum  = 0.0;
   for(int i = 0; i < total; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0)
         continue;
      profit += HistoryDealGetDouble(d, DEAL_PROFIT)
                + HistoryDealGetDouble(d, DEAL_SWAP)
                + HistoryDealGetDouble(d, DEAL_COMMISSION)
                + HistoryDealGetDouble(d, DEAL_FEE);
      long en = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
        {
         found = true;
         g_tv[k].tClose    = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
         double v = HistoryDealGetDouble(d, DEAL_VOLUME);
         exVol += v;
         exSum += v * HistoryDealGetDouble(d, DEAL_PRICE);
         if(exVol > 0.0)
            g_tv[k].exitPrice = exSum / exVol;
        }
     }
   if(!found)
      return false;
   g_tv[k].profit = profit;
   g_tv[k].closed = true;
   return true;
  }

void SyncTrades()
  {
   bool changed = false;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(!IsOurMagic(PositionGetInteger(POSITION_MAGIC)))
         continue;
      ulong id = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(FindTV(id) >= 0)
         continue;

      TradeViz t;
      t.ticket     = tk;
      t.id         = id;
      t.isBuy      = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      t.tOpen      = (datetime)PositionGetInteger(POSITION_TIME);
      t.entry      = PositionGetDouble(POSITION_PRICE_OPEN);
      t.sl         = PositionGetDouble(POSITION_SL);
      t.tp         = PositionGetDouble(POSITION_TP);
      t.lots       = PositionGetDouble(POSITION_VOLUME);
      t.closed     = false;
      t.drawnFinal = false;
      t.tClose     = 0;
      t.exitPrice  = 0.0;
      t.profit     = 0.0;
      ArrayResize(g_tv, g_tvCnt + 1);
      g_tv[g_tvCnt] = t;
      g_tvCnt++;
      changed = true;
     }

   for(int k = 0; k < g_tvCnt; k++)
     {
      if(g_tv[k].closed)
         continue;
      if(PositionSelectByTicket(g_tv[k].ticket))
         continue;
      if(ResolveClose(k))
        {
         changed = true;
         GlobalVariableDel(GVKey("osl_" + (string)g_tv[k].ticket));
         MgmtForget(g_tv[k].ticket);
        }
     }

   static double lastBalance = 0.0;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(changed || bal != lastBalance)
     {
      lastBalance = bal;
      RecalcStats();
     }
  }

string TradeTitle(const TradeViz &t)
  {
   string s = (t.isBuy ? "BUY " : "SELL ") + DoubleToString(t.lots, 2);
   if(!t.closed && PositionSelectByTicket(t.ticket))
     {
      double pl   = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double risk = MathAbs(t.entry - t.sl);
      double px   = t.isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_BID)
                            : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double rr   = 0.0;
      if(risk > 0.0)
         rr = (t.isBuy ? (px - t.entry) : (t.entry - px)) / risk;
      s += StringFormat("   open  %+.2fR  %+.2f", rr, pl);
     }
   return s;
  }

void DrawTrade(int k)
  {
   TradeViz t = g_tv[k];
   string   b = PFX_T + IntegerToString((long)t.id) + "_";
   int      ps = PeriodSeconds();

   datetime tEnd = t.closed ? t.tClose : (iTime(_Symbol, _Period, 0) + ps * 3);
   if(tEnd <= t.tOpen)
      tEnd = t.tOpen + ps;

   double risk   = MathAbs(t.entry - t.sl);
   double reward = MathAbs(t.tp - t.entry);

   if(t.tp > 0.0)
      ObjRect(b + "RW", t.tOpen, t.entry, tEnd, t.tp, InpColTPBox);
   if(t.sl > 0.0)
      ObjRect(b + "RK", t.tOpen, t.entry, tEnd, t.sl, InpColSLBox);

   ObjLine(b + "EN", t.tOpen, t.entry, tEnd, t.entry, clrWhite, STYLE_DOT, 1);
   ObjArrow(b + "AR", t.isBuy ? OBJ_ARROW_BUY : OBJ_ARROW_SELL, t.tOpen, t.entry,
            t.isBuy ? InpColWin : InpColLoss);

   double topP = MathMax(t.entry, MathMax(t.tp, t.sl));
   color  tc   = clrWhite;
   if(t.closed)
      tc = (t.profit >= 0.0) ? InpColWin : InpColLoss;
   ObjText(b + "TT", t.tOpen, topP, TradeTitle(t), tc, InpFontSize + 1, ANCHOR_LEFT_LOWER);

   if(!t.closed)
     {
      ObjText(b + "LE", tEnd, t.entry, "ENTRY " + DoubleToString(t.entry, _Digits),
              clrWhite, InpFontSize, ANCHOR_LEFT);
      if(t.sl > 0.0)
         ObjText(b + "LS", tEnd, t.sl, "SL " + DoubleToString(t.sl, _Digits) + "  (-1R)",
                 InpColLoss, InpFontSize, ANCHOR_LEFT);
      if(t.tp > 0.0 && risk > 0.0)
         ObjText(b + "LT", tEnd, t.tp,
                 "TP " + DoubleToString(t.tp, _Digits) + "  (+" + DoubleToString(reward / risk, 1) + "R)",
                 InpColWin, InpFontSize, ANCHOR_LEFT);
     }
   else
     {
      ObjectDelete(0, b + "LE");
      ObjectDelete(0, b + "LS");
      ObjectDelete(0, b + "LT");

      double rr = 0.0;
      if(risk > 0.0)
         rr = (t.isBuy ? (t.exitPrice - t.entry) : (t.entry - t.exitPrice)) / risk;
      string res = StringFormat("%s  %+.2fR  %+.2f %s", (t.profit >= 0.0 ? "WIN" : "LOSS"),
                                rr, t.profit, AccountInfoString(ACCOUNT_CURRENCY));
      ObjText(b + "RS", t.tClose, t.exitPrice, res, tc, InpFontSize + 1, ANCHOR_LEFT);
      ObjArrow(b + "EX", (t.profit >= 0.0) ? OBJ_ARROW_CHECK : OBJ_ARROW_STOP,
               t.tClose, t.exitPrice, tc);
     }
  }

void UpdateTradeVisuals()
  {
   if(!CanDraw())
      return;
   bool any = false;
   for(int k = 0; k < g_tvCnt; k++)
     {
      if(g_tv[k].closed && g_tv[k].drawnFinal)
         continue;
      DrawTrade(k);
      if(g_tv[k].closed)
         g_tv[k].drawnFinal = true;
      any = true;
     }
   if(any)
      ChartRedraw();
  }

//+------------------------------------------------------------------+
//| TREND LINE ENGINE                                                |
//+------------------------------------------------------------------+
int TLCountPositions()
  {
   return CountByMagic(InpTLMagic);
  }

void RestoreState()
  {
   gDir = 0; gFirstEntry = 0; gLastEntry = 0; gRisk = 0; gPartialDone = false;
   double firstT = 0;
   for(int i = 0; i < PositionsTotal(); i++)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpTLMagic)
         continue;
      int d = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      double ot = (double)PositionGetInteger(POSITION_TIME);
      gDir = d;
      if(firstT == 0 || ot < firstT)
        {
         firstT = ot;
         gFirstEntry = op;
        }
      if(gLastEntry == 0 || (d == 1 ? op > gLastEntry : op < gLastEntry))
         gLastEntry = op;
     }
   if(gDir != 0)
     {
      gRisk = GlobalVariableCheck(RiskKey()) ? GlobalVariableGet(RiskKey()) : 0;
      if(gRisk <= 0)
         gPartialDone = true;   // unknown risk -> no partial/scaling until flat
      if(gRisk > 0 && GlobalVariableCheck(GVKey("partial")))
         gPartialDone = (GlobalVariableGet(GVKey("partial")) > 0);
      gLineT1 = (datetime)GlobalVariableGet(GVKey("lt1"));
      gLineP1 = GlobalVariableGet(GVKey("lp1"));
      gLineT2 = (datetime)GlobalVariableGet(GVKey("lt2"));
      gLineP2 = GlobalVariableGet(GVKey("lp2"));
     }
  }

// open risk (money) of current TL positions given their SL
double OpenRiskMoney()
  {
   double sum = 0;
   for(int i = 0; i < PositionsTotal(); i++)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpTLMagic)
         continue;
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL);
      double vol = PositionGetDouble(POSITION_VOLUME);
      double dist = (sl <= 0) ? gRisk : ((gDir > 0) ? op - sl : sl - op);
      if(dist < 0)
         dist = 0;
      sum += MoneyPerLot(dist) * vol;
     }
   return sum;
  }

//=== time / news filters (ALL strategies) ==========================
bool InWin(int h, int a, int b)
  {
   if(a <= b)
      return (h >= a && h < b);
   return (h >= a || h < b);
  }

bool InKillzone()
  {
   if(!InpUseKillzones)
      return true;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int h = ((dt.hour - InpGMTOffset) % 24 + 24) % 24;
   return InWin(h, InpKZ1Start, InpKZ1End) || InWin(h, InpKZ2Start, InpKZ2End);
  }

bool FridayLate()
  {
   if(!InpFridayClose)
      return false;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   return (dt.day_of_week == 5 && dt.hour >= InpFridayHour);
  }

bool CheckNews()
  {
   if(!InpUseNews)
      return false;
   if((bool)MQLInfoInteger(MQL_TESTER))
      return false;
   datetime now = TimeTradeServer();
   string cur[];
   int n = StringSplit(InpNewsCurrencies, ',', cur);
   for(int c = 0; c < n; c++)
     {
      StringTrimLeft(cur[c]);
      StringTrimRight(cur[c]);
      if(StringLen(cur[c]) == 0)
         continue;
      MqlCalendarValue v[];
      int got = CalendarValueHistory(v, now - InpNewsAfterMin * 60, now + InpNewsBeforeMin * 60, NULL, cur[c]);
      for(int i = 0; i < got; i++)
        {
         MqlCalendarEvent ev;
         if(CalendarEventById(v[i].event_id, ev) && ev.importance == CALENDAR_IMPORTANCE_HIGH)
            return true;
        }
     }
   return false;
  }

bool EntryWindowOK(string &why)
  {
   if(gHalted)        { why = "HALTED: max drawdown";  return false; }
   if(gDayHalt)       { why = "HALTED: daily loss";    return false; }
   if(FridayLate())   { why = "Friday close window";   return false; }
   if(!InKillzone())  { why = "Outside kill zone";     return false; }
   if(gNewsBlock)     { why = "News window";           return false; }
   if(!SpreadOK())    { why = "Spread too wide";       return false; }
   return true;
  }

//=== swing / line detection ========================================
bool TLIsSwingHigh(const MqlRates &r[], int i, int S)
  {
   double h = r[i].high;
   for(int k = 1; k <= S; k++)
     {
      if(r[i - k].high >= h)
         return false;
      if(r[i + k].high >  h)
         return false;
     }
   return true;
  }

bool TLIsSwingLow(const MqlRates &r[], int i, int S)
  {
   double l = r[i].low;
   for(int k = 1; k <= S; k++)
     {
      if(r[i - k].low <= l)
         return false;
      if(r[i + k].low <  l)
         return false;
     }
   return true;
  }

// Best valid line: closes between the older anchor and bar 2 never violate it
// (bar 1 is therefore the first break), enough touches, sane slope.
bool BuildLine(const MqlRates &r[], int total, bool support, double atr, SLine &L)
  {
   L.ok = false;
   L.touches = 0;
   int S = InpTLSwingStrength;
   int maxI = MathMin(InpTLLookbackBars, total - S - 2);
   int sw[];
   ArrayResize(sw, 0);
   for(int i = S + 1; i <= maxI; i++)
     {
      bool is = support ? TLIsSwingLow(r, i, S) : TLIsSwingHigh(r, i, S);
      if(is)
        {
         int m = ArraySize(sw);
         ArrayResize(sw, m + 1);
         sw[m] = i;
        }
     }
   int n = ArraySize(sw);
   if(n < 2)
      return false;
   double tol = InpLineTolATR * atr;
   double bestScore = -1e18;

   int amax = MathMin(n - 2, 7);
   for(int a = 0; a <= amax; a++)               // a = newer anchor
     {
      int bmax = MathMin(n - 1, a + 8);
      for(int b = a + 1; b <= bmax; b++)        // b = older anchor
        {
         int ia = sw[a], ib = sw[b];
         if(ib - ia < InpMinSwingGap)
            continue;
         double pa = support ? r[ia].low : r[ia].high;
         double pb = support ? r[ib].low : r[ib].high;
         if(support  && !(pa > pb))
            continue;
         if(!support && !(pa < pb))
            continue;
         if(InpMaxSlopeATR > 0)
           {
            double slope = MathAbs(pa - pb) / (double)(ib - ia);
            if(slope > InpMaxSlopeATR * atr)
               continue;
           }
         bool valid = true;
         int touches = 0, lastT = 9999;
         for(int s = ib; s >= 2; s--)
           {
            double lv = LineValue4(r[ib].time, pb, r[ia].time, pa, r[s].time);
            if(support  && r[s].close < lv - tol) { valid = false; break; }
            if(!support && r[s].close > lv + tol) { valid = false; break; }
            double ext = support ? r[s].low : r[s].high;
            if(MathAbs(ext - lv) <= tol && (lastT - s >= 3 || lastT == 9999))
              {
               touches++;
               lastT = s;
              }
           }
         if(!valid)
            continue;
         if(touches < InpMinTouches)
            continue;
         double score = touches * 1000.0 - ia;
         if(score > bestScore)
           {
            bestScore = score;
            L.ok = true;
            L.t1 = r[ib].time;
            L.p1 = pb;
            L.t2 = r[ia].time;
            L.p2 = pa;
            L.touches = touches;
           }
        }
     }
   return L.ok;
  }

//=== ICT confluence (TL) ===========================================
int FindSweep(const MqlRates &r[], int total, int dir)
  {
   for(int k = 1; k <= InpSweepBars; k++)
     {
      if(k + InpSweepRange >= total)
         break;
      if(dir < 0)
        {
         double hh = -1e18;
         for(int j = k + 1; j <= k + InpSweepRange; j++)
            hh = MathMax(hh, r[j].high);
         if(r[k].high > hh && r[k].close < hh)
            return k;
        }
      else
        {
         double ll = 1e18;
         for(int j = k + 1; j <= k + InpSweepRange; j++)
            ll = MathMin(ll, r[j].low);
         if(r[k].low < ll && r[k].close > ll)
            return k;
        }
     }
   return -1;
  }

int FindFVG(const MqlRates &r[], int total, int dir, double atr, double &top, double &bot)
  {
   for(int k = 1; k <= InpFVGBars; k++)
     {
      if(k + 2 >= total)
         break;
      if(dir < 0 && r[k].high < r[k + 2].low && (r[k + 2].low - r[k].high) >= InpTLFVGMinATR * atr)
        {
         top = r[k + 2].low;
         bot = r[k].high;
         return k;
        }
      if(dir > 0 && r[k].low > r[k + 2].high && (r[k].low - r[k + 2].high) >= InpTLFVGMinATR * atr)
        {
         top = r[k].low;
         bot = r[k + 2].high;
         return k;
        }
     }
   return -1;
  }

//=== TL drawing ====================================================
void DrawLine(const string name, const SLine &L, color clr, const string txt, bool dashed)
  {
   if(!CanDraw())
      return;
   if(!InpDrawLines)
      return;
   if(!L.ok)
     {
      ObjectDelete(0, name);
      ObjectDelete(0, name + "_lbl");
      return;
     }
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, L.t1, L.p1, L.t2, L.p2);
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, L.t1);
   ObjectSetDouble (0, name, OBJPROP_PRICE, 0, L.p1);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, L.t2);
   ObjectSetDouble (0, name, OBJPROP_PRICE, 1, L.p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, dashed ? 1 : 2);
   ObjectSetInteger(0, name, OBJPROP_STYLE, dashed ? STYLE_DASH : STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetString (0, name, OBJPROP_TEXT, txt);

   string ln = name + "_lbl";
   datetime tnow = iTime(_Symbol, _Period, 0);
   double v = LineValue(L, tnow);
   if(ObjectFind(0, ln) < 0)
      ObjectCreate(0, ln, OBJ_TEXT, 0, tnow, v);
   ObjectSetInteger(0, ln, OBJPROP_TIME, 0, tnow);
   ObjectSetDouble (0, ln, OBJPROP_PRICE, 0, v);
   ObjectSetString (0, ln, OBJPROP_TEXT, "  " + txt);
   ObjectSetInteger(0, ln, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, ln, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, ln, OBJPROP_ANCHOR, ANCHOR_LEFT);
   ObjectSetInteger(0, ln, OBJPROP_SELECTABLE, false);
  }

void DrawSwingPoints(const SLine &L, bool support)
  {
   if(!CanDraw())
      return;
   if(!InpDrawSwings)
      return;
   string base = PFX + (support ? "S" : "R");
   if(!L.ok)
     {
      ObjectDelete(0, base + "1");
      ObjectDelete(0, base + "2");
      return;
     }
   color c = support ? InpSupportColor : InpResistColor;
   for(int k = 0; k < 2; k++)
     {
      string nm = base + (string)(k + 1);
      datetime t = (k == 0) ? L.t1 : L.t2;
      double p = (k == 0) ? L.p1 : L.p2;
      if(ObjectFind(0, nm) < 0)
         ObjectCreate(0, nm, OBJ_ARROW, 0, t, p);
      ObjectSetInteger(0, nm, OBJPROP_TIME, 0, t);
      ObjectSetDouble (0, nm, OBJPROP_PRICE, 0, p);
      ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, 159);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, support ? ANCHOR_TOP : ANCHOR_BOTTOM);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
      ObjectSetInteger(0, nm, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
     }
  }

void MarkTrade(const string tag, datetime t, double price, int dir, double sl)
  {
   if(!CanDraw())
      return;
   string n = PFX + tag + "_" + (string)(long)t;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_ARROW, 0, t, price);
   ObjectSetInteger(0, n, OBJPROP_ARROWCODE, dir > 0 ? 233 : 234);
   ObjectSetInteger(0, n, OBJPROP_COLOR, dir > 0 ? InpBuyColor : InpSellColor);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, 3);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, dir > 0 ? ANCHOR_TOP : ANCHOR_BOTTOM);
   if(sl > 0)
     {
      string s = n + "_sl";
      if(ObjectFind(0, s) < 0)
         ObjectCreate(0, s, OBJ_ARROW, 0, t, sl);
      ObjectSetInteger(0, s, OBJPROP_ARROWCODE, 4);
      ObjectSetInteger(0, s, OBJPROP_COLOR, clrGray);
     }
  }

void MarkText(const string tag, datetime t, double price, const string txt, color clr)
  {
   if(!CanDraw())
      return;
   string n = PFX + tag + "_" + (string)(long)t;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_TEXT, 0, t, price);
   ObjectSetString (0, n, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
  }

void DrawFVG(datetime t0, double top, double bot)
  {
   if(!CanDraw())
      return;
   string n = PFX + "FVG_" + (string)(long)t0;
   datetime t1 = iTime(_Symbol, _Period, 0) + (datetime)(PeriodSeconds() * 6);
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_RECTANGLE, 0, t0, top, t1, bot);
   ObjectSetInteger(0, n, OBJPROP_COLOR, InpTLFVGColor);
   ObjectSetInteger(0, n, OBJPROP_FILL, true);
   ObjectSetInteger(0, n, OBJPROP_BACK, true);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
  }

//=== TL order management ===========================================
double GroupSL()
  {
   double sl = 0;
   for(int i = 0; i < PositionsTotal(); i++)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpTLMagic)
         continue;
      double s = PositionGetDouble(POSITION_SL);
      if(s <= 0)
         continue;
      if(sl == 0 || (gDir > 0 ? s > sl : s < sl))
         sl = s;
     }
   return sl;
  }

double GroupTP()
  {
   for(int i = 0; i < PositionsTotal(); i++)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpTLMagic)
         continue;
      return PositionGetDouble(POSITION_TP);
     }
   return 0;
  }

void ApplySL(double newSL)
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minD = MinStopDist();
   newSL = NormalizeDouble(newSL, _Digits);
   if(gDir > 0 && newSL > bid - minD)
      return;
   if(gDir < 0 && newSL < ask + minD)
      return;
   double frz = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   double px  = (gDir > 0) ? bid : ask;
   if(frz > 0 && MathAbs(newSL - px) < frz)
      return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpTLMagic)
         continue;
      double cur = PositionGetDouble(POSITION_SL);
      bool better = (cur == 0) || (gDir > 0 ? newSL > cur : newSL < cur);
      if(better)
        {
         if(!trade.PositionModify(tk, newSL, PositionGetDouble(POSITION_TP)))
            Print("SMC: SL modify failed, retcode ", trade.ResultRetcode());
        }
     }
  }

void TLCloseAll(const string why)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpTLMagic)
         continue;
      trade.PositionClose(tk);
     }
   gPend.on = false;
   gStatus = "Closed all: " + why;
  }

bool OpenFirst(int dir, double slPrice, const SLine &L, double atr, const string tag)
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double price = dir > 0 ? ask : bid;
   double v0 = LineValue(L, TimeCurrent());
   double past = dir < 0 ? (v0 - bid) : (ask - v0);
   if(InpMaxChaseATR > 0 && past > InpMaxChaseATR * atr)
     {
      gStatus = "Skipped: price chased away";
      return false;
     }

   // stop must be on the correct side of price
   if((dir > 0 && slPrice >= price) || (dir < 0 && slPrice <= price))
     {
      gStatus = "Skipped: SL on wrong side";
      return false;
     }

   double dist = MathAbs(price - slPrice);
   if(dist < MinStopDist() * 1.2)
     {
      gStatus = "Skipped: SL too tight";
      return false;
     }
   double sl = NormalizeDouble(slPrice, _Digits);
   double tp = 0;
   if(InpTLRR > 0)
      tp = NormalizeDouble(dir > 0 ? price + dist * InpTLRR : price - dist * InpTLRR, _Digits);

   if(InpTLRiskPercent <= 0 && InpTLLots <= 0)
     {
      gStatus = "Skipped: lot size 0";
      return false;
     }

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double lots = (InpTLRiskPercent > 0) ? LotsForRisk(bal * InpTLRiskPercent / 100.0, dist) : NormLots(InpTLLots);
   if(InpMaxTotalRiskPct > 0)
     {
      double cap = LotsForRisk(bal * InpMaxTotalRiskPct / 100.0, dist);
      if(cap <= 0)
        {
         gStatus = "Skipped: risk cap < min lot";
         return false;
        }
      lots = MathMin(lots, cap);
     }
   if(lots <= 0)
     {
      gStatus = "Skipped: lot size 0";
      return false;
     }
   if(!MarginOK(dir, lots, price))
     {
      gStatus = "Skipped: not enough margin";
      return false;
     }

   bool ok = (dir > 0) ? trade.Buy(lots, _Symbol, 0, sl, tp, "TLB " + tag)
                       : trade.Sell(lots, _Symbol, 0, sl, tp, "TLB " + tag);
   if(!ok)
     {
      gStatus = "Order failed: " + (string)trade.ResultRetcode();
      return false;
     }

   gDir = dir;
   gRisk = dist;
   gPartialDone = false;
   gFirstEntry = trade.ResultPrice() > 0 ? trade.ResultPrice() : price;
   gLastEntry = gFirstEntry;
   gLineT1 = L.t1; gLineP1 = L.p1; gLineT2 = L.t2; gLineP2 = L.p2;
   gPend.on = false;
   GlobalVariableSet(RiskKey(), gRisk);
   GlobalVariableSet(GVKey("partial"), 0);
   GlobalVariableSet(GVKey("lt1"), (double)L.t1);
   GlobalVariableSet(GVKey("lp1"), L.p1);
   GlobalVariableSet(GVKey("lt2"), (double)L.t2);
   GlobalVariableSet(GVKey("lp2"), L.p2);
   MarkTrade("E", TimeCurrent(), gFirstEntry, dir, sl);
   gStatus = (dir > 0 ? "BUY " : "SELL ") + tag;
   return true;
  }

void TryAdd()
  {
   if(IsNetting())
      return;
   if(gDir == 0 || gRisk <= 0 || InpMaxPositions <= 1)
      return;
   int n = TLCountPositions();
   if(n == 0 || n >= InpMaxPositions)
      return;
   if(gAddTryBar == g_lastBar)
      return;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double step = InpAddStepR * gRisk;
   bool trig = (gDir > 0) ? (bid >= gLastEntry + step) : (ask <= gLastEntry - step);
   if(!trig || !UseTL() || !InpAutoTrade || !SpreadOK() || gHalted || gDayHalt || FridayLate())
      return;
   gAddTryBar = g_lastBar;

   if(InpMoveSLtoBE)
      ApplySL(gFirstEntry);
   double sl = GroupSL();
   if(sl <= 0)
      return;
   double minD = MinStopDist();
   if(gDir > 0 && sl > bid - minD)
      return;
   if(gDir < 0 && sl < ask + minD)
      return;

   double price = gDir > 0 ? ask : bid;
   double dist  = MathAbs(price - sl);
   double lots;
   if(InpAddLots > 0)
      lots = NormLots(InpAddLots);
   else if(InpTLLots > 0)
      lots = NormLots(InpTLLots);
   else
      lots = LotsForRisk(AccountInfoDouble(ACCOUNT_BALANCE) * InpTLRiskPercent / 100.0, dist);
   if(InpMaxTotalRiskPct > 0)
     {
      double allowed = AccountInfoDouble(ACCOUNT_BALANCE) * InpMaxTotalRiskPct / 100.0 - OpenRiskMoney();
      double capLots = LotsForRisk(allowed, dist);
      if(capLots <= 0)
        {
         gStatus = "Add skipped: risk cap";
         return;
        }
      lots = MathMin(lots, capLots);
     }
   if(lots <= 0)
      return;
   if(!MarginOK(gDir, lots, price))
     {
      gStatus = "Add skipped: margin";
      return;
     }

   double tp = GroupTP();
   bool ok = (gDir > 0) ? trade.Buy(lots, _Symbol, 0, sl, tp, "TLB add")
                        : trade.Sell(lots, _Symbol, 0, sl, tp, "TLB add");
   if(ok)
     {
      gLastEntry = trade.ResultPrice() > 0 ? trade.ResultPrice() : price;
      MarkTrade("A", TimeCurrent(), gLastEntry, gDir, 0);
      gStatus = "Added position #" + (string)(n + 1);
     }
  }

void TryPartial()
  {
   if(!InpUsePartial || !InpAutoTrade || !UseTL() || gPartialDone || gDir == 0 || gRisk <= 0)
      return;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double prof = (gDir > 0) ? (bid - gFirstEntry) : (gFirstEntry - ask);
   if(prof < InpPartialAtR * gRisk)
      return;
   gPartialDone = true;
   GlobalVariableSet(GVKey("partial"), 1);
   double step = VolStep();
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpTLMagic)
         continue;
      double vol = PositionGetDouble(POSITION_VOLUME);
      double cv = MathFloor(vol * InpPartialPct / 100.0 / step + 1e-9) * step;
      if(cv < VolMin() || vol - cv < VolMin())
         continue;
      trade.PositionClosePartial(tk, NormalizeDouble(cv, 8));
     }
   if(InpBEonPartial)
      ApplySL(gFirstEntry);
   gStatus = "Partial TP taken";
  }

double SwingTrailSL(const MqlRates &r[], int total, double atr)
  {
   int S = InpTLSwingStrength;
   int maxI = MathMin(60, total - S - 2);
   double minD = MinStopDist();
   double slBuf = InpTLSLBufferATR * atr;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   for(int i = S + 1; i <= maxI; i++)
     {
      if(gDir < 0 && TLIsSwingHigh(r, i, S))
        {
         double c = r[i].high + slBuf;
         if(c > ask + minD)
            return c;
        }
      if(gDir > 0 && TLIsSwingLow(r, i, S))
        {
         double c = r[i].low - slBuf;
         if(c < bid - minD)
            return c;
        }
     }
   return 0;
  }

//=== TL entry logic ================================================
bool SetupFilters(const MqlRates &r[], int total, int dir, double atr, string &why)
  {
   if(InpUseTrend)
     {
      if(gTrend != dir)
        {
         why = "Blocked: HTF trend";
         return false;
        }
     }
   if(InpUseSweep)
     {
      int sk = FindSweep(r, total, dir);
      if(sk < 0)
        {
         why = "Blocked: no liquidity sweep";
         return false;
        }
     }
   if(InpUseFVG)
     {
      double top, bot;
      if(FindFVG(r, total, dir, atr, top, bot) < 0)
        {
         why = "Blocked: no FVG";
         return false;
        }
     }
   return true;
  }

void DrawConfluence(const MqlRates &r[], int total, int dir, double atr)
  {
   int sk = FindSweep(r, total, dir);
   if(sk > 0 && InpUseSweep)
      MarkText("SW", r[sk].time, dir < 0 ? r[sk].high : r[sk].low, "SWEEP", clrGold);
   double top, bot;
   int fk = FindFVG(r, total, dir, atr, top, bot);
   if(fk > 0 && InpUseFVG)
      DrawFVG(r[fk + 2].time, top, bot);
  }

bool CheckPending(const MqlRates &r[], int total, double atr)
  {
   if(!gPend.on)
      return false;
   gPend.bars++;
   if(gPend.bars > InpRetestMaxBars)
     {
      gPend.on = false;
      gStatus = "Retest expired";
      return false;
     }
   double v1 = LineValue(gPend.line, r[1].time);
   double buf = InpBreakBufferATR * atr, tol = InpLineTolATR * atr, slBuf = InpTLSLBufferATR * atr;

   if(gPend.dir < 0)
     {
      if(r[1].close > v1 + buf)
        {
         gPend.on = false;
         gStatus = "Retest failed (reclaimed)";
         return false;
        }
      bool touched = r[1].high >= v1 - tol;
      bool rej = (r[1].close < r[1].open) && (r[1].close < v1);
      if(touched && rej)
        {
         string why = "";
         if(!SetupFilters(r, total, -1, atr, why))
           {
            gStatus = why;
            return false;
           }
         if(OpenFirst(-1, MathMax(v1, r[1].high) + slBuf, gPend.line, atr, "retest"))
           {
            DrawConfluence(r, total, -1, atr);
            return true;
           }
        }
     }
   else
     {
      if(r[1].close < v1 - buf)
        {
         gPend.on = false;
         gStatus = "Retest failed (reclaimed)";
         return false;
        }
      bool touched = r[1].low <= v1 + tol;
      bool rej = (r[1].close > r[1].open) && (r[1].close > v1);
      if(touched && rej)
        {
         string why = "";
         if(!SetupFilters(r, total, 1, atr, why))
           {
            gStatus = why;
            return false;
           }
         if(OpenFirst(1, MathMin(v1, r[1].low) - slBuf, gPend.line, atr, "retest"))
           {
            DrawConfluence(r, total, 1, atr);
            return true;
           }
        }
     }
   return false;
  }

void CheckBreak(const MqlRates &r[], int total, double atr, int dir, const SLine &L)
  {
   datetime key = (dir < 0) ? gUsedKeySell : gUsedKeyBuy;
   if(!L.ok || L.t1 == key)
      return;
   if(gPend.on)
      return;
   double v1 = LineValue(L, r[1].time);
   double buf = InpBreakBufferATR * atr, tol = InpLineTolATR * atr, slBuf = InpTLSLBufferATR * atr;
   bool brk, rej;
   if(dir < 0)
     {
      brk = r[1].close < v1 - buf;
      rej = (r[1].close < r[1].open) && (r[1].high >= v1 - tol);
     }
   else
     {
      brk = r[1].close > v1 + buf;
      rej = (r[1].close > r[1].open) && (r[1].low <= v1 + tol);
     }
   if(!brk)
      return;
   MarkText("BRK", r[1].time, dir < 0 ? r[1].low : r[1].high, dir < 0 ? "break v" : "break ^",
            dir < 0 ? InpSellColor : InpBuyColor);

   if(InpTLEntryMode != TLE_RETEST && (!InpRequireReject || rej))
     {
      string why = "";
      if(SetupFilters(r, total, dir, atr, why))
        {
         double sl = (dir < 0) ? MathMax(v1, r[1].high) + slBuf : MathMin(v1, r[1].low) - slBuf;
         if(OpenFirst(dir, sl, L, atr, "break"))
           {
            if(dir < 0) gUsedKeySell = L.t1;
            else        gUsedKeyBuy = L.t1;
            DrawConfluence(r, total, dir, atr);
            return;
           }
        }
      else
         gStatus = why;
     }
   if(InpTLEntryMode != TLE_BREAK)
     {
      if(dir < 0) gUsedKeySell = L.t1;
      else        gUsedKeyBuy = L.t1;
      gPend.on = true;
      gPend.dir = dir;
      gPend.line = L;
      gPend.bars = 0;
      gStatus = "Break seen - waiting retest";
     }
  }

void TLOnNewBar()
  {
   int need = InpTLLookbackBars + InpTLSwingStrength + 40;
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int got = CopyRates(_Symbol, _Period, 0, need, r);
   if(got < 80)
      return;
   double a[];
   ArraySetAsSeries(a, true);
   if(CopyBuffer(hATR, 0, 1, 1, a) < 1)
      return;
   double atr = a[0];
   if(atr <= 0)
      return;

   BuildLine(r, got, true,  atr, gSup);
   BuildLine(r, got, false, atr, gRes);
   DrawLine(PFX + "SUP", gSup, InpSupportColor, "Support TL (sell) x" + (string)gSup.touches, false);
   DrawLine(PFX + "RES", gRes, InpResistColor,  "Resistance TL (buy) x" + (string)gRes.touches, false);
   DrawSwingPoints(gSup, true);
   DrawSwingPoints(gRes, false);

   int np = TLCountPositions();
   if(np == 0 && gDir != 0)
     {
      gDir = 0;
      GlobalVariableDel(RiskKey());
      gPartialDone = false;
     }

   if(np > 0 && gDir == 0)
     {
      RestoreState();
      if(gDir == 0)
        {
         gStatus = "TL position open - state unrestored, no new entries";
         return;
        }
     }

   //--- manage open trade
   if(np > 0 && gDir != 0)
     {
      if(InpExitOnReclaim && gLineT1 != 0)
        {
         double lv = LineValue4(gLineT1, gLineP1, gLineT2, gLineP2, r[1].time);
         double buf = InpBreakBufferATR * atr;
         if(gDir < 0 && r[1].close > lv + buf) { TLCloseAll("price reclaimed line"); return; }
         if(gDir > 0 && r[1].close < lv - buf) { TLCloseAll("price reclaimed line"); return; }
        }
      if(InpTrailMode != TRAIL_OFF && gRisk > 0)
        {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double prof = (gDir > 0) ? (bid - gFirstEntry) : (gFirstEntry - ask);
         if(prof >= InpTrailStartR * gRisk)
           {
            if(InpTrailMode == TRAIL_ATR || InpTrailMode == TRAIL_BOTH)
               ApplySL(gDir > 0 ? r[1].close - InpTrailATRMult * atr : r[1].close + InpTrailATRMult * atr);
            if(InpTrailMode == TRAIL_SWING || InpTrailMode == TRAIL_BOTH)
              {
               double ss = SwingTrailSL(r, got, atr);
               if(ss > 0)
                  ApplySL(ss);
              }
           }
        }
      gStatus = "Managing trade";
      return;
     }

   //--- flat: look for entries
   gStatus = "Scanning";
   string why = "";
   bool allowed = EntryWindowOK(why);
   if(allowed && !UseTL())       { allowed = false; why = "TL strategy off"; gPend.on = false; }
   if(allowed && !InpAutoTrade)  { allowed = false; why = "Auto trade off"; }
   if(allowed && !InSession())   { allowed = false; why = "Outside session"; }
   if(allowed && OtherEngineBlocks(InpTLMagic)) { allowed = false; why = "Waiting: other strategy trade open"; }
   if(!allowed)
      gStatus = why;

   if(gPend.on)
     {
      DrawLine(PFX + "PEND", gPend.line, gPend.dir < 0 ? InpSupportColor : InpResistColor,
               "Broken line - retest zone", true);
      if(allowed && CheckPending(r, got, atr))
         return;
      if(!allowed)
         gPend.bars++;
     }
   if(!gPend.on)
     {
      ObjectDelete(0, PFX + "PEND");
      ObjectDelete(0, PFX + "PEND_lbl");
     }

   if(allowed)
     {
      if(InpTradeSells)
         CheckBreak(r, got, atr, -1, gSup);
      if(gDir == 0 && InpTradeBuys)
         CheckBreak(r, got, atr, 1, gRes);
     }
  }

//+------------------------------------------------------------------+
//| Shared protection (every tick) and per-bar filters               |
//+------------------------------------------------------------------+
// balance at the start of the current server day (current balance minus today's deals)
double DayStartBalance()
  {
   datetime now = TimeCurrent();
   datetime ds  = (datetime)((long)now - ((long)now % 86400));
   double   bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(!HistorySelect(ds, now + 60))
      return bal;
   double sum = 0.0;
   int    tot = HistoryDealsTotal();
   for(int i = 0; i < tot; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      sum += HistoryDealGetDouble(tk, DEAL_PROFIT)
             + HistoryDealGetDouble(tk, DEAL_SWAP)
             + HistoryDealGetDouble(tk, DEAL_COMMISSION)
             + HistoryDealGetDouble(tk, DEAL_FEE);
     }
   return bal - sum;
  }

// our closed P&L (incl. costs) since 'from': own magic + symbol only
double OurClosedPnl(datetime from)
  {
   double sum = 0.0;
   if(!HistorySelect(from, TimeCurrent() + 60))
      return 0.0;
   int tot = HistoryDealsTotal();
   for(int i = 0; i < tot; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      if(!IsOurMagic(HistoryDealGetInteger(tk, DEAL_MAGIC)))
         continue;
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol)
         continue;
      sum += HistoryDealGetDouble(tk, DEAL_PROFIT)
             + HistoryDealGetDouble(tk, DEAL_SWAP)
             + HistoryDealGetDouble(tk, DEAL_COMMISSION)
             + HistoryDealGetDouble(tk, DEAL_FEE);
     }
   return sum;
  }

// floating P&L of our open positions
double OurOpenPnl()
  {
   double sum = 0.0;
   for(int i = 0; i < PositionsTotal(); i++)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(!IsOurMagic(PositionGetInteger(POSITION_MAGIC)))
         continue;
      sum += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return sum;
  }

double OurEquity()
  {
   return gStartBal + OurClosedPnl(gEaStart) + OurOpenPnl();
  }

void RiskGuards()
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   double ourEq = OurEquity();
   if(dt.day_of_year != gDay)
     {
      gDay      = dt.day_of_year;
      gDayStart = (datetime)((long)TimeCurrent() - ((long)TimeCurrent() % 86400));
      gDayBal   = DayStartBalance();   // correct even if the EA starts mid-day
      gDayHalt  = false;
     }
   if(InpDailyLossPct > 0 && !gDayHalt && gDayBal > 0)
     {
      double dayPnl = OurClosedPnl(gDayStart) + OurOpenPnl();
      if(dayPnl <= -gDayBal * InpDailyLossPct / 100.0)
        {
         gDayHalt = true;
         gPend.on = false;
         gStatus  = "Daily loss limit hit";
         Print("SMC: daily loss limit hit");
        }
     }
   if(ourEq > gPeakEq)
     {
      gPeakEq = ourEq;
      GlobalVariableSet(PeakKey(), gPeakEq);
     }
   if(InpMaxDDPct > 0 && !gHalted && gPeakEq > 0 && (gPeakEq - ourEq) / gPeakEq * 100.0 >= InpMaxDDPct)
     {
      gHalted = true;
      GlobalVariableSet(HaltKey(), 1);
      gStatus = "Max drawdown halt";
      Print("SMC: max drawdown halt");
     }

   static datetime lastTry = 0;
   bool mustClose = gHalted || (gDayHalt && InpCloseOnDailyLoss) || FridayLate();
   if(mustClose && TimeCurrent() != lastTry &&
      (CountByMagic(InpMagic) > 0 || CountByMagic(InpTLMagic) > 0 || CountByMagic(InpSciMagic) > 0))
     {
      lastTry = TimeCurrent();
      CloseEverything(gHalted ? "max drawdown" : (gDayHalt ? "daily loss limit" : "Friday close"));
     }
  }

void UpdateFilters()
  {
   gTrend = 0;
   if(hFast != INVALID_HANDLE && hSlow != INVALID_HANDLE)
     {
      double f[], s[];
      double hc = iClose(_Symbol, InpTrendTF, 1);
      if(CopyBuffer(hFast, 0, 1, 1, f) == 1 && CopyBuffer(hSlow, 0, 1, 1, s) == 1)
        {
         if(f[0] > s[0] && (!InpTrendNeedPrice || hc > f[0]))
            gTrend = 1;
         else if(f[0] < s[0] && (!InpTrendNeedPrice || hc < f[0]))
            gTrend = -1;
        }
     }
   gNewsBlock = CheckNews();
  }

//+------------------------------------------------------------------+
//| Dashboard panel                                                  |
//+------------------------------------------------------------------+
void PanelBG(int rows)
  {
   string nm = PFX_P + "BG";
   if(ObjectFind(0, nm) < 0)
      ObjectCreate(0, nm, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 8);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 34);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, 400);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, rows * 18 + 14);
   ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, C'16,16,22');
   ObjectSetInteger(0, nm, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, C'70,70,85');
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
  }

void PanelLine(int row, const string txt, color clr)
  {
   string nm = PFX_P + "L" + IntegerToString(row);
   if(ObjectFind(0, nm) < 0)
     {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, InpFontSize + 1);
     }
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 18);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 41 + row * 18);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
  }

string SciStatus(const string nm, const SCI_Setup &s)
  {
   return StringFormat("%s FVG%s SWP%s iFVG%s CISD%s", nm,
                       s.htf ? "+" : "-", s.sweep ? "+" : "-",
                       s.ifvg ? "+" : "-", s.cisd ? "+" : "-");
  }

void UpdatePanel()
  {
   if(!CanDraw() || !InpShowPanel)
      return;

   int rows = 17;
   PanelBG(rows);

   string bias = "NEUTRAL";
   color  bc   = clrSilver;
   if(g_trend > 0)
     {
      bias = "BULLISH";
      bc   = InpColWin;
     }
   if(g_trend < 0)
     {
      bias = "BEARISH";
      bc   = InpColLoss;
     }

   string openTxt = "Open trade : none";
   color  oc      = clrSilver;
   for(int k = 0; k < g_tvCnt; k++)
     {
      if(g_tv[k].closed)
         continue;
      double pl = 0.0;
      if(PositionSelectByTicket(g_tv[k].ticket))
         pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      openTxt = StringFormat("Open trade : %s %.2f  %+.2f", g_tv[k].isBuy ? "BUY" : "SELL",
                             g_tv[k].lots, pl);
      oc = (pl >= 0.0) ? InpColWin : InpColLoss;
      break;
     }

   int    done = g_wins + g_losses;
   double wr   = (done > 0) ? (100.0 * g_wins / done) : 0.0;

   string sig = "Signal     : waiting for OB retest";
   color  sc  = clrSilver;
   if(!UseOB())
      sig = "Signal     : OB strategy off";
   if(UseOB() && g_sigDir > 0)
     {
      sig = "Signal     : BUY setup (demand OB retest)";
      sc  = InpColWin;
     }
   if(UseOB() && g_sigDir < 0)
     {
      sig = "Signal     : SELL setup (supply OB retest)";
      sc  = InpColLoss;
     }

   color tlc = clrSilver;
   if(g_tlUp.valid && g_tlUp.broken)
      tlc = InpColCHOCH;
   else if(g_tlDn.valid && g_tlDn.broken)
      tlc = InpColCHOCH;
   else if(g_tlUp.valid && !g_tlDn.valid)
      tlc = InpColTLUp;
   else if(g_tlDn.valid && !g_tlUp.valid)
      tlc = InpColTLDn;

   bool   sciOn = UseSCI();
   color  cs = (g_sciSell.stages >= 4) ? InpColLoss : clrSilver;
   color  cb = (g_sciBuy.stages  >= 4) ? InpColWin  : clrSilver;

   string strat = string(UseOB() ? "OB " : "") + string(UseTL() ? "TL " : "") + string(UseSCI() ? "SCI" : "");
   PanelLine(0, "SMC  " + _Symbol + " " + EnumToString(_Period) + "  [" + strat + "]", clrWhite);
   PanelLine(1, "Bias       : " + bias, bc);
   PanelLine(2, "Last break : " + g_lastEvent, clrSilver);
   PanelLine(3, StringFormat("Active OBs  : %d demand / %d supply", g_nDemand, g_nSupply), clrSilver);
   PanelLine(4, sig, sc);
   PanelLine(5, sciOn ? SciStatus("4-step SELL:", g_sciSell) : "4-step SELL: off", cs);
   PanelLine(6, sciOn ? SciStatus("4-step BUY :", g_sciBuy)  : "4-step BUY : off", cb);
   PanelLine(7, openTxt, oc);
   PanelLine(8, StringFormat("Results     : %dW / %dL  (%.0f%%)  net %+.2f", g_wins, g_losses, wr, g_net),
             (g_net >= 0.0) ? InpColWin : InpColLoss);
   PanelLine(9, StringFormat("Auto trade  : %s   spread %d", InpAutoTrade ? "ON" : "OFF",
                             (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)), clrSilver);
   PanelLine(10, "Trendlines : " + TLStatus(), tlc);

   string sup  = !UseTL() ? "off" : (gSup.ok ? "OK x" + (string)gSup.touches : "none");
   string res  = !UseTL() ? "off" : (gRes.ok ? "OK x" + (string)gRes.touches : "none");
   string htf  = !(InpUseTrend || InpOBUseTrend) ? "off" : (gTrend > 0 ? "BULL" : (gTrend < 0 ? "BEAR" : "flat"));
   string pend = gPend.on ? (gPend.dir < 0 ? "SELL " : "BUY ") + (string)gPend.bars + "/" + (string)InpRetestMaxBars : "none";
   string grd  = gHalted ? "DRAWDOWN HALT" : (gDayHalt ? "DAILY LOSS HALT" : (gNewsBlock ? "NEWS" : (FridayLate() ? "FRIDAY" : "ok")));
   PanelLine(11, "TL support : " + sup, InpSupportColor);
   PanelLine(12, "TL resist  : " + res, InpResistColor);
   PanelLine(13, "TL retest  : " + pend, clrSilver);
   PanelLine(14, "HTF trend  : " + htf, clrSilver);
   PanelLine(15, "Guards     : " + grd, (gHalted || gDayHalt) ? InpColLoss : clrSilver);
   PanelLine(16, "TL status  : " + (UseTL() ? gStatus : "off"), clrGold);
  }

//+------------------------------------------------------------------+
//| Order execution (OB + SCI)                                       |
//+------------------------------------------------------------------+
// OB + SCI entries today (TL manages its own scaling)
int TradesToday()
  {
   datetime dayStart = iTime(_Symbol, PERIOD_D1, 0);
   if(!HistorySelect(dayStart, TimeCurrent() + 60))
      return 0;
   int cnt = 0;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      long mg = HistoryDealGetInteger(tk, DEAL_MAGIC);
      if(mg != InpMagic && mg != InpSciMagic)
         continue;
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol)
         continue;
      if(HistoryDealGetInteger(tk, DEAL_ENTRY) == DEAL_ENTRY_IN)
         cnt++;
     }
   return cnt;
  }

double CalcLots(double riskDist)
  {
   double minL = VolMin();
   double maxL = VolMax();
   double step = VolStep();
   double lots = 0.0;

   if(InpFixedLot > 0.0)
      lots = InpFixedLot;
   else
     {
      double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tickVal <= 0.0 || tickSize <= 0.0)
         return 0.0;
      double lossPerLot = riskDist / tickSize * tickVal;
      if(lossPerLot <= 0.0)
         return 0.0;
      lots = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPercent / 100.0 / lossPerLot;
      if(lots < minL)
        {
         Print("SMC: skipped trade, risk % is too small for the minimum lot size");
         return 0.0;
        }
     }

   if(step > 0.0)
      lots = MathFloor(lots / step + 1e-9) * step;
   lots = MathMax(minL, MathMin(maxL, lots));
   return NormalizeDouble(lots, 8);
  }

//--- shared pre-trade gates for OB and SCI
bool TradeAllowed(long magic)
  {
   if(!InpAutoTrade)
      return false;
   if(!InSession())
      return false;
   string why = "";
   if(!EntryWindowOK(why))
     {
      Print("SMC: skipped trade, ", why);
      return false;
     }
   if(OtherEngineBlocks(magic))
      return false;
   if((InpOnePosition || IsNetting()) && CountByMagic(magic) > 0)
      return false;
   if(InpMaxTradesDay > 0 && TradesToday() >= InpMaxTradesDay)
      return false;
   return true;
  }

//--- shared execution: dir +1 buy / -1 sell, tp <= 0 means "use rr"
bool ExecuteTrade(int dir, double sl, double tp, const string cmt,
                  long magic, double rr, double maxSLATR)
  {
   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double entry = (dir > 0) ? ask : bid;

   if(dir > 0 && sl >= entry)
      return false;
   if(dir < 0 && sl <= entry)
      return false;

   double risk = MathAbs(entry - sl);
   if(risk <= 0.0 || risk > g_atr * maxSLATR)
     {
      Print("SMC: skipped trade, stop distance outside allowed range");
      return false;
     }
   double stopsLvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(risk <= stopsLvl)
     {
      Print("SMC: skipped trade, stop distance below broker minimum");
      return false;
     }

   if(tp <= 0.0)
      tp = (dir > 0) ? (entry + risk * rr) : (entry - risk * rr);
   if(dir > 0 && tp <= entry)
      return false;
   if(dir < 0 && tp >= entry)
      return false;
   if(MathAbs(tp - entry) <= stopsLvl)
      return false;

   sl = NormalizeDouble(sl, _Digits);
   tp = NormalizeDouble(tp, _Digits);

   double lots = CalcLots(risk);
   if(lots <= 0.0)
      return false;

   if(!MarginOK(dir, lots, entry))
     {
      Print("SMC: skipped trade, not enough free margin");
      return false;
     }

   g_trade.SetExpertMagicNumber((ulong)magic);
   bool ok = false;
   if(dir > 0)
      ok = g_trade.Buy(lots, _Symbol, 0.0, sl, tp, cmt);
   else
      ok = g_trade.Sell(lots, _Symbol, 0.0, sl, tp, cmt);

   if(!ok)
     {
      Print("SMC: order failed. Retcode ", g_trade.ResultRetcode(), " ", g_trade.ResultRetcodeDescription());
      return false;
     }
   SyncTrades();
   return true;
  }

//--- OB entry: pending limit order at the zone, no market chasing
bool ExecutePendingOB(int dir, const SMC_OB &z)
  {
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double entry = (z.top + z.bot) / 2.0;
   double buf = g_atr * InpSLBufferATR;
   double sl  = (dir > 0) ? (z.bot - buf) : (z.top + buf);
   double mkt = (dir > 0) ? ask : bid;

   if(dir > 0 && entry >= ask)
     {
      Print("SMC: skipped OB order, price already beyond the zone");
      return false;
     }
   if(dir < 0 && entry <= bid)
     {
      Print("SMC: skipped OB order, price already beyond the zone");
      return false;
     }

   double risk = MathAbs(entry - sl);
   double stopsLvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(risk <= 0.0 || risk > g_atr * InpMaxSLATR)
     {
      Print("SMC: skipped OB order, stop distance outside allowed range");
      return false;
     }
   if(risk <= stopsLvl || MathAbs(entry - mkt) < stopsLvl)
     {
      Print("SMC: skipped OB order, stop distance below broker minimum");
      return false;
     }

   double tp = (dir > 0) ? entry + risk * InpRR : entry - risk * InpRR;
   if(dir > 0 && tp <= entry) return false;
   if(dir < 0 && tp >= entry) return false;
   if(MathAbs(tp - entry) <= stopsLvl) return false;

   entry = NormalizeDouble(entry, _Digits);
   sl    = NormalizeDouble(sl, _Digits);
   tp    = NormalizeDouble(tp, _Digits);

   double lots = CalcLots(risk);
   if(lots <= 0.0) return false;
   if(!MarginOK(dir, lots, entry))
     {
      Print("SMC: skipped OB order, not enough free margin");
      return false;
     }

   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   bool ok = (dir > 0) ? g_trade.BuyLimit(lots, entry, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "SMC OB buy limit")
                       : g_trade.SellLimit(lots, entry, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "SMC OB sell limit");
   if(!ok)
     {
      Print("SMC: pending order failed. Retcode ", g_trade.ResultRetcode(), " ", g_trade.ResultRetcodeDescription());
      return false;
     }
   RemovePending(InpMagic, g_trade.ResultOrder());
   return true;
  }

void EvaluateSignal()
  {
   if(!UseOB())
      return;
   if(g_sigDir == 0 || g_sigOB < 0)
      return;

   if(CanDraw())
     {
      string nm = PFX_T + "SIG_" + IntegerToString((long)g_sigTime);
      ObjText(nm, g_sigTime, g_sigPrice,
              (g_sigDir > 0) ? "BUY LIMIT" : "SELL LIMIT",
              (g_sigDir > 0) ? InpColWin : InpColLoss, InpFontSize,
              (g_sigDir > 0) ? ANCHOR_UPPER : ANCHOR_LOWER);
     }

   if(!TradeAllowed(InpMagic))
      return;
   if(InpOBUseTrend && gTrend != g_sigDir)
     {
      Print("SMC: skipped OB trade, against higher timeframe trend");
      return;
     }
   if(InpTLFilter && !TLConfirm(g_sigDir))
     {
      Print("SMC: skipped OB trade, no trend-line confluence (", TLStatus(), ")");
      return;
     }

   SMC_OB z = g_ob[g_sigOB];
   ExecutePendingOB(g_sigDir, z);
  }

//--- SCI entry. sdir: +1 = sell setup, -1 = buy setup
void EvaluateSciDir(const int sdir, const SCI_Setup &s, datetime &lastSwing)
  {
   if(!s.trigger || s.tSwing == lastSwing)
      return;

   int tdir = (sdir > 0) ? -1 : 1;                 // trade direction: +1 buy, -1 sell
   if(InpSciNeedBias && g_trend != tdir)
      return;

   if(CanDraw())
     {
      string nm = PFX_T + "SCI_" + IntegerToString((long)g_tLast) + (sdir > 0 ? "S" : "B");
      ObjText(nm, g_tLast - PeriodSeconds(), s.entry, (sdir > 0) ? "CISD SELL" : "CISD BUY",
              (sdir > 0) ? InpColLoss : InpColWin, InpFontSize,
              (sdir > 0) ? ANCHOR_LOWER : ANCHOR_UPPER);
     }

   if(!TradeAllowed(InpSciMagic))
      return;

   double entry = (tdir > 0) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double tp    = SciTp(sdir, entry, s.sl, s.liq);
   if(ExecuteTrade(tdir, s.sl, tp, (tdir > 0) ? "SCI buy" : "SCI sell",
                   InpSciMagic, InpSciRR, InpSciMaxSLATR))
      lastSwing = s.tSwing;
  }

void EvaluateSci()
  {
   if(!UseSCI())
      return;
   EvaluateSciDir(+1, g_sciSell, g_sciLastSell);
   EvaluateSciDir(-1, g_sciBuy,  g_sciLastBuy);
  }

//--- OB/SCI position management: partial, breakeven, ATR trail
bool MgmtIsDone(ulong tk)
  {
   int n = ArraySize(gMgmtDone);
   for(int i = 0; i < n; i++)
      if(gMgmtDone[i] == tk)
         return true;
   return false;
  }

void MgmtMarkDone(ulong tk)
  {
   int n = ArraySize(gMgmtDone);
   for(int i = 0; i < n; i++)
      if(gMgmtDone[i] == tk)
         return;
   ArrayResize(gMgmtDone, n + 1);
   gMgmtDone[n] = tk;
  }

bool MgmtModifySL(ulong tk, double newSL, double tp, bool isBuy)
  {
   double px   = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minD = MinStopDist();
   double frz  = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   newSL = NormalizeDouble(newSL, _Digits);
   if(isBuy && newSL > px - minD)
      return false;
   if(!isBuy && newSL < px + minD)
      return false;
   if(frz > 0 && MathAbs(newSL - px) < frz)
      return false;
   if(!g_trade.PositionModify(tk, newSL, tp))
     {
      Print("SMC: modify failed, retcode ", g_trade.ResultRetcode());
      return false;
     }
   return true;
  }

void ManageOBSCI()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      long mg = PositionGetInteger(POSITION_MAGIC);
      if(mg != InpMagic && mg != InpSciMagic)
         continue;
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double op  = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl  = PositionGetDouble(POSITION_SL);
      double tp  = PositionGetDouble(POSITION_TP);
      if(sl <= 0.0)
         continue;

      string key = GVKey("osl_" + (string)tk);
      if(!GlobalVariableCheck(key))
         GlobalVariableSet(key, sl);
      double risk = MathAbs(op - GlobalVariableGet(key));
      if(risk <= 0.0)
         continue;

      double px = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double R  = (isBuy ? (px - op) : (op - px)) / risk;

      if(InpMgmtPartial && !MgmtIsDone(tk) && R >= InpMgmtPartialAtR)
        {
         double vol  = PositionGetDouble(POSITION_VOLUME);
         double step = VolStep();
         double cv   = MathFloor(vol * InpMgmtPartialPct / 100.0 / step + 1e-9) * step;
         if(cv < VolMin() || vol - cv < VolMin())
            MgmtMarkDone(tk);
         else if(g_trade.PositionClosePartial(tk, NormalizeDouble(cv, 8)))
            MgmtMarkDone(tk);
        }

      if(InpMgmtBeAtR > 0.0 && R >= InpMgmtBeAtR)
        {
         if(isBuy && op > sl && MgmtModifySL(tk, op, tp, true))
            sl = op;
         if(!isBuy && op < sl && MgmtModifySL(tk, op, tp, false))
            sl = op;
        }

      if(InpMgmtTrail && R >= InpMgmtTrailStartR && g_atr > 0.0)
        {
         double cand = isBuy ? px - InpMgmtTrailATR * g_atr : px + InpMgmtTrailATR * g_atr;
         if(isBuy && cand > sl && MgmtModifySL(tk, cand, tp, true))
            sl = cand;
         if(!isBuy && cand < sl && MgmtModifySL(tk, cand, tp, false))
            sl = cand;
        }
     }
  }

//+------------------------------------------------------------------+
//| Expert events                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpSwingStrength < 1 || InpLookbackBars < 100 || InpTLSwingStrength < 1 ||
      InpTLLookbackBars < 40 || InpMinTouches < 2 ||
      InpSciSwing < 1 || InpSciScanBars < 20 || InpSciHtfBars < 10)
     {
      Print("SMC: invalid parameters (check swing strengths, lookbacks, min touches, SCI scan/HTF bars)");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpMagic == InpTLMagic || InpMagic == InpSciMagic || InpTLMagic == InpSciMagic)
     {
      Print("SMC: the three magic numbers must all differ");
      return INIT_PARAMETERS_INCORRECT;
     }

   // always created: an open trend line trade is managed even if that strategy is switched off
   hATR = iATR(_Symbol, _Period, InpATRPeriod);
   if(hATR == INVALID_HANDLE)
      return INIT_FAILED;
   if((UseTL() && InpUseTrend) || (UseOB() && InpOBUseTrend))
     {
      hFast = iMA(_Symbol, InpTrendTF, InpTrendFast, 0, MODE_EMA, PRICE_CLOSE);
      hSlow = iMA(_Symbol, InpTrendTF, InpTrendSlow, 0, MODE_EMA, PRICE_CLOSE);
      if(hFast == INVALID_HANDLE || hSlow == INVALID_HANDLE)
         return INIT_FAILED;
     }

   g_tlUp.valid = false;
   g_tlDn.valid = false;
   gPend.on = false;
   gPend.bars = 0;
   gPend.dir = 0;
   gSup.ok = false;
   gRes.ok = false;
   ZeroMemory(g_sciSell);
   ZeroMemory(g_sciBuy);

   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   g_trade.SetDeviationInPoints((ulong)InpSlippage);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetExpertMagicNumber((ulong)InpTLMagic);
   trade.SetDeviationInPoints((ulong)InpSlippage);
   trade.SetTypeFillingBySymbol(_Symbol);

   if(InpResetHalt)
     {
      GlobalVariableDel(HaltKey());
      GlobalVariableDel(PeakKey());
     }
   gHalted = GlobalVariableCheck(HaltKey());
   if(GlobalVariableCheck(GVKey("eqstart")) && GlobalVariableCheck(GVKey("eqbal")))
     {
      gEaStart  = (datetime)GlobalVariableGet(GVKey("eqstart"));
      gStartBal = GlobalVariableGet(GVKey("eqbal"));
     }
   else
     {
      gEaStart  = TimeCurrent();
      gStartBal = AccountInfoDouble(ACCOUNT_BALANCE);
      GlobalVariableSet(GVKey("eqstart"), (double)gEaStart);
      GlobalVariableSet(GVKey("eqbal"), gStartBal);
     }
   gPeakEq = GlobalVariableCheck(PeakKey()) ? GlobalVariableGet(PeakKey()) : OurEquity();
   RestoreState();

   if(InpApplyTheme && CanDraw())
      ApplyTheme();

   RecalcStats();
   SyncTrades();
   UpdateTradeVisuals();

   UpdateFilters();
   if(Analyze())
     {
      if(UseSCI())
         SciAnalyzeAll();
      DrawAnalysis();
     }
   g_lastBar = iTime(_Symbol, _Period, 0);   // trade only from the next new bar
   UpdatePanel();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(hATR  != INVALID_HANDLE)
      IndicatorRelease(hATR);
   if(hFast != INVALID_HANDLE)
      IndicatorRelease(hFast);
   if(hSlow != INVALID_HANDLE)
      IndicatorRelease(hSlow);
   ObjectsDeleteAll(0, PFX_A);
   ObjectsDeleteAll(0, PFX_P);
   if(reason != REASON_CHARTCHANGE && reason != REASON_PARAMETERS && reason != REASON_RECOMPILE)
      ObjectsDeleteAll(0, PFX);
   if(reason == REASON_REMOVE)
     {
      RemovePending(InpMagic);
      RemovePending(InpTLMagic);
      RemovePending(InpSciMagic);
      if(!InpKeepTradeVisuals)
         ObjectsDeleteAll(0, PFX_T);
     }
   ChartRedraw();
  }

void OnTick()
  {
   RiskGuards();
   SyncTrades();
   ManageOBSCI();
   ManagePending();
   UpdateTradeVisuals();

   datetime bar = iTime(_Symbol, _Period, 0);
   if(bar != 0 && bar != g_lastBar)
     {
      g_lastBar = bar;
      UpdateFilters();
      bool analysed = Analyze();
      if(analysed)
        {
         if(UseSCI())
            SciAnalyzeAll();
         DrawAnalysis();
         if(UseOB())
            EvaluateSignal();
         if(UseSCI())
            EvaluateSci();
        }
      if(UseTL() || gDir != 0)
         TLOnNewBar();
     }

   if(gDir != 0)
     {
      TryPartial();
      TryAdd();
     }

   static datetime lastPanel = 0;
   datetime now = TimeCurrent();
   if(now != lastPanel)
     {
      lastPanel = now;
      UpdatePanel();
     }
  }
//+------------------------------------------------------------------+
