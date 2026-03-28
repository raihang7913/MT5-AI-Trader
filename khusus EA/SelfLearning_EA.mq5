//+------------------------------------------------------------------+
//|                                            SelfLearning_EA.mq5   |
//|                          Copyright 2026, Wall Street Quant Team  |
//|                    Adaptive Self-Learning Expert Advisor v3.2     |
//+------------------------------------------------------------------+
#property copyright "Wall Street Quant Team"
#property link      "https://www.mql5.com"
#property version   "3.20"
#property strict
#property description "Self-Learning EA with SMC/ICT, Technical Analysis, Price Action & Adaptive Weights"

//=== ENUMS ============================================================
enum ENUM_EA_MODE    { MODE_STUDY=0, MODE_LIVE=1 };
enum ENUM_REGIME     { REGIME_TRENDING=0, REGIME_RANGING=1, REGIME_VOLATILE=2 };
enum ENUM_SMC_STRUCT { STRUCT_BULLISH=1, STRUCT_BEARISH=-1, STRUCT_NONE=0 };
enum ENUM_LIVE_LEARN { LEARN_FULL=0, LEARN_CONSERVATIVE=1, LEARN_FREEZE=2 };

//=== INPUTS ===========================================================
input group "=== EA MODE ==="
input ENUM_EA_MODE InpMode           = MODE_LIVE;    // EA Mode (Study/Live)
input ENUM_LIVE_LEARN InpLiveLearning = LEARN_CONSERVATIVE; // Live: Learning mode
input int          InpStudyBars      = 500;          // Study: Bars to analyze
input int          InpLookAhead      = 10;           // Study: Bars lookahead for validation

input group "=== RISK MANAGEMENT ==="
input double InpRiskPercent          = 1.0;          // Risk % per trade
input double InpMaxDDPercent         = 15.0;         // Max Drawdown % (auto-stop)
input int    InpMaxPositions         = 1;            // Max simultaneous positions
input int    InpMaxSpread            = 350;          // Max spread (points) - XAUUSD micro ~200-300
input double InpMinLot               = 0.01;         // Minimum lot size
input double InpMaxLot               = 1.0;          // Maximum lot size

input group "=== TRADE MANAGEMENT ==="
input double InpTP1_Ratio            = 2.0;          // TP1 Risk:Reward ratio
input double InpTP2_Ratio            = 3.5;          // TP2 Risk:Reward ratio (runner)
input double InpPartialClose         = 50.0;         // % to close at TP1 (lock profit)
input int    InpBEP_Trigger          = 150;          // Breakeven trigger (pts)
input int    InpBEP_Offset           = 10;           // Breakeven lock offset (pts)
input int    InpTrailingStop         = 200;          // Trailing stop distance (pts)
input int    InpTrailingStep         = 30;           // Trailing step (pts)
input int    InpMaxTradesPerDay      = 5;            // Max trades per day
input int    InpMinHoldMinutes       = 3;            // Min hold time (minutes)

input group "=== SIGNAL SETTINGS ==="
input int    InpMinScore             = 15;           // Min composite score to trade (0-100)
input int    InpMinConfluence        = 3;            // Min sub-systems agreeing (plan: 3+)
input double InpLearningRate         = 0.12;         // Weight learning rate (faster adaptation)
input int    InpLearningWindow       = 50;           // Rolling window for learning (trades)

input group "=== TIME FILTER ==="
input int    InpStartHour            = 2;            // Trading start hour (server)
input int    InpEndHour              = 21;           // Trading end hour (server)
input bool   InpAvoidFriday          = true;         // Avoid Friday after 18:00
input bool   InpAvoidNews            = true;         // Avoid trading around high-impact news hours
input int    InpNewsHour1            = 15;           // News hour 1 (US session open, server time)
input int    InpNewsHour2            = 17;           // News hour 2 (US data releases, server time)
input int    InpNewsPadMinutes       = 15;           // Minutes to avoid before/after news hour

input group "=== MAGIC ==="
input long   InpMagicNumber          = 202601;       // Magic Number

//=== STRUCTURES =======================================================
struct StrategyScore {
   double smc;        // Smart Money Concepts score
   double indicator;  // Technical indicators score
   double pattern;    // Price action patterns score
   double mtf;        // Multi-timeframe score
   double volume;     // Volume analysis score
};

struct StrategyWeight {
   double w_smc;
   double w_indicator;
   double w_pattern;
   double w_mtf;
   double w_volume;
};

struct TradeRecord {
   datetime time;
   int      type;     // 0=buy,1=sell
   double   profit;
   double   score_smc;
   double   score_ind;
   double   score_pat;
   double   score_mtf;
   double   score_vol;
   int      regime;
};

// === v2.4: BAR-LEVEL SCORE BUFFER FOR CONTINUOUS LEARNING ===
struct BarScoreRecord {
   double smc;
   double ind;
   double pat;
   double mtf;
   double vol;
   double close_price;
   int    regime;
   bool   valid;
};

struct MarketStructure {
   ENUM_SMC_STRUCT h4_trend;
   ENUM_SMC_STRUCT h1_trend;
   ENUM_SMC_STRUCT m15_trend;
   bool    bos_bullish;
   bool    bos_bearish;
   bool    choch_bullish;
   bool    choch_bearish;
   double  ob_bull_top;
   double  ob_bull_bot;
   double  ob_bear_top;
   double  ob_bear_bot;
   bool    fvg_bullish;
   bool    fvg_bearish;
   double  fvg_top;
   double  fvg_bot;
   bool    liquidity_swept_high;
   bool    liquidity_swept_low;
};

struct RegimeData {
   ENUM_REGIME current;
   double      adx_val;
   double      atr_val;
   double      bb_width;
};

//=== GLOBALS ==========================================================
StrategyWeight g_regimeWeights[3]; // Trending, Ranging, Volatile sets
StrategyScore  g_scores;
MarketStructure g_structure;
RegimeData     g_regime;
TradeRecord    g_history[];
int            g_historyCount = 0;
double         g_peakEquity;
double         g_startEquity;
bool           g_ddProtection = false;
int            g_losingStreak = 0;
int            g_maxLosingStreak = 0;
int            g_dailyTrades = 0;
int            g_dailyLosses = 0;
datetime       g_lastTradeDay = 0;
bool           g_isTester;
int            g_studyBar = 0;
bool           g_studyDone = false;
datetime       g_lastBarTime = 0;
string         g_symbol;
int            g_digits;
double         g_point;
double         g_tickSize;

// Indicator handles
int h_ema8, h_ema21, h_ema50, h_ema200;
int h_rsi, h_macd, h_bb, h_atr, h_adx;
int h_ema8_h1, h_ema21_h1, h_ema50_h1;
int h_ema8_h4, h_ema50_h4;
int h_atr_h1, h_adx_h1;
int h_rsi_m15;

// Win/loss counters per strategy per regime
double g_wins_smc[3], g_total_smc[3];
double g_wins_ind[3], g_total_ind[3];
double g_wins_pat[3], g_total_pat[3];
double g_wins_mtf[3], g_total_mtf[3];
double g_wins_vol[3], g_total_vol[3];

// Study mode arrays
double g_study_scores_smc[];
double g_study_scores_ind[];
double g_study_scores_pat[];
double g_study_scores_mtf[];
double g_study_scores_vol[];
int    g_study_directions[];
int    g_study_regimes[];

// === MAHORAGA ADAPTATION ===
double g_adaptMinScore;      // Dynamic minimum score
double g_adaptTPRatio;       // Dynamic TP ratio
int    g_adaptMinConfluence; // Dynamic confluence requirement
double g_recentWinRate;      // Rolling win rate (last N trades)
int    g_adaptPhase = 0;     // 0=normal, 1=cautious, 2=defensive, 3=aggressive

// === PERSISTENT CROSS-BACKTEST LEARNING ===
int    g_generation = 0;              // Generation counter (increments each backtest)
double g_profitSum_smc[3], g_profitCount_smc[3];  // Profit-weighted tracking
double g_profitSum_ind[3], g_profitCount_ind[3];
double g_profitSum_pat[3], g_profitCount_pat[3];
double g_profitSum_mtf[3], g_profitCount_mtf[3];
double g_profitSum_vol[3], g_profitCount_vol[3];
double g_avgProfit = 0;               // Average profit per trade

// === DIRECTIONAL ACCURACY TRACKING (Bug #4 fix) ===
// Tracks whether each strategy's signal DIRECTION was correct, not just trade outcome
double g_dirCorrect_smc[3], g_dirTotal_smc[3];
double g_dirCorrect_ind[3], g_dirTotal_ind[3];
double g_dirCorrect_pat[3], g_dirTotal_pat[3];
double g_dirCorrect_mtf[3], g_dirTotal_mtf[3];
double g_dirCorrect_vol[3], g_dirTotal_vol[3];

// === BEST-GENERATION PROTECTION (v2.3) ===
StrategyWeight g_bestWeights[3];     // Best performing weights ever
StrategyWeight g_startWeights[3];    // Weights at start of this generation
double g_bestGenWinRate = 0;          // Win rate of best generation
int    g_bestGeneration = 0;          // Which generation was best
double g_genWins = 0;                 // Wins in current generation only
double g_genTotal = 0;                // Total trades in current generation only
double g_genProfit = 0;               // Total profit in current generation only

// === PARTIAL CLOSE TRACKING ===
ulong g_partialClosed[];
int   g_partialClosedCnt = 0;

// === v2.4: CONTINUOUS LEARNING BUFFER ===
#define BAR_BUFFER_SIZE 30
BarScoreRecord g_barBuffer[BAR_BUFFER_SIZE];
int g_barBufferIdx = 0;
int g_barBufferCount = 0;  // Total bars recorded
int g_contLearnEvals = 0;  // How many continuous learning evaluations done

// === v3.0: LEARNED TRADING PARAMETERS (per regime, persisted cross-gen) ===
// These directly change WHICH trades are taken — the real lever for PF improvement
double g_learnedMinScore[3];   // Per-regime learned MinScore threshold
double g_learnedTPRatio[3];    // Per-regime learned TP:RR ratio

// v3.0: Time-of-day learning (6 blocks: 0-3h, 4-7h, 8-11h, 12-15h, 16-19h, 20-23h)
double g_timeWins[6];
double g_timeTotal[6];

// v3.0: Per-regime gen-level outcome tracking (for parameter learning in OnDeinit)
double g_regimeGenWins[3];
double g_regimeGenTotal[3];
double g_regimeGenWinProfit[3]; // Sum of profit from winning trades per regime
double g_regimeGenLossAbs[3];  // Sum of abs(loss) from losing trades per regime

// v3.0: Strategy inversion multipliers (1=normal, -1=inverted)
// If a strategy's directional accuracy is consistently < 40%, its signal is INVERTED
// A consistently wrong predictor is actually valuable — just negate it
int g_strategyMult[5]; // [0]=SMC, [1]=IND, [2]=PAT, [3]=MTF, [4]=VOL

//=== INITIALIZATION ===================================================
int OnInit()
{
   g_symbol   = _Symbol;
   g_digits   = (int)SymbolInfoInteger(g_symbol, SYMBOL_DIGITS);
   g_point    = SymbolInfoDouble(g_symbol, SYMBOL_POINT);
   g_tickSize = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);
   g_isTester = (bool)MQLInfoInteger(MQL_TESTER);
   g_peakEquity  = AccountInfoDouble(ACCOUNT_EQUITY);
   g_startEquity = g_peakEquity;

   // --- Create indicator handles (M5 default) ---
   ENUM_TIMEFRAMES tf = Period();
   h_ema8   = iMA(g_symbol, tf, 8,  0, MODE_EMA, PRICE_CLOSE);
   h_ema21  = iMA(g_symbol, tf, 21, 0, MODE_EMA, PRICE_CLOSE);
   h_ema50  = iMA(g_symbol, tf, 50, 0, MODE_EMA, PRICE_CLOSE);
   h_ema200 = iMA(g_symbol, tf, 200,0, MODE_EMA, PRICE_CLOSE);
   h_rsi    = iRSI(g_symbol, tf, 14, PRICE_CLOSE);
   h_macd   = iMACD(g_symbol, tf, 12, 26, 9, PRICE_CLOSE);
   h_bb     = iBands(g_symbol, tf, 20, 0, 2.0, PRICE_CLOSE);
   h_atr    = iATR(g_symbol, tf, 14);
   h_adx    = iADX(g_symbol, tf, 14);

   // H1 handles
   h_ema8_h1  = iMA(g_symbol, PERIOD_H1, 8,  0, MODE_EMA, PRICE_CLOSE);
   h_ema21_h1 = iMA(g_symbol, PERIOD_H1, 21, 0, MODE_EMA, PRICE_CLOSE);
   h_ema50_h1 = iMA(g_symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
   h_atr_h1   = iATR(g_symbol, PERIOD_H1, 14);
   h_adx_h1   = iADX(g_symbol, PERIOD_H1, 14);

   // H4 handles
   h_ema8_h4  = iMA(g_symbol, PERIOD_H4, 8,  0, MODE_EMA, PRICE_CLOSE);
   h_ema50_h4 = iMA(g_symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);

   // M15
   h_rsi_m15 = iRSI(g_symbol, PERIOD_M15, 14, PRICE_CLOSE);

   if(h_ema8==INVALID_HANDLE || h_rsi==INVALID_HANDLE || h_atr==INVALID_HANDLE) {
      Print("❌ Failed to create indicator handles!");
      return INIT_FAILED;
   }

   // --- Load weights ---
   LoadWeights();

   // --- Init history array ---
   ArrayResize(g_history, 0);
   g_historyCount = 0;
   LoadTradeHistory();

   // --- Init Mahoraga adaptive params ---
   g_adaptMinScore = MathMax(10, MathMin(40, InpMinScore)); 
   g_adaptTPRatio = InpTP1_Ratio; // Realistic for M5 - no forced 4:1 minimum
   g_adaptMinConfluence = InpMinConfluence;
   g_recentWinRate = 50.0;
   g_adaptPhase = 0;

   // --- Init gen-level tracking (v2.3) ---
   g_genWins = 0;
   g_genTotal = 0;
   g_genProfit = 0;

   // --- Init continuous learning buffer (v2.4) ---
   g_barBufferIdx = 0;
   g_barBufferCount = 0;
   g_contLearnEvals = 0;
   for(int i=0; i<BAR_BUFFER_SIZE; i++) g_barBuffer[i].valid = false;

   // --- Init v3.0 per-regime tracking ---
   ArrayInitialize(g_regimeGenWins, 0);
   ArrayInitialize(g_regimeGenTotal, 0);
   ArrayInitialize(g_regimeGenWinProfit, 0);
   ArrayInitialize(g_regimeGenLossAbs, 0);
   for(int s=0; s<5; s++) g_strategyMult[s] = 1;
   // Compute strategy inversion from loaded DA data
   ComputeStrategyInversion();

   // --- Init profit magnitude & directional tracking (only if first generation) ---
   // Note: These are loaded in LoadWeights(). Only reset if generation==1 (first run)
   if(g_generation <= 1) {
      ArrayInitialize(g_profitSum_smc, 0); ArrayInitialize(g_profitCount_smc, 0);
      ArrayInitialize(g_profitSum_ind, 0); ArrayInitialize(g_profitCount_ind, 0);
      ArrayInitialize(g_profitSum_pat, 0); ArrayInitialize(g_profitCount_pat, 0);
      ArrayInitialize(g_profitSum_mtf, 0); ArrayInitialize(g_profitCount_mtf, 0);
      ArrayInitialize(g_profitSum_vol, 0); ArrayInitialize(g_profitCount_vol, 0);
      ArrayInitialize(g_dirCorrect_smc, 0); ArrayInitialize(g_dirTotal_smc, 0);
      ArrayInitialize(g_dirCorrect_ind, 0); ArrayInitialize(g_dirTotal_ind, 0);
      ArrayInitialize(g_dirCorrect_pat, 0); ArrayInitialize(g_dirTotal_pat, 0);
      ArrayInitialize(g_dirCorrect_mtf, 0); ArrayInitialize(g_dirTotal_mtf, 0);
      ArrayInitialize(g_dirCorrect_vol, 0); ArrayInitialize(g_dirTotal_vol, 0);
   }

   if(!g_isTester) EventSetTimer(1);

   Print("🚀 SelfLearning EA v3.2 Started | Mode: ", EnumToString(InpMode),
         " | Symbol: ", g_symbol, " | Generation: ", g_generation,
         " | Learning: ", EnumToString(InpLiveLearning), " | Tester: ", g_isTester);
   int cr = (int)g_regime.current;
   Print("📊 Current Regime Weights: ", EnumToString(g_regime.current));
   PrintFormat("   SMC=%.3f | IND=%.3f | PAT=%.3f | MTF=%.3f | VOL=%.3f",
         g_regimeWeights[cr].w_smc, g_regimeWeights[cr].w_indicator,
         g_regimeWeights[cr].w_pattern, g_regimeWeights[cr].w_mtf, g_regimeWeights[cr].w_volume);
   PrintFormat("🎯 v3.0 Learned Params: MinScore=[%.0f/%.0f/%.0f] TP=[%.2f/%.2f/%.2f] Invert=[%d/%d/%d/%d/%d]",
         g_learnedMinScore[0], g_learnedMinScore[1], g_learnedMinScore[2],
         g_learnedTPRatio[0], g_learnedTPRatio[1], g_learnedTPRatio[2],
         g_strategyMult[0], g_strategyMult[1], g_strategyMult[2], g_strategyMult[3], g_strategyMult[4]);

   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   // === v2.3: META-LEARNING — Compare this gen vs best gen before saving ===
   if(g_isTester && g_genTotal > 0) {
      double thisGenWR = g_genWins / g_genTotal;
      double thisGenAvgP = g_genProfit / g_genTotal;
      
      PrintFormat("📈 Gen #%d Performance: WR=%.1f%% (%d/%d) AvgP=%.2f | Best Gen: #%d WR=%.1f%%",
         g_generation, thisGenWR*100, (int)g_genWins, (int)g_genTotal, thisGenAvgP,
         g_bestGeneration, g_bestGenWinRate*100);

      if(thisGenWR > g_bestGenWinRate || g_bestGenWinRate == 0) {
         // === THIS GEN IS BETTER — save as new best ===
         g_bestGenWinRate = thisGenWR;
         g_bestGeneration = g_generation;
         for(int r=0; r<3; r++) g_bestWeights[r] = g_regimeWeights[r];
         Print("🏆 New best generation! Weights saved as best.");
      } else if(thisGenWR < g_bestGenWinRate - 0.03) {
         // === THIS GEN IS SIGNIFICANTLY WORSE (>3% below best) ===
         // Blend current weights toward best weights (60% current, 40% best)
         // This prevents saving bad weights that will make next gen worse too
         double blendBest = 0.40;
         for(int r=0; r<3; r++) {
            g_regimeWeights[r].w_smc       = g_regimeWeights[r].w_smc       * (1-blendBest) + g_bestWeights[r].w_smc       * blendBest;
            g_regimeWeights[r].w_indicator = g_regimeWeights[r].w_indicator * (1-blendBest) + g_bestWeights[r].w_indicator * blendBest;
            g_regimeWeights[r].w_pattern   = g_regimeWeights[r].w_pattern   * (1-blendBest) + g_bestWeights[r].w_pattern   * blendBest;
            g_regimeWeights[r].w_mtf       = g_regimeWeights[r].w_mtf       * (1-blendBest) + g_bestWeights[r].w_mtf       * blendBest;
            g_regimeWeights[r].w_volume    = g_regimeWeights[r].w_volume    * (1-blendBest) + g_bestWeights[r].w_volume    * blendBest;
            // Re-normalize
            double ws = g_regimeWeights[r].w_smc + g_regimeWeights[r].w_indicator + g_regimeWeights[r].w_pattern
                      + g_regimeWeights[r].w_mtf + g_regimeWeights[r].w_volume;
            if(ws > 0) {
               g_regimeWeights[r].w_smc       /= ws;
               g_regimeWeights[r].w_indicator /= ws;
               g_regimeWeights[r].w_pattern   /= ws;
               g_regimeWeights[r].w_mtf       /= ws;
               g_regimeWeights[r].w_volume    /= ws;
            }
         }
         PrintFormat("⚠️ Gen #%d worse than best (%.1f%% vs %.1f%%). Blended 40%% toward best weights.",
            g_generation, thisGenWR*100, g_bestGenWinRate*100);
      } else {
         Print("↔️ Gen #", g_generation, " similar to best. Keeping learned weights.");
      }

      // === v3.0: PER-REGIME PARAMETER LEARNING ===
      // This is THE key mechanism that makes the EA actually learn.
      // Weight changes barely affect trade decisions (weighted average stays above threshold).
      // But changing MinScore and TP directly changes WHICH trades are taken and their P/L.
      
      // v3.3 FIX: Balance quality vs quantity
      // Problem: EA becomes too conservative (MinScore→50), only 7 trades in 2 years
      // Solution: Track trade frequency and lower threshold if too inactive
      
      for(int r=0; r<3; r++) {
         if(g_regimeGenTotal[r] < 3) continue;  // Lower threshold from 5 to 3
         double regimeWR = g_regimeGenWins[r] / g_regimeGenTotal[r];
         
         // --- LEARN MINSCORE PER REGIME ---
         // v3.3: TWO-WAY learning with activity consideration
         if(regimeWR < 0.35) {
            // Very bad WR → raise aggressively
            g_learnedMinScore[r] += 4.0;
            PrintFormat("📈 Regime %d: WR=%.0f%% VERY BAD → MinScore +4 to %.0f", r, regimeWR*100, g_learnedMinScore[r]);
         } else if(regimeWR < 0.42) {
            // Bad WR → raise moderately
            g_learnedMinScore[r] += 2.0;
            PrintFormat("📈 Regime %d: WR=%.0f%% BAD → MinScore +2 to %.0f", r, regimeWR*100, g_learnedMinScore[r]);
         } else if(regimeWR > 0.52 && g_learnedMinScore[r] > InpMinScore) {
            // Good WR → lower threshold to accept more trades
            g_learnedMinScore[r] -= 2.5;
            PrintFormat("📉 Regime %d: WR=%.0f%% GOOD → MinScore -2.5 to %.0f", r, regimeWR*100, g_learnedMinScore[r]);
         }
         // Clamp to tighter range (was 10-55, now 12-35)
         if(g_learnedMinScore[r] < 12) g_learnedMinScore[r] = 12;
         if(g_learnedMinScore[r] > 35) g_learnedMinScore[r] = 35;
         
         // --- LEARN TP RATIO PER REGIME ---
         // Analyze actual win/loss magnitudes
         double nLosers = g_regimeGenTotal[r] - g_regimeGenWins[r];
         if(g_regimeGenWins[r] >= 2 && nLosers >= 2) {
            double avgWin  = g_regimeGenWinProfit[r] / g_regimeGenWins[r];
            double avgLoss = g_regimeGenLossAbs[r] / nLosers;
            double actualRR = (avgLoss > 0) ? avgWin / avgLoss : 1.0;
            
            if(actualRR < 0.8) {
               // Winners way too small vs losers → lower TP for faster captures
               g_learnedTPRatio[r] -= 0.25;
               PrintFormat("📐 Regime %d: R:R=%.2f POOR → TP lowered to %.2f", r, actualRR, g_learnedTPRatio[r]);
            } else if(actualRR < 1.2 && regimeWR < 0.55) {
               // Marginal R:R and not winning enough → lower TP slightly
               g_learnedTPRatio[r] -= 0.15;
            } else if(actualRR > 2.0 && regimeWR > 0.48) {
               // Good R:R and decent WR → can aim slightly higher
               g_learnedTPRatio[r] += 0.10;
            }
            // Clamp
            if(g_learnedTPRatio[r] < 1.2) g_learnedTPRatio[r] = 1.2;
            if(g_learnedTPRatio[r] > 4.0) g_learnedTPRatio[r] = 4.0;
         }
      }
      
      // === v3.3: TRADE FREQUENCY CHECK ===
      // If EA is too inactive (< 15 trades total this gen), force lower MinScore globally
      // Target: 50-100 trades per year for M5 XAUUSD (acceptable risk/opportunity balance)
      if(g_genTotal < 15 && g_generation >= 3) {
         // Too few trades after enough learning → EA too conservative
         // Force all regimes to lower threshold
         for(int r=0; r<3; r++) {
            if(g_learnedMinScore[r] > 18) {
               g_learnedMinScore[r] -= 3.0;
               PrintFormat("⚠️ LOW ACTIVITY (%d trades) → Regime %d MinScore forced down to %.0f",
                  (int)g_genTotal, r, g_learnedMinScore[r]);
            }
         }
      } else if(g_genTotal < 8 && g_generation >= 5) {
         // VERY low activity → aggressive lowering
         for(int r=0; r<3; r++) {
            g_learnedMinScore[r] -= 5.0;
            if(g_learnedMinScore[r] < 12) g_learnedMinScore[r] = 12;
            PrintFormat("🔴 VERY LOW ACTIVITY (%d trades) → Regime %d MinScore forced to %.0f",
               (int)g_genTotal, r, g_learnedMinScore[r]);
         }
      }
      
      PrintFormat("🎓 v3.3 Learned: MinScore=[%.0f/%.0f/%.0f] TP=[%.2f/%.2f/%.2f] Activity=%d trades",
         g_learnedMinScore[0], g_learnedMinScore[1], g_learnedMinScore[2],
         g_learnedTPRatio[0], g_learnedTPRatio[1], g_learnedTPRatio[2], (int)g_genTotal);
   }

   // Save weights (after meta-learning adjustment)
   if(g_isTester || InpLiveLearning != LEARN_FREEZE) {
      SaveWeights();
   }
   SaveTradeHistory();
   if(!g_isTester) EventKillTimer();

   // Summary of learning for this session
   double totalP = 0;
   for(int i=0; i<g_historyCount; i++) totalP += g_history[i].profit;
   int cr = (int)g_regime.current;
   if(g_isTester) {
      Print("🛑 Generation #", g_generation, " Complete | Trades: ", g_historyCount, " | P/L: ", DoubleToString(totalP,2));
      PrintFormat("🧬 Learned Weights: SMC=%.2f | IND=%.2f | PAT=%.2f | MTF=%.2f | VOL=%.2f",
         g_regimeWeights[cr].w_smc, g_regimeWeights[cr].w_indicator,
         g_regimeWeights[cr].w_pattern, g_regimeWeights[cr].w_mtf, g_regimeWeights[cr].w_volume);
      PrintFormat("📚 Continuous Learning: %d bar evaluations | Trade Learning: %d trades",
         g_contLearnEvals, g_historyCount);
      PrintFormat("🎯 v3.0 Params: MinScore=[%.0f/%.0f/%.0f] TP=[%.2f/%.2f/%.2f]",
         g_learnedMinScore[0], g_learnedMinScore[1], g_learnedMinScore[2],
         g_learnedTPRatio[0], g_learnedTPRatio[1], g_learnedTPRatio[2]);
      Print("📁 Weights saved. Next backtest = Generation #", g_generation+1);
   } else {
      Print("🛑 EA Stopped | Gen #", g_generation, " | Learning: ", EnumToString(InpLiveLearning),
            " | Trades this session: ", g_historyCount);
   }
}

//=== FILE I/O: WEIGHTS ================================================
void LoadWeights()
{
   // Use FILE_COMMON so learning persists across backtests
   string fname = "SelfLearn_" + g_symbol + "_weights.csv";
   int fh = FileOpen(fname, FILE_READ|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
   if(fh != INVALID_HANDLE) {
      // Load generation counter
      g_generation = (int)StringToInteger(FileReadString(fh));
      // Load regime-specific weights
      for(int r=0; r<3; r++) {
         g_regimeWeights[r].w_smc       = StringToDouble(FileReadString(fh));
         g_regimeWeights[r].w_indicator = StringToDouble(FileReadString(fh));
         g_regimeWeights[r].w_pattern   = StringToDouble(FileReadString(fh));
         g_regimeWeights[r].w_mtf       = StringToDouble(FileReadString(fh));
         g_regimeWeights[r].w_volume    = StringToDouble(FileReadString(fh));
      }
      // Load regime win/loss counters
      for(int r=0; r<3; r++) {
         g_wins_smc[r]  = StringToDouble(FileReadString(fh));
         g_total_smc[r] = StringToDouble(FileReadString(fh));
         g_wins_ind[r]  = StringToDouble(FileReadString(fh));
         g_total_ind[r] = StringToDouble(FileReadString(fh));
         g_wins_pat[r]  = StringToDouble(FileReadString(fh));
         g_total_pat[r] = StringToDouble(FileReadString(fh));
         g_wins_mtf[r]  = StringToDouble(FileReadString(fh));
         g_total_mtf[r] = StringToDouble(FileReadString(fh));
         g_wins_vol[r]  = StringToDouble(FileReadString(fh));
         g_total_vol[r] = StringToDouble(FileReadString(fh));
      }
      // Load profit magnitude data
      for(int r=0; r<3; r++) {
         g_profitSum_smc[r]   = StringToDouble(FileReadString(fh));
         g_profitCount_smc[r] = StringToDouble(FileReadString(fh));
         g_profitSum_ind[r]   = StringToDouble(FileReadString(fh));
         g_profitCount_ind[r] = StringToDouble(FileReadString(fh));
         g_profitSum_pat[r]   = StringToDouble(FileReadString(fh));
         g_profitCount_pat[r] = StringToDouble(FileReadString(fh));
         g_profitSum_mtf[r]   = StringToDouble(FileReadString(fh));
         g_profitCount_mtf[r] = StringToDouble(FileReadString(fh));
         g_profitSum_vol[r]   = StringToDouble(FileReadString(fh));
         g_profitCount_vol[r] = StringToDouble(FileReadString(fh));
      }
      // Load directional accuracy data (v2.2+)
      for(int r=0; r<3; r++) {
         string test = FileReadString(fh);
         if(StringLen(test) > 0) {
            g_dirCorrect_smc[r] = StringToDouble(test);
            g_dirTotal_smc[r]   = StringToDouble(FileReadString(fh));
            g_dirCorrect_ind[r] = StringToDouble(FileReadString(fh));
            g_dirTotal_ind[r]   = StringToDouble(FileReadString(fh));
            g_dirCorrect_pat[r] = StringToDouble(FileReadString(fh));
            g_dirTotal_pat[r]   = StringToDouble(FileReadString(fh));
            g_dirCorrect_mtf[r] = StringToDouble(FileReadString(fh));
            g_dirTotal_mtf[r]   = StringToDouble(FileReadString(fh));
            g_dirCorrect_vol[r] = StringToDouble(FileReadString(fh));
            g_dirTotal_vol[r]   = StringToDouble(FileReadString(fh));
         }
      }
      // Load best-generation data (v2.3+)
      string bestTest = FileReadString(fh);
      if(StringLen(bestTest) > 0) {
         g_bestGeneration = (int)StringToInteger(bestTest);
         g_bestGenWinRate = StringToDouble(FileReadString(fh));
         for(int r=0; r<3; r++) {
            g_bestWeights[r].w_smc       = StringToDouble(FileReadString(fh));
            g_bestWeights[r].w_indicator = StringToDouble(FileReadString(fh));
            g_bestWeights[r].w_pattern   = StringToDouble(FileReadString(fh));
            g_bestWeights[r].w_mtf       = StringToDouble(FileReadString(fh));
            g_bestWeights[r].w_volume    = StringToDouble(FileReadString(fh));
         }
      } else {
         // No best data yet — use current as best
         g_bestGeneration = g_generation;
         g_bestGenWinRate = 0;
         for(int r=0; r<3; r++) g_bestWeights[r] = g_regimeWeights[r];
      }
      // Load v3.0 learned parameters
      string v3test = FileReadString(fh);
      if(StringLen(v3test) > 0) {
         g_learnedMinScore[0] = StringToDouble(v3test);
         g_learnedMinScore[1] = StringToDouble(FileReadString(fh));
         g_learnedMinScore[2] = StringToDouble(FileReadString(fh));
         g_learnedTPRatio[0] = StringToDouble(FileReadString(fh));
         g_learnedTPRatio[1] = StringToDouble(FileReadString(fh));
         g_learnedTPRatio[2] = StringToDouble(FileReadString(fh));
         for(int i=0; i<6; i++) {
            g_timeWins[i]  = StringToDouble(FileReadString(fh));
            g_timeTotal[i] = StringToDouble(FileReadString(fh));
         }
         PrintFormat("📚 v3.0 Loaded: MinScore=[%.0f/%.0f/%.0f] TP=[%.2f/%.2f/%.2f]",
            g_learnedMinScore[0], g_learnedMinScore[1], g_learnedMinScore[2],
            g_learnedTPRatio[0], g_learnedTPRatio[1], g_learnedTPRatio[2]);
      } else {
         for(int r=0; r<3; r++) {
            g_learnedMinScore[r] = InpMinScore;
            g_learnedTPRatio[r] = InpTP1_Ratio;
         }
         ArrayInitialize(g_timeWins, 0);
         ArrayInitialize(g_timeTotal, 0);
      }
      FileClose(fh);

      // === v2.3: DECAY OLD LEARNING DATA ===
      // Data from previous generations was collected under DIFFERENT weight regimes.
      // Multiply all counters by 0.5 so fresh data under current weights dominates.
      // After 3 gens: old Gen 1 data = 0.5^3 = 12.5% influence = almost gone.
      double decay = 0.5;
      for(int r=0; r<3; r++) {
         g_wins_smc[r] *= decay;  g_total_smc[r] *= decay;
         g_wins_ind[r] *= decay;  g_total_ind[r] *= decay;
         g_wins_pat[r] *= decay;  g_total_pat[r] *= decay;
         g_wins_mtf[r] *= decay;  g_total_mtf[r] *= decay;
         g_wins_vol[r] *= decay;  g_total_vol[r] *= decay;
         g_profitSum_smc[r] *= decay;  g_profitCount_smc[r] *= decay;
         g_profitSum_ind[r] *= decay;  g_profitCount_ind[r] *= decay;
         g_profitSum_pat[r] *= decay;  g_profitCount_pat[r] *= decay;
         g_profitSum_mtf[r] *= decay;  g_profitCount_mtf[r] *= decay;
         g_profitSum_vol[r] *= decay;  g_profitCount_vol[r] *= decay;
         g_dirCorrect_smc[r] *= decay; g_dirTotal_smc[r] *= decay;
         g_dirCorrect_ind[r] *= decay; g_dirTotal_ind[r] *= decay;
         g_dirCorrect_pat[r] *= decay; g_dirTotal_pat[r] *= decay;
         g_dirCorrect_mtf[r] *= decay; g_dirTotal_mtf[r] *= decay;
         g_dirCorrect_vol[r] *= decay; g_dirTotal_vol[r] *= decay;
      }
      Print("📉 Applied 0.5x decay to old generation data (recency bias).");
      // v3.0 time block data decay
      for(int tb=0; tb<6; tb++) {
         g_timeWins[tb] *= decay;
         g_timeTotal[tb] *= decay;
      }

      // === v2.4: EXPLORATION PERTURBATION ===
      // Break fixed-point trap: Each generation starts with slightly different weights.
      // This ensures different composite scores → different trade decisions → different PF.
      // Perturbation decreases over generations (exploration → exploitation).
      if(g_isTester && g_generation >= 1) {
         MathSrand((uint)(g_generation * 7919 + 42));  // Deterministic per gen
         double noiseScale = 0.15 / (1.0 + 0.2 * g_generation);  // Gen1=12.5%, Gen5=7.5%, Gen10=5%
         for(int r=0; r<3; r++) {
            g_regimeWeights[r].w_smc       *= (1.0 + (MathRand()/32768.0 - 0.5) * 2.0 * noiseScale);
            g_regimeWeights[r].w_indicator *= (1.0 + (MathRand()/32768.0 - 0.5) * 2.0 * noiseScale);
            g_regimeWeights[r].w_pattern   *= (1.0 + (MathRand()/32768.0 - 0.5) * 2.0 * noiseScale);
            g_regimeWeights[r].w_mtf       *= (1.0 + (MathRand()/32768.0 - 0.5) * 2.0 * noiseScale);
            g_regimeWeights[r].w_volume    *= (1.0 + (MathRand()/32768.0 - 0.5) * 2.0 * noiseScale);
            // Ensure no negative weights
            if(g_regimeWeights[r].w_smc < 0.01) g_regimeWeights[r].w_smc = 0.01;
            if(g_regimeWeights[r].w_indicator < 0.01) g_regimeWeights[r].w_indicator = 0.01;
            if(g_regimeWeights[r].w_pattern < 0.01) g_regimeWeights[r].w_pattern = 0.01;
            if(g_regimeWeights[r].w_mtf < 0.01) g_regimeWeights[r].w_mtf = 0.01;
            if(g_regimeWeights[r].w_volume < 0.01) g_regimeWeights[r].w_volume = 0.01;
            // Re-normalize
            double ws = g_regimeWeights[r].w_smc + g_regimeWeights[r].w_indicator + g_regimeWeights[r].w_pattern
                      + g_regimeWeights[r].w_mtf + g_regimeWeights[r].w_volume;
            g_regimeWeights[r].w_smc       /= ws;
            g_regimeWeights[r].w_indicator /= ws;
            g_regimeWeights[r].w_pattern   /= ws;
            g_regimeWeights[r].w_mtf       /= ws;
            g_regimeWeights[r].w_volume    /= ws;
         }
         PrintFormat("🎲 Perturbation applied (noise=%.1f%%). Weights after perturbation:", noiseScale*100);
         int cr0 = 0;
         PrintFormat("   Trending: SMC=%.3f IND=%.3f PAT=%.3f MTF=%.3f VOL=%.3f",
            g_regimeWeights[cr0].w_smc, g_regimeWeights[cr0].w_indicator,
            g_regimeWeights[cr0].w_pattern, g_regimeWeights[cr0].w_mtf, g_regimeWeights[cr0].w_volume);
      }

      // Only increment generation in tester (backtest). Live restarts keep same gen.
      if(g_isTester) {
         g_generation++;
         Print("🧬 Generation #", g_generation, " | Weights loaded from previous backtest!");
      } else {
         Print("🧬 Live Mode | Generation #", g_generation, " weights loaded. Learning: ", EnumToString(InpLiveLearning));
      }
      PrintFormat("   Accumulated data (post-decay): SMC=%.1f | IND=%.1f | PAT=%.1f trades",
            g_total_smc[0]+g_total_smc[1]+g_total_smc[2],
            g_total_ind[0]+g_total_ind[1]+g_total_ind[2],
            g_total_pat[0]+g_total_pat[1]+g_total_pat[2]);
      PrintFormat("   Best gen: #%d (WR=%.1f%%)", g_bestGeneration, g_bestGenWinRate*100);

      // === v2.3: Snapshot starting weights for comparison at end ===
      for(int r=0; r<3; r++) g_startWeights[r] = g_regimeWeights[r];

   } else {
      g_generation = 1;
      // Default equal weights for all regimes
      for(int r=0; r<3; r++) {
         g_regimeWeights[r].w_smc       = 0.20;
         g_regimeWeights[r].w_indicator = 0.20;
         g_regimeWeights[r].w_pattern   = 0.20;
         g_regimeWeights[r].w_mtf       = 0.20;
         g_regimeWeights[r].w_volume    = 0.20;
         g_bestWeights[r] = g_regimeWeights[r];
         g_startWeights[r] = g_regimeWeights[r];
      }
      g_bestGeneration = 1;
      g_bestGenWinRate = 0;
      ArrayInitialize(g_wins_smc, 0); ArrayInitialize(g_total_smc, 0);
      ArrayInitialize(g_wins_ind, 0); ArrayInitialize(g_total_ind, 0);
      ArrayInitialize(g_wins_pat, 0); ArrayInitialize(g_total_pat, 0);
      ArrayInitialize(g_wins_mtf, 0); ArrayInitialize(g_total_mtf, 0);
      ArrayInitialize(g_wins_vol, 0); ArrayInitialize(g_total_vol, 0);
      ArrayInitialize(g_dirCorrect_smc, 0); ArrayInitialize(g_dirTotal_smc, 0);
      ArrayInitialize(g_dirCorrect_ind, 0); ArrayInitialize(g_dirTotal_ind, 0);
      ArrayInitialize(g_dirCorrect_pat, 0); ArrayInitialize(g_dirTotal_pat, 0);
      ArrayInitialize(g_dirCorrect_mtf, 0); ArrayInitialize(g_dirTotal_mtf, 0);
      ArrayInitialize(g_dirCorrect_vol, 0); ArrayInitialize(g_dirTotal_vol, 0);
      ArrayInitialize(g_profitSum_smc, 0); ArrayInitialize(g_profitCount_smc, 0);
      ArrayInitialize(g_profitSum_ind, 0); ArrayInitialize(g_profitCount_ind, 0);
      ArrayInitialize(g_profitSum_pat, 0); ArrayInitialize(g_profitCount_pat, 0);
      ArrayInitialize(g_profitSum_mtf, 0); ArrayInitialize(g_profitCount_mtf, 0);
      ArrayInitialize(g_profitSum_vol, 0); ArrayInitialize(g_profitCount_vol, 0);
      // v3.0 defaults for first generation
      for(int r2=0; r2<3; r2++) {
         g_learnedMinScore[r2] = InpMinScore;
         g_learnedTPRatio[r2] = InpTP1_Ratio;
      }
      ArrayInitialize(g_timeWins, 0);
      ArrayInitialize(g_timeTotal, 0);
      Print("🧬 Generation #1 | First run - starting fresh.");
   }
}

void SaveWeights()
{
   // Use FILE_COMMON so learning persists across backtests
   string fname = "SelfLearn_" + g_symbol + "_weights.csv";
   int fh = FileOpen(fname, FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
   if(fh != INVALID_HANDLE) {
      // Save generation counter
      FileWrite(fh, g_generation);
      // Save regime-specific weights
      for(int r=0; r<3; r++) {
         FileWrite(fh, g_regimeWeights[r].w_smc, g_regimeWeights[r].w_indicator,
                       g_regimeWeights[r].w_pattern, g_regimeWeights[r].w_mtf, g_regimeWeights[r].w_volume);
      }
      // Save regime win/loss counters
      for(int r=0; r<3; r++) {
         FileWrite(fh, g_wins_smc[r], g_total_smc[r],
                       g_wins_ind[r], g_total_ind[r],
                       g_wins_pat[r], g_total_pat[r],
                       g_wins_mtf[r], g_total_mtf[r],
                       g_wins_vol[r], g_total_vol[r]);
      }
      // Save profit magnitude data
      for(int r=0; r<3; r++) {
         FileWrite(fh, g_profitSum_smc[r], g_profitCount_smc[r],
                       g_profitSum_ind[r], g_profitCount_ind[r],
                       g_profitSum_pat[r], g_profitCount_pat[r],
                       g_profitSum_mtf[r], g_profitCount_mtf[r],
                       g_profitSum_vol[r], g_profitCount_vol[r]);
      }
      // Save directional accuracy data (v2.2+)
      for(int r=0; r<3; r++) {
         FileWrite(fh, g_dirCorrect_smc[r], g_dirTotal_smc[r],
                       g_dirCorrect_ind[r], g_dirTotal_ind[r],
                       g_dirCorrect_pat[r], g_dirTotal_pat[r],
                       g_dirCorrect_mtf[r], g_dirTotal_mtf[r],
                       g_dirCorrect_vol[r], g_dirTotal_vol[r]);
      }
      // Save best-generation data (v2.3+)
      FileWrite(fh, g_bestGeneration, g_bestGenWinRate);
      for(int r=0; r<3; r++) {
         FileWrite(fh, g_bestWeights[r].w_smc, g_bestWeights[r].w_indicator,
                       g_bestWeights[r].w_pattern, g_bestWeights[r].w_mtf, g_bestWeights[r].w_volume);
      }
      // Save v3.0 learned parameters
      FileWrite(fh, g_learnedMinScore[0], g_learnedMinScore[1], g_learnedMinScore[2],
                    g_learnedTPRatio[0], g_learnedTPRatio[1], g_learnedTPRatio[2]);
      for(int tb=0; tb<6; tb++) {
         FileWrite(fh, g_timeWins[tb], g_timeTotal[tb]);
      }
      FileClose(fh);
   }
}

void LoadTradeHistory()
{
   string fname = "SelfLearn_" + g_symbol + "_history.csv";
   int fh = FileOpen(fname, FILE_READ|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
   if(fh != INVALID_HANDLE) {
      while(!FileIsEnding(fh)) {
         TradeRecord rec;
         rec.time      = (datetime)StringToInteger(FileReadString(fh));
         rec.type      = (int)StringToInteger(FileReadString(fh));
         rec.profit    = StringToDouble(FileReadString(fh));
         rec.score_smc = StringToDouble(FileReadString(fh));
         rec.score_ind = StringToDouble(FileReadString(fh));
         rec.score_pat = StringToDouble(FileReadString(fh));
         rec.score_mtf = StringToDouble(FileReadString(fh));
         rec.score_vol = StringToDouble(FileReadString(fh));
         rec.regime    = (int)StringToInteger(FileReadString(fh));
         if(rec.time > 0) {
            g_historyCount++;
            ArrayResize(g_history, g_historyCount);
            g_history[g_historyCount-1] = rec;
         }
      }
      FileClose(fh);
      Print("📂 Loaded ", g_historyCount, " trade records.");
   }
}

void SaveTradeHistory()
{
   string fname = "SelfLearn_" + g_symbol + "_history.csv";
   int fh = FileOpen(fname, FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
   if(fh != INVALID_HANDLE) {
      int start = MathMax(0, g_historyCount - 200);
      for(int i = start; i < g_historyCount; i++) {
         FileWrite(fh, (long)g_history[i].time, g_history[i].type,
                   g_history[i].profit, g_history[i].score_smc,
                   g_history[i].score_ind, g_history[i].score_pat,
                   g_history[i].score_mtf, g_history[i].score_vol,
                   g_history[i].regime);
      }
      FileClose(fh);
   }
}

//=== ONTICK (MAIN LOOP) ===============================================
void OnTick()
{
   // --- New bar detection ---
   datetime curBarTime = iTime(g_symbol, Period(), 0);
   if(curBarTime == g_lastBarTime) {
      // Same bar: only manage open positions
      ManageOpenPositions();
      UpdateDashboard();
      return;
   }
   g_lastBarTime = curBarTime;

   // --- Drawdown protection ---
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity > g_peakEquity) g_peakEquity = equity;
   double ddPct = (g_peakEquity - equity) / g_peakEquity * 100.0;
   if(ddPct >= InpMaxDDPercent) {
      if(!g_ddProtection) {
         Print("🛡️ DRAWDOWN PROTECTION ACTIVATED: ", DoubleToString(ddPct,1), "%");
         g_ddProtection = true;
      }
      ManageOpenPositions();
      UpdateDashboard();
      return;
   }
   g_ddProtection = false;

   // --- Detect market regime ---
   DetectMarketRegime();

   // --- Run all analysis sub-systems ---
   AnalyzeMarketStructure();
   g_scores.smc       = ScoreSMC();
   g_scores.indicator = ScoreIndicators();
   g_scores.pattern   = ScorePriceAction();
   g_scores.mtf       = ScoreMTF();
   g_scores.volume    = ScoreVolume();

   // === v2.4: CONTINUOUS LEARNING (every bar, not just trade bars) ===
   ContinuousLearning();

   // === STUDY MODE ===
   if(InpMode == MODE_STUDY && !g_studyDone) {
      RunStudyMode();
      UpdateDashboard();
      return;
   }

   // === LIVE/TESTER MODE ===
   if(!IsTradeAllowed()) {
      if(g_isTester) Print("❌ DEBUG: IsTradeAllowed() = false");
      ManageOpenPositions(); UpdateDashboard(); return;
   }
   if(!TimeFilter()) {
      ManageOpenPositions(); UpdateDashboard(); return;
   }

   // === v3.0: TIME BLOCK FILTER ===
   // If a 4-hour time block has historically < 30% win rate (with enough data),
   // skip trading entirely. This directly eliminates categories of losing trades.
   // v3.2: More lenient (was 35%, now 30%) - only block truly terrible time slots
   {
      MqlDateTime dtBlock;
      TimeToStruct(TimeCurrent(), dtBlock);
      int timeBlock = dtBlock.hour / 4;
      if(timeBlock >= 0 && timeBlock < 6 && g_timeTotal[timeBlock] >= 8) {
         double timeWR = g_timeWins[timeBlock] / g_timeTotal[timeBlock];
         if(timeWR < 0.30) {
            // This time slot historically loses money — skip
            ManageOpenPositions(); UpdateDashboard(); return;
         }
      }
   }

   // --- 🔥 MAHORAGA: Adapt parameters based on recent performance ---
   MahoragaAdapt();

   // --- Composite signal ---
   double buyScore  = ComputeComposite(1);
   double sellScore = ComputeComposite(-1);
   int confluence_buy  = CountConfluence(1);
   int confluence_sell = CountConfluence(-1);

   // --- DEBUG LOG (every 50 bars in tester) ---
   static int barCount = 0;
   barCount++;
   if(g_isTester && barCount % 100 == 0) {
      int spread = (int)SymbolInfoInteger(g_symbol, SYMBOL_SPREAD);
      PrintFormat("📊 Gen#%d Bar#%d | Buy=%.1f(%d) Sell=%.1f(%d) | Spread=%d | Phase=%d | WR=%.0f%% | MinS=%.0f | TP=%.2f",
         g_generation, barCount, buyScore, confluence_buy, sellScore, confluence_sell,
         spread, g_adaptPhase, g_recentWinRate, g_adaptMinScore, g_adaptTPRatio);
   }

   // --- Check for entry (using ADAPTIVE thresholds) ---
   int myPositions = CountMyPositions();

   // --- Daily trade limiter ---
   MqlDateTime dt;
   TimeCurrent(dt);
   datetime today = StringToTime(IntegerToString(dt.year)+"."+IntegerToString(dt.mon)+"."+IntegerToString(dt.day));
   if(today != g_lastTradeDay) {
      g_dailyTrades = 0;
      g_dailyLosses = 0;
      g_lastTradeDay = today;
   }

   // --- CIRCUIT BREAKER: Stop if 4 losses in a day ---
   bool circuitBreaker = (g_dailyLosses >= 4);

   if(myPositions < InpMaxPositions && g_dailyTrades < InpMaxTradesPerDay && !circuitBreaker) {
      int spread = (int)SymbolInfoInteger(g_symbol, SYMBOL_SPREAD);
      
      if(spread <= InpMaxSpread) {
         
         // --- ADX as SCORING BONUS (not hard gate per plan) ---
         double adx_h1_arr[];
         ArraySetAsSeries(adx_h1_arr, true);
         CopyBuffer(h_adx_h1, 0, 0, 2, adx_h1_arr);
         double adxBonus = 0;
         if(ArraySize(adx_h1_arr) > 0) {
            if(adx_h1_arr[0] > 25) adxBonus = 10;       // Strong momentum
            else if(adx_h1_arr[0] > 15) adxBonus = 5;   // Moderate
            else adxBonus = -5;                           // Weak momentum penalty
         }
         
         double adjBuyScore  = buyScore + adxBonus;
         double adjSellScore = sellScore + adxBonus;

         if(adjBuyScore >= g_adaptMinScore && confluence_buy >= g_adaptMinConfluence
            && adjBuyScore > adjSellScore) {
            ExecuteTrade(ORDER_TYPE_BUY, adjBuyScore);
            g_dailyTrades++;
         }
         else if(adjSellScore >= g_adaptMinScore && confluence_sell >= g_adaptMinConfluence
            && adjSellScore > adjBuyScore) {
            ExecuteTrade(ORDER_TYPE_SELL, adjSellScore);
            g_dailyTrades++;
         }
      } else if (spread > InpMaxSpread) {
         if(g_isTester && barCount % 200 == 0) Print("🚫 Spread too high: ", spread, " > ", InpMaxSpread);
      }
   }
   else if(circuitBreaker && g_isTester && barCount % 200 == 0) {
      Print("🛡️ CIRCUIT BREAKER: ", g_dailyLosses, " losses today. Standing down.");
   }

   ManageOpenPositions();
   UpdateDashboard();

   if(g_isTester && g_historyCount > 0 && g_historyCount % 50 == 0) {
      SaveWeights();
   }
}

void OnTimer() { UpdateDashboard(); }

//=== TRADE HISTORY LOGGING (called when position closes) ==============
void OnTradeTransaction(const MqlTradeTransaction& trans,
                        const MqlTradeRequest& request,
                        const MqlTradeResult& result)
{
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD) {
      ulong dealTicket = trans.deal;
      if(dealTicket == 0) return;
      if(!HistoryDealSelect(dealTicket)) return;
      long entry = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
      long magic = HistoryDealGetInteger(dealTicket, DEAL_MAGIC);
      if(entry == DEAL_ENTRY_OUT && magic == InpMagicNumber) {
         double profit = HistoryDealGetDouble(dealTicket, DEAL_PROFIT)
                       + HistoryDealGetDouble(dealTicket, DEAL_SWAP)
                       + HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
         string comment = HistoryDealGetString(dealTicket, DEAL_COMMENT);
         int dealType = (int)HistoryDealGetInteger(dealTicket, DEAL_TYPE);

         // Record and learn
         TradeRecord rec;
         rec.time = TimeCurrent();
         rec.type = (dealType == DEAL_TYPE_SELL) ? 0 : 1; // original direction
         rec.profit = profit;
         // Parse scores from comment: "smc|ind|pat|mtf|vol|regime"
         string parts[];
         ushort sep = StringGetCharacter("|",0);
         int n = StringSplit(comment, sep, parts);
         
         if(n >= 5) {
            rec.score_smc = StringToDouble(parts[0]);
            rec.score_ind = StringToDouble(parts[1]);
            rec.score_pat = StringToDouble(parts[2]);
            rec.score_mtf = StringToDouble(parts[3]);
            rec.score_vol = StringToDouble(parts[4]);
            rec.regime    = (n >= 6) ? (int)StringToInteger(parts[5]) : (int)g_regime.current;
         } else {
            // Fallback (should not happen with new trades)
            rec.score_smc = g_scores.smc;
            rec.score_ind = g_scores.indicator;
            rec.score_pat = g_scores.pattern;
            rec.score_mtf = g_scores.mtf;
            rec.score_vol = g_scores.volume;
            rec.regime    = (int)g_regime.current;
         }

         g_historyCount++;
         ArrayResize(g_history, g_historyCount);
         g_history[g_historyCount-1] = rec;

         if(profit < 0) g_dailyLosses++; // Circuit breaker counter

         // Update learning
         UpdateLearning(rec);
         Print("🧠 Learning updated. Trade #", g_historyCount,
               " P/L: ", DoubleToString(profit,2));
      }
   }
}

//=====================================================================
//=== SUB-SYSTEM 1: MARKET STRUCTURE ANALYSIS (SMC/ICT) ===============
//=====================================================================
void AnalyzeMarketStructure()
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(g_symbol, Period(), 0, 100, rates);
   if(copied < 50) return;

   // --- Swing detection (5-bar method) ---
   double swingHighs[], swingLows[];
   int shIdx[], slIdx[];
   ArrayResize(swingHighs, 0); ArrayResize(swingLows, 0);
   ArrayResize(shIdx, 0); ArrayResize(slIdx, 0);

   for(int i = 3; i < copied - 3; i++) {
      bool isHigh = true, isLow = true;
      for(int j = 1; j <= 3; j++) {
         if(rates[i].high <= rates[i-j].high || rates[i].high <= rates[i+j].high) isHigh = false;
         if(rates[i].low >= rates[i-j].low || rates[i].low >= rates[i+j].low) isLow = false;
      }
      if(isHigh) {
         int sz = ArraySize(swingHighs);
         ArrayResize(swingHighs, sz+1); ArrayResize(shIdx, sz+1);
         swingHighs[sz] = rates[i].high; shIdx[sz] = i;
      }
      if(isLow) {
         int sz = ArraySize(swingLows);
         ArrayResize(swingLows, sz+1); ArrayResize(slIdx, sz+1);
         swingLows[sz] = rates[i].low; slIdx[sz] = i;
      }
   }

   // --- BOS / CHoCH Detection ---
   g_structure.bos_bullish = false;  g_structure.bos_bearish = false;
   g_structure.choch_bullish = false; g_structure.choch_bearish = false;

   int nSH = ArraySize(swingHighs);
   int nSL = ArraySize(swingLows);

   if(nSH >= 2) {
      // BOS Bullish: current swing high > previous swing high (higher high)
      if(swingHighs[0] > swingHighs[1]) g_structure.bos_bullish = true;
      // CHoCH Bearish: current swing high < previous (lower high after uptrend)
      if(nSH >= 3 && swingHighs[0] < swingHighs[1] && swingHighs[1] > swingHighs[2])
         g_structure.choch_bearish = true;
   }
   if(nSL >= 2) {
      // BOS Bearish: current swing low < previous (lower low)
      if(swingLows[0] < swingLows[1]) g_structure.bos_bearish = true;
      // CHoCH Bullish: current swing low > previous (higher low after downtrend)
      if(nSL >= 3 && swingLows[0] > swingLows[1] && swingLows[1] < swingLows[2])
         g_structure.choch_bullish = true;
   }

   // --- Determine local trend: series of HH/HL = bullish, LL/LH = bearish ---
   if(g_structure.bos_bullish && !g_structure.bos_bearish)
      g_structure.m15_trend = STRUCT_BULLISH;
   else if(g_structure.bos_bearish && !g_structure.bos_bullish)
      g_structure.m15_trend = STRUCT_BEARISH;
   else
      g_structure.m15_trend = STRUCT_NONE;

   // --- Order Block Detection ---
   g_structure.ob_bull_top = 0; g_structure.ob_bull_bot = 0;
   g_structure.ob_bear_top = 0; g_structure.ob_bear_bot = 0;

   // Bullish OB: last bearish candle before a strong bullish move
   for(int i = 1; i < MathMin(30, copied-2); i++) {
      if(rates[i].close < rates[i].open) { // bearish candle
         if(rates[i-1].close > rates[i].high) { // followed by bullish break above
            g_structure.ob_bull_top = rates[i].open;
            g_structure.ob_bull_bot = rates[i].low;
            break;
         }
      }
   }
   // Bearish OB: last bullish candle before a strong bearish move
   for(int i = 1; i < MathMin(30, copied-2); i++) {
      if(rates[i].close > rates[i].open) { // bullish candle
         if(rates[i-1].close < rates[i].low) { // followed by bearish break below
            g_structure.ob_bear_top = rates[i].high;
            g_structure.ob_bear_bot = rates[i].open;
            break;
         }
      }
   }

   // --- Fair Value Gap Detection ---
   g_structure.fvg_bullish = false; g_structure.fvg_bearish = false;
   for(int i = 1; i < MathMin(20, copied-2); i++) {
      // Bullish FVG: gap between candle [i+1] high and candle [i-1] low
      if(rates[i-1].low > rates[i+1].high) {
         g_structure.fvg_bullish = true;
         g_structure.fvg_top = rates[i-1].low;
         g_structure.fvg_bot = rates[i+1].high;
         break;
      }
      // Bearish FVG: gap between candle [i-1] high and candle [i+1] low
      if(rates[i+1].low > rates[i-1].high) {
         g_structure.fvg_bearish = true;
         g_structure.fvg_top = rates[i+1].low;
         g_structure.fvg_bot = rates[i-1].high;
         break;
      }
   }

   // --- Liquidity Sweep Detection ---
   g_structure.liquidity_swept_high = false;
   g_structure.liquidity_swept_low = false;
   if(nSH >= 2 && rates[0].high > swingHighs[1] && rates[0].close < swingHighs[1])
      g_structure.liquidity_swept_high = true;
   if(nSL >= 2 && rates[0].low < swingLows[1] && rates[0].close > swingLows[1])
      g_structure.liquidity_swept_low = true;

   // --- H1 Trend ---
   double ema8_h1[], ema50_h1[];
   ArraySetAsSeries(ema8_h1, true); ArraySetAsSeries(ema50_h1, true);
   CopyBuffer(h_ema8_h1, 0, 0, 3, ema8_h1);
   CopyBuffer(h_ema50_h1, 0, 0, 3, ema50_h1);
   if(ArraySize(ema8_h1)>=2 && ArraySize(ema50_h1)>=2) {
      if(ema8_h1[0] > ema50_h1[0] && ema8_h1[0] > ema8_h1[1]) g_structure.h1_trend = STRUCT_BULLISH;
      else if(ema8_h1[0] < ema50_h1[0] && ema8_h1[0] < ema8_h1[1]) g_structure.h1_trend = STRUCT_BEARISH;
      else g_structure.h1_trend = STRUCT_NONE;
   }

   // --- H4 Trend ---
   double ema8_h4[], ema50_h4[];
   ArraySetAsSeries(ema8_h4, true); ArraySetAsSeries(ema50_h4, true);
   CopyBuffer(h_ema8_h4, 0, 0, 3, ema8_h4);
   CopyBuffer(h_ema50_h4, 0, 0, 3, ema50_h4);
   if(ArraySize(ema8_h4)>=2 && ArraySize(ema50_h4)>=2) {
      if(ema8_h4[0] > ema50_h4[0]) g_structure.h4_trend = STRUCT_BULLISH;
      else if(ema8_h4[0] < ema50_h4[0]) g_structure.h4_trend = STRUCT_BEARISH;
      else g_structure.h4_trend = STRUCT_NONE;
   }
}

//=== SCORE: SMC =======================================================
double ScoreSMC()
{
   double score = 0;
   double close = iClose(g_symbol, Period(), 0);

   // Trend structure
   if(g_structure.m15_trend == STRUCT_BULLISH) score += 15;
   else if(g_structure.m15_trend == STRUCT_BEARISH) score -= 15;

   // BOS
   if(g_structure.bos_bullish) score += 20;
   if(g_structure.bos_bearish) score -= 20;

   // CHoCH (reversal signals - opposite direction)
   if(g_structure.choch_bullish) score += 15;
   if(g_structure.choch_bearish) score -= 15;

   // Order Block proximity
   if(g_structure.ob_bull_bot > 0 && close >= g_structure.ob_bull_bot && close <= g_structure.ob_bull_top)
      score += 25; // Price at bullish OB = buy signal
   if(g_structure.ob_bear_bot > 0 && close >= g_structure.ob_bear_bot && close <= g_structure.ob_bear_top)
      score -= 25; // Price at bearish OB = sell signal

   // FVG
   if(g_structure.fvg_bullish && close <= g_structure.fvg_top && close >= g_structure.fvg_bot)
      score += 15;
   if(g_structure.fvg_bearish && close >= g_structure.fvg_bot && close <= g_structure.fvg_top)
      score -= 15;

   // Liquidity sweep
   if(g_structure.liquidity_swept_high) score -= 20; // Swept high = bearish reversal
   if(g_structure.liquidity_swept_low)  score += 20; // Swept low = bullish reversal

   return MathMax(-100, MathMin(100, score));
}

//=====================================================================
//=== SUB-SYSTEM 2: TECHNICAL INDICATORS ==============================
//=====================================================================
double ScoreIndicators()
{
   double score = 0;
   double ema8[], ema21[], ema50[], ema200[];
   double rsi[], macd_main[], macd_sig[];
   double bb_upper[], bb_lower[], bb_mid[];
   double atr[];

   ArraySetAsSeries(ema8, true); ArraySetAsSeries(ema21, true);
   ArraySetAsSeries(ema50, true); ArraySetAsSeries(ema200, true);
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(macd_main, true); ArraySetAsSeries(macd_sig, true);
   ArraySetAsSeries(bb_upper, true); ArraySetAsSeries(bb_lower, true);
   ArraySetAsSeries(bb_mid, true);
   ArraySetAsSeries(atr, true);

   CopyBuffer(h_ema8,  0, 0, 5, ema8);
   CopyBuffer(h_ema21, 0, 0, 5, ema21);
   CopyBuffer(h_ema50, 0, 0, 5, ema50);
   CopyBuffer(h_ema200,0, 0, 5, ema200);
   CopyBuffer(h_rsi,   0, 0, 5, rsi);
   CopyBuffer(h_macd,  0, 0, 5, macd_main);
   CopyBuffer(h_macd,  1, 0, 5, macd_sig);
   CopyBuffer(h_bb,    1, 0, 5, bb_upper);
   CopyBuffer(h_bb,    2, 0, 5, bb_lower);
   CopyBuffer(h_bb,    0, 0, 5, bb_mid);
   CopyBuffer(h_atr,   0, 0, 5, atr);

   if(ArraySize(ema8)<3 || ArraySize(rsi)<3) return 0;

   double close = iClose(g_symbol, Period(), 0);

   // --- EMA Alignment (Golden/Death) ---
   if(ema8[0] > ema21[0] && ema21[0] > ema50[0] && ema50[0] > ema200[0])
      score += 25; // Perfect bullish alignment
   else if(ema8[0] < ema21[0] && ema21[0] < ema50[0] && ema50[0] < ema200[0])
      score -= 25; // Perfect bearish alignment
   else {
      if(ema8[0] > ema21[0]) score += 8;
      else score -= 8;
      if(close > ema200[0]) score += 5;
      else score -= 5;
   }

   // --- EMA Crossover ---
   if(ema8[1] <= ema21[1] && ema8[0] > ema21[0]) score += 15; // Golden cross
   if(ema8[1] >= ema21[1] && ema8[0] < ema21[0]) score -= 15; // Death cross

   // --- RSI ---
   if(rsi[0] < 30) score += 20;       // Oversold = buy
   else if(rsi[0] > 70) score -= 20;  // Overbought = sell
   else if(rsi[0] < 45) score += 5;
   else if(rsi[0] > 55) score -= 5;

   // RSI Divergence
   if(rsi[0] > rsi[2] && close < iClose(g_symbol, Period(), 2)) score += 10; // Bullish div
   if(rsi[0] < rsi[2] && close > iClose(g_symbol, Period(), 2)) score -= 10; // Bearish div

   // --- MACD ---
   if(macd_main[0] > macd_sig[0] && macd_main[1] <= macd_sig[1]) score += 15;
   else if(macd_main[0] < macd_sig[0] && macd_main[1] >= macd_sig[1]) score -= 15;
   if(macd_main[0] > 0) score += 5; else score -= 5;

   // --- Bollinger Bands ---
   if(close <= bb_lower[0]) score += 15; // Touch lower band = buy
   if(close >= bb_upper[0]) score -= 15; // Touch upper band = sell

   return MathMax(-100, MathMin(100, score));
}

//=====================================================================
//=== SUB-SYSTEM 3: PRICE ACTION PATTERNS =============================
//=====================================================================
double ScorePriceAction()
{
   double score = 0;
   MqlRates r[];
   ArraySetAsSeries(r, true);
   if(CopyRates(g_symbol, Period(), 0, 10, r) < 10) return 0;

   double body1  = MathAbs(r[1].close - r[1].open);
   double body2  = MathAbs(r[2].close - r[2].open);
   double range1 = r[1].high - r[1].low;
   double range2 = r[2].high - r[2].low;
   if(range1 == 0) range1 = g_point;
   if(range2 == 0) range2 = g_point;

   // --- Bullish Engulfing ---
   if(r[2].close < r[2].open && r[1].close > r[1].open &&
      r[1].close > r[2].open && r[1].open < r[2].close && body1 > body2)
      score += 30;
   // --- Bearish Engulfing ---
   if(r[2].close > r[2].open && r[1].close < r[1].open &&
      r[1].close < r[2].open && r[1].open > r[2].close && body1 > body2)
      score -= 30;

   // --- Pin Bar / Hammer (bullish) ---
   double lowerWick1 = MathMin(r[1].open, r[1].close) - r[1].low;
   double upperWick1 = r[1].high - MathMax(r[1].open, r[1].close);
   if(lowerWick1 > body1 * 2 && upperWick1 < body1 * 0.5 && r[1].close > r[1].open)
      score += 25;
   // --- Shooting Star (bearish) ---
   if(upperWick1 > body1 * 2 && lowerWick1 < body1 * 0.5 && r[1].close < r[1].open)
      score -= 25;

   // --- Inside Bar Breakout ---
   if(r[2].high > r[3].high && r[2].low < r[3].low) { // r[3] is inside bar
      // wait for breakout direction on r[1]
   } else if(r[3].high <= r[4].high && r[3].low >= r[4].low) {
      // r[3] was inside r[4], check r[2] breakout
      if(r[2].close > r[4].high) score += 20;
      if(r[2].close < r[4].low)  score -= 20;
   }

   // --- Double Bottom (bullish) ---
   bool doubleBot = false, doubleTop = false;
   for(int i = 5; i < 9; i++) {
      if(MathAbs(r[1].low - r[i].low) < g_point * 30 &&
         r[1].close > r[1].open && r[1].low < r[3].low)
         doubleBot = true;
      if(MathAbs(r[1].high - r[i].high) < g_point * 30 &&
         r[1].close < r[1].open && r[1].high > r[3].high)
         doubleTop = true;
   }
   if(doubleBot) score += 20;
   if(doubleTop) score -= 20;

   // --- Three White Soldiers / Three Black Crows ---
   if(r[1].close>r[1].open && r[2].close>r[2].open && r[3].close>r[3].open &&
      r[1].close>r[2].close && r[2].close>r[3].close)
      score += 15;
   if(r[1].close<r[1].open && r[2].close<r[2].open && r[3].close<r[3].open &&
      r[1].close<r[2].close && r[2].close<r[3].close)
      score -= 15;

   return MathMax(-100, MathMin(100, score));
}

//=====================================================================
//=== SUB-SYSTEM 4: MULTI-TIMEFRAME ANALYSIS ==========================
//=====================================================================
double ScoreMTF()
{
   double score = 0;

   // H4 trend weight (institutional)
   if(g_structure.h4_trend == STRUCT_BULLISH) score += 25;
   else if(g_structure.h4_trend == STRUCT_BEARISH) score -= 25;

   // H1 trend weight (macro)
   if(g_structure.h1_trend == STRUCT_BULLISH) score += 20;
   else if(g_structure.h1_trend == STRUCT_BEARISH) score -= 20;

   // M15 trend (local) - from SMC structure
   if(g_structure.m15_trend == STRUCT_BULLISH) score += 15;
   else if(g_structure.m15_trend == STRUCT_BEARISH) score -= 15;

   // --- Alignment bonus (capped to prevent MTF dominance) ---
   if(g_structure.h4_trend == g_structure.h1_trend && g_structure.h1_trend != STRUCT_NONE) {
      if(g_structure.h1_trend == g_structure.m15_trend)
         score += (g_structure.h1_trend == STRUCT_BULLISH ? 25 : -25); // Full alignment
      else
         score += (g_structure.h1_trend == STRUCT_BULLISH ? 10 : -10);
   }

   // M15 RSI confluence
   double rsi_m15[];
   ArraySetAsSeries(rsi_m15, true);
   CopyBuffer(h_rsi_m15, 0, 0, 3, rsi_m15);
   if(ArraySize(rsi_m15) >= 1) {
      if(rsi_m15[0] < 35 && score > 0) score += 10;
      if(rsi_m15[0] > 65 && score < 0) score -= 10;
   }

   return MathMax(-100, MathMin(100, score));
}

//=====================================================================
//=== SUB-SYSTEM 5: VOLUME ANALYSIS ===================================
//=====================================================================
double ScoreVolume()
{
   double score = 0;
   long volumes[];
   ArraySetAsSeries(volumes, true);
   if(CopyTickVolume(g_symbol, Period(), 0, 30, volumes) < 20) return 0;

   // Average volume
   double avgVol = 0;
   for(int i = 1; i < 21; i++) avgVol += (double)volumes[i];
   avgVol /= 20.0;

   double curVol = (double)volumes[0];
   double relVol = (avgVol > 0) ? curVol / avgVol : 1.0;

   MqlRates r[];
   ArraySetAsSeries(r, true);
   CopyRates(g_symbol, Period(), 0, 3, r);

   // High volume confirms direction
   if(relVol > 1.5) {
      if(r[0].close > r[0].open) score += 25; // Bullish vol surge
      else score -= 25;                        // Bearish vol surge
   } else if(relVol > 1.2) {
      if(r[0].close > r[0].open) score += 10;
      else score -= 10;
   }

   // Volume climax (extreme volume = potential reversal)
   if(relVol > 3.0) {
      if(r[0].close > r[0].open) score -= 10; // Climax top
      else score += 10;                        // Climax bottom
   }

   // Declining volume in trend = weakening
   if(volumes[0] < volumes[1] && volumes[1] < volumes[2]) {
      score *= 0.7; // Reduce conviction
   }

   return MathMax(-100, MathMin(100, score));
}

//=====================================================================
//=== 🔥 MAHORAGA ADAPTATION SYSTEM =================================
//=====================================================================
void MahoragaAdapt()
{
   // Calculate rolling win rate from last 20 trades
   int window = 20;
   int wins = 0, total = 0;
   int start = MathMax(0, g_historyCount - window);
   for(int i = start; i < g_historyCount; i++) {
      total++;
      if(g_history[i].profit > 0) wins++;
   }

   if(total < 5) {
      // Not enough data yet - use LEARNED regime-specific base (v3.0)
      int cr = (int)g_regime.current;
      g_adaptMinScore = g_learnedMinScore[cr];
      g_adaptTPRatio = g_learnedTPRatio[cr];
      g_adaptMinConfluence = InpMinConfluence;
      g_recentWinRate = 50.0;
      g_adaptPhase = 0;
      return;
   }

   g_recentWinRate = (double)wins / total * 100.0;
   
   // Get current spread for spread-based adaptation
   double ask = SymbolInfoDouble(g_symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(g_symbol, SYMBOL_BID);
   double spreadPts = (ask - bid) / g_point;

   // ======= MAHORAGA PHASES =======
   // v3.0: Use LEARNED per-regime base instead of fixed input params
   // This is the key: cross-generational learning feeds into intra-gen adaptation
   int prevPhase = g_adaptPhase;
   int cr = (int)g_regime.current;
   double baseMinScore = g_learnedMinScore[cr];  // LEARNED (was: InpMinScore)
   double baseTP = g_learnedTPRatio[cr];          // LEARNED (was: InpTP1_Ratio)

   if(g_recentWinRate >= 55) {
      // === PHASE 3: AGGRESSIVE (winning) ===
      g_adaptPhase = 3;
      g_adaptMinScore = MathMax(10, baseMinScore - 3);
      g_adaptMinConfluence = MathMax(2, InpMinConfluence - 1);
      g_adaptTPRatio = baseTP;
   }
   else if(g_recentWinRate >= 45) {
      // === PHASE 0: NORMAL ===
      g_adaptPhase = 0;
      g_adaptMinScore = baseMinScore;
      g_adaptMinConfluence = InpMinConfluence;
      g_adaptTPRatio = baseTP;
   }
   else if(g_recentWinRate >= 35) {
      // === PHASE 1: CAUTIOUS (losing a bit) ===
      g_adaptPhase = 1;
      g_adaptMinScore = baseMinScore + 3;
      g_adaptMinConfluence = InpMinConfluence;
      g_adaptTPRatio = MathMax(1.2, baseTP - 0.3); // Lower TP to close winners faster
   }
   else {
      // === PHASE 2: DEFENSIVE (losing badly) ===
      g_adaptPhase = 2;
      g_adaptMinScore = baseMinScore + 5;
      g_adaptMinConfluence = InpMinConfluence;
      g_adaptTPRatio = MathMax(1.2, baseTP - 0.5); // Even lower - close winners fast
   }

   // --- 🔥 MSSP: Mahoraga Smart Spread Penalty ---
   double atr_array[];
   ArraySetAsSeries(atr_array, true);
   double atrVal = 0;
   if(CopyBuffer(h_atr, 0, 0, 1, atr_array) > 0) atrVal = atr_array[0];

   if(atrVal > 0) {
      double spreadIntensity = (ask - bid) / atrVal;
      // Toleransi spread vs ATR - hanya blokir saat benar-benar tidak masuk akal
      if(spreadIntensity > 0.70) { 
         g_adaptMinScore = 999; // HARD BLOCK: Trade is a mathematical suicide
         if(g_isTester && TimeCurrent() % 86400 == 0) Print("🚫 SPREAD BLOCK: Standing down. Spread too wide for ATR.");
      }
   }

   // Cap TP ratio and MinScore
   if(g_adaptTPRatio > 3.5) g_adaptTPRatio = 3.5;
   if(g_adaptTPRatio < 1.5) g_adaptTPRatio = 1.5;
   if(g_adaptMinScore < 10 && g_adaptMinScore != 999) g_adaptMinScore = 10;
   
   // Log phase changes
   if(prevPhase != g_adaptPhase) {
      string phaseNames[] = {"NORMAL", "CAUTIOUS ⚠️", "DEFENSIVE 🛡️", "AGGRESSIVE 🔥"};
      Print("🔄 MAHORAGA Phase: ", phaseNames[g_adaptPhase],
            " | WR=", DoubleToString(g_recentWinRate,1), "%",
            " | MinScore=", DoubleToString(g_adaptMinScore,0),
            " | TP=", DoubleToString(g_adaptTPRatio,2),
            " | Confluence=", g_adaptMinConfluence);
   }
}

//=====================================================================
//=== SUB-SYSTEM 6: SELF-LEARNING ENGINE ==============================
//=====================================================================
void DetectMarketRegime()
{
   double adx[], atr[], bb_upper[], bb_lower[], bb_mid[];
   ArraySetAsSeries(adx, true); ArraySetAsSeries(atr, true);
   ArraySetAsSeries(bb_upper, true); ArraySetAsSeries(bb_lower, true);
   ArraySetAsSeries(bb_mid, true);

   CopyBuffer(h_adx, 0, 0, 5, adx);
   CopyBuffer(h_atr, 0, 0, 5, atr);
   CopyBuffer(h_bb, 1, 0, 5, bb_upper);
   CopyBuffer(h_bb, 2, 0, 5, bb_lower);
   CopyBuffer(h_bb, 0, 0, 5, bb_mid);

   if(ArraySize(adx) < 2 || ArraySize(bb_upper) < 2) {
      g_regime.current = REGIME_RANGING;
      return;
   }

   g_regime.adx_val = adx[0];
   g_regime.atr_val = atr[0];
   g_regime.bb_width = (bb_mid[0] > 0) ? (bb_upper[0] - bb_lower[0]) / bb_mid[0] * 100.0 : 0;

   // Classify
   // Balanced: 12 ADX is the 'Full Turbo' threshold for trend start
   if(adx[0] > 12 && g_regime.bb_width > 1.8)
      g_regime.current = REGIME_TRENDING;
   else if(g_regime.bb_width > 5.0 || g_regime.atr_val > atr[1] * 1.5)
      g_regime.current = REGIME_VOLATILE;
   else
      g_regime.current = REGIME_RANGING;
}

void UpdateLearning(TradeRecord &rec)
{
   // === FREEZE MODE: Skip all learning (use backtest weights as-is) ===
   if(!g_isTester && InpLiveLearning == LEARN_FREEZE) return;

   int r = rec.regime;
   if(r < 0 || r > 2) r = 0;
   bool win = (rec.profit > 0);
   int tradeDir = (rec.type == 0) ? 1 : -1;  // 0=buy→+1, 1=sell→-1

   // === v2.3: Track gen-level performance for OnDeinit meta-learning ===
   g_genTotal += 1.0;
   if(win) g_genWins += 1.0;
   g_genProfit += rec.profit;

   // === v3.0: Track per-regime gen-level performance for parameter learning ===
   g_regimeGenTotal[r] += 1.0;
   if(win) {
      g_regimeGenWins[r] += 1.0;
      g_regimeGenWinProfit[r] += rec.profit;
   } else {
      g_regimeGenLossAbs[r] += MathAbs(rec.profit);
   }

   // === v3.0: Track time block performance ===
   {
      MqlDateTime dtTrade;
      TimeToStruct(rec.time, dtTrade);
      int timeBlock = dtTrade.hour / 4;
      if(timeBlock >= 0 && timeBlock < 6) {
         g_timeTotal[timeBlock] += 1.0;
         if(win) g_timeWins[timeBlock] += 1.0;
      }
   }

   // --- Track losing streak ---
   if(win) {
      g_losingStreak = 0;
   } else {
      g_losingStreak++;
      if(g_losingStreak > g_maxLosingStreak) g_maxLosingStreak = g_losingStreak;
      if(g_losingStreak >= 5)
         Print("⚠️ Losing streak: ", g_losingStreak, " | Boosting learning rate!");
   }

   // === v2.2 DIRECTIONAL ACCURACY LEARNING ===
   // For each strategy with a meaningful opinion (abs score > 5):
   //   - Check if signal DIRECTION matched trade direction
   //   - "Correct" = (agreed with trade AND trade profited) OR (disagreed AND trade lost)
   //   - This properly rewards strategies that gave correct directional signals

   // --- SMC ---
   if(MathAbs(rec.score_smc) > 5) {
      bool agreed = (rec.score_smc * tradeDir > 0);
      bool correct = (agreed == win);
      g_dirTotal_smc[r] += 1.0;
      if(correct) g_dirCorrect_smc[r] += 1.0;
      g_total_smc[r] += 1.0;
      if(win) g_wins_smc[r] += 1.0;
      // v3.0: Use EFFECTIVE (inverted) signal for profit attribution
      bool effAgreed = ((rec.score_smc * g_strategyMult[0]) * tradeDir > 0);
      if(effAgreed) g_profitSum_smc[r] += rec.profit;
      else          g_profitSum_smc[r] -= rec.profit;
      g_profitCount_smc[r] += 1.0;
   }
   // --- Indicators ---
   if(MathAbs(rec.score_ind) > 5) {
      bool agreed = (rec.score_ind * tradeDir > 0);
      bool correct = (agreed == win);
      g_dirTotal_ind[r] += 1.0;
      if(correct) g_dirCorrect_ind[r] += 1.0;
      g_total_ind[r] += 1.0;
      if(win) g_wins_ind[r] += 1.0;
      bool effAgreed = ((rec.score_ind * g_strategyMult[1]) * tradeDir > 0);
      if(effAgreed) g_profitSum_ind[r] += rec.profit;
      else          g_profitSum_ind[r] -= rec.profit;
      g_profitCount_ind[r] += 1.0;
   }
   // --- Price Action ---
   if(MathAbs(rec.score_pat) > 5) {
      bool agreed = (rec.score_pat * tradeDir > 0);
      bool correct = (agreed == win);
      g_dirTotal_pat[r] += 1.0;
      if(correct) g_dirCorrect_pat[r] += 1.0;
      g_total_pat[r] += 1.0;
      if(win) g_wins_pat[r] += 1.0;
      bool effAgreed = ((rec.score_pat * g_strategyMult[2]) * tradeDir > 0);
      if(effAgreed) g_profitSum_pat[r] += rec.profit;
      else          g_profitSum_pat[r] -= rec.profit;
      g_profitCount_pat[r] += 1.0;
   }
   // --- MTF ---
   if(MathAbs(rec.score_mtf) > 5) {
      bool agreed = (rec.score_mtf * tradeDir > 0);
      bool correct = (agreed == win);
      g_dirTotal_mtf[r] += 1.0;
      if(correct) g_dirCorrect_mtf[r] += 1.0;
      g_total_mtf[r] += 1.0;
      if(win) g_wins_mtf[r] += 1.0;
      bool effAgreed = ((rec.score_mtf * g_strategyMult[3]) * tradeDir > 0);
      if(effAgreed) g_profitSum_mtf[r] += rec.profit;
      else          g_profitSum_mtf[r] -= rec.profit;
      g_profitCount_mtf[r] += 1.0;
   }
   // --- Volume ---
   if(MathAbs(rec.score_vol) > 5) {
      bool agreed = (rec.score_vol * tradeDir > 0);
      bool correct = (agreed == win);
      g_dirTotal_vol[r] += 1.0;
      if(correct) g_dirCorrect_vol[r] += 1.0;
      g_total_vol[r] += 1.0;
      if(win) g_wins_vol[r] += 1.0;
      bool effAgreed = ((rec.score_vol * g_strategyMult[4]) * tradeDir > 0);
      if(effAgreed) g_profitSum_vol[r] += rec.profit;
      else          g_profitSum_vol[r] -= rec.profit;
      g_profitCount_vol[r] += 1.0;
   }

   // Recompute weights using directional accuracy + profit-weighted softmax
   RecalculateWeights();
}

void RecalculateWeights()
{
   int cr = (int)g_regime.current;

   // === v2.2: THREE-COMPONENT EFFECTIVENESS SCORING ===
   // 1) Directional Accuracy (40%): Was the strategy's direction correct?
   //    This is the MOST important signal - a strategy that predicts direction well
   //    should get high weight regardless of trade win rate
   // 2) Win Rate (30%): Classic trade-level win/loss
   // 3) Profit Magnitude (30%): Average profit when this strategy participated

   double da_smc = SafeDirAccuracy(g_dirCorrect_smc, g_dirTotal_smc, cr);
   double da_ind = SafeDirAccuracy(g_dirCorrect_ind, g_dirTotal_ind, cr);
   double da_pat = SafeDirAccuracy(g_dirCorrect_pat, g_dirTotal_pat, cr);
   double da_mtf = SafeDirAccuracy(g_dirCorrect_mtf, g_dirTotal_mtf, cr);
   double da_vol = SafeDirAccuracy(g_dirCorrect_vol, g_dirTotal_vol, cr);

   double wr_smc = SafeWinRate(g_wins_smc, g_total_smc, cr);
   double wr_ind = SafeWinRate(g_wins_ind, g_total_ind, cr);
   double wr_pat = SafeWinRate(g_wins_pat, g_total_pat, cr);
   double wr_mtf = SafeWinRate(g_wins_mtf, g_total_mtf, cr);
   double wr_vol = SafeWinRate(g_wins_vol, g_total_vol, cr);

   double pm_smc = ProfitMagnitude(g_profitSum_smc, g_profitCount_smc, cr);
   double pm_ind = ProfitMagnitude(g_profitSum_ind, g_profitCount_ind, cr);
   double pm_pat = ProfitMagnitude(g_profitSum_pat, g_profitCount_pat, cr);
   double pm_mtf = ProfitMagnitude(g_profitSum_mtf, g_profitCount_mtf, cr);
   double pm_vol = ProfitMagnitude(g_profitSum_vol, g_profitCount_vol, cr);

   // Combined effectiveness = 40% directional accuracy + 30% win rate + 30% profit magnitude
   double eff_smc = da_smc * 0.40 + wr_smc * 0.30 + pm_smc * 0.30;
   double eff_ind = da_ind * 0.40 + wr_ind * 0.30 + pm_ind * 0.30;
   double eff_pat = da_pat * 0.40 + wr_pat * 0.30 + pm_pat * 0.30;
   double eff_mtf = da_mtf * 0.40 + wr_mtf * 0.30 + pm_mtf * 0.30;
   double eff_vol = da_vol * 0.40 + wr_vol * 0.30 + pm_vol * 0.30;

   // === v3.3: More lenient penalty/bonus thresholds ===
   // PENALTY: Strategies with DA below 43% get penalized (was 45%)
   // This creates differentiation but isn't too harsh
   if(da_smc < 0.43 && g_dirTotal_smc[cr] >= 5) eff_smc *= 0.6;  // was 0.5
   if(da_ind < 0.43 && g_dirTotal_ind[cr] >= 5) eff_ind *= 0.6;
   if(da_pat < 0.43 && g_dirTotal_pat[cr] >= 5) eff_pat *= 0.6;
   if(da_mtf < 0.43 && g_dirTotal_mtf[cr] >= 5) eff_mtf *= 0.6;
   if(da_vol < 0.43 && g_dirTotal_vol[cr] >= 5) eff_vol *= 0.6;

   // === BONUS: Strategies with DA above 57% get boosted (was 60%) ===
   if(da_smc > 0.57 && g_dirTotal_smc[cr] >= 5) eff_smc *= 1.4;  // was 1.5
   if(da_ind > 0.57 && g_dirTotal_ind[cr] >= 5) eff_ind *= 1.4;
   if(da_pat > 0.57 && g_dirTotal_pat[cr] >= 5) eff_pat *= 1.4;
   if(da_mtf > 0.57 && g_dirTotal_mtf[cr] >= 5) eff_mtf *= 1.4;
   if(da_vol > 0.57 && g_dirTotal_vol[cr] >= 5) eff_vol *= 1.4;

   // Softmax with aggressive temperature for sharper differentiation
   // Start at temp=4.0 (was 2.0), grow faster per generation
   double temp = 4.0 + MathMin((double)g_generation * 1.5, 10.0);
   double e_smc = MathExp(eff_smc * temp);
   double e_ind = MathExp(eff_ind * temp);
   double e_pat = MathExp(eff_pat * temp);
   double e_mtf = MathExp(eff_mtf * temp);
   double e_vol = MathExp(eff_vol * temp);
   double total = e_smc + e_ind + e_pat + e_mtf + e_vol;

   if(total > 0) {
      // === v2.3: GENERATION-SCALED LEARNING RATE ===
      // KEY FIX for PF oscillation: Later generations should do FINE-TUNING, not radical changes.
      // Gen 1 = full exploration. Gen 4 = half rate. Gen 9 = one-third rate.
      // This prevents the "butterfly effect" where aggressive mid-backtest learning
      // destroys good cross-generation weights.
      double lr = InpLearningRate;
      double genScale = 1.0 / (1.0 + 0.3 * MathMax(0, g_generation - 1));  // Gen1=1.0, Gen2=0.77, Gen4=0.53, Gen10=0.27
      lr *= genScale;

      // === LIVE CONSERVATIVE MODE: Slower learning to protect backtest weights ===
      if(!g_isTester && InpLiveLearning == LEARN_CONSERVATIVE) {
         lr = InpLearningRate * 0.25;
      }

      // Losing streak boost (BUT scaled by generation too)
      if(g_losingStreak >= 8) lr *= 3.0;
      else if(g_losingStreak >= 5)  lr *= 2.0;
      else if(g_losingStreak >= 3)  lr *= 1.3;
      if(lr > 0.5) lr = 0.5;  // Hard cap (was 0.7)
      
      g_regimeWeights[cr].w_smc       = g_regimeWeights[cr].w_smc       * (1-lr) + (e_smc/total) * lr;
      g_regimeWeights[cr].w_indicator = g_regimeWeights[cr].w_indicator  * (1-lr) + (e_ind/total) * lr;
      g_regimeWeights[cr].w_pattern   = g_regimeWeights[cr].w_pattern    * (1-lr) + (e_pat/total) * lr;
      g_regimeWeights[cr].w_mtf       = g_regimeWeights[cr].w_mtf        * (1-lr) + (e_mtf/total) * lr;
      g_regimeWeights[cr].w_volume    = g_regimeWeights[cr].w_volume     * (1-lr) + (e_vol/total) * lr;

      // Re-normalize to sum = 1
      double wsum = g_regimeWeights[cr].w_smc + g_regimeWeights[cr].w_indicator + g_regimeWeights[cr].w_pattern
                  + g_regimeWeights[cr].w_mtf + g_regimeWeights[cr].w_volume;
      if(wsum > 0) {
         g_regimeWeights[cr].w_smc       /= wsum;
         g_regimeWeights[cr].w_indicator /= wsum;
         g_regimeWeights[cr].w_pattern   /= wsum;
         g_regimeWeights[cr].w_mtf       /= wsum;
         g_regimeWeights[cr].w_volume    /= wsum;
      }
   }

   // Enforce minimum weight (v3.0: lowered to 1% — allow near-total disabling)
   double minW = 0.01;
   if(g_regimeWeights[cr].w_smc < minW)       g_regimeWeights[cr].w_smc = minW;
   if(g_regimeWeights[cr].w_indicator < minW) g_regimeWeights[cr].w_indicator = minW;
   if(g_regimeWeights[cr].w_pattern < minW)   g_regimeWeights[cr].w_pattern = minW;
   if(g_regimeWeights[cr].w_mtf < minW)       g_regimeWeights[cr].w_mtf = minW;
   if(g_regimeWeights[cr].w_volume < minW)    g_regimeWeights[cr].w_volume = minW;

   // Final normalize
   double wsum2 = g_regimeWeights[cr].w_smc + g_regimeWeights[cr].w_indicator + g_regimeWeights[cr].w_pattern
                 + g_regimeWeights[cr].w_mtf + g_regimeWeights[cr].w_volume;
   g_regimeWeights[cr].w_smc       /= wsum2;
   g_regimeWeights[cr].w_indicator /= wsum2;
   g_regimeWeights[cr].w_pattern   /= wsum2;
   g_regimeWeights[cr].w_mtf       /= wsum2;
   g_regimeWeights[cr].w_volume    /= wsum2;

   // === LOG WEIGHT CHANGES (every 10th trade for debugging) ===
   if(g_historyCount % 10 == 0 && g_historyCount > 0) {
      PrintFormat("📊 Gen#%d T#%d Regime:%s W:[%.2f/%.2f/%.2f/%.2f/%.2f] DA:[%.0f%%/%.0f%%/%.0f%%/%.0f%%/%.0f%%]",
         g_generation, g_historyCount, EnumToString(g_regime.current),
         g_regimeWeights[cr].w_smc, g_regimeWeights[cr].w_indicator,
         g_regimeWeights[cr].w_pattern, g_regimeWeights[cr].w_mtf, g_regimeWeights[cr].w_volume,
         da_smc*100, da_ind*100, da_pat*100, da_mtf*100, da_vol*100);
   }
}

// === v2.4: CONTINUOUS LEARNING ===
// Learn from EVERY bar, not just trade bars. This provides 50-100x more data
// and breaks the self-reinforcing fixed point where same weights → same trades → same learning.
// On each bar: store scores in circular buffer.
// 15 bars later: check if prediction direction was correct vs actual price movement.
void ContinuousLearning()
{
   // Store current scores in the circular buffer
   int idx = g_barBufferIdx % BAR_BUFFER_SIZE;
   g_barBuffer[idx].smc = g_scores.smc;
   g_barBuffer[idx].ind = g_scores.indicator;
   g_barBuffer[idx].pat = g_scores.pattern;
   g_barBuffer[idx].mtf = g_scores.mtf;
   g_barBuffer[idx].vol = g_scores.volume;
   g_barBuffer[idx].close_price = iClose(g_symbol, Period(), 0);
   g_barBuffer[idx].regime = (int)g_regime.current;
   g_barBuffer[idx].valid = true;
   g_barBufferIdx++;
   g_barBufferCount++;

   // Evaluate what was predicted 15 bars ago
   int lookback = 15;
   if(g_barBufferCount < lookback + 1) return;  // Not enough bars yet

   int evalIdx = (g_barBufferIdx - lookback) % BAR_BUFFER_SIZE;
   if(evalIdx < 0) evalIdx += BAR_BUFFER_SIZE;
   if(!g_barBuffer[evalIdx].valid) return;

   double currentPrice = iClose(g_symbol, Period(), 0);
   double pastPrice = g_barBuffer[evalIdx].close_price;
   if(pastPrice == 0) return;

   double priceChange = currentPrice - pastPrice;
   // Need meaningful movement (at least 0.5 ATR) to count
   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(h_atr, 0, 0, 1, atr) < 1) return;
   if(MathAbs(priceChange) < atr[0] * 0.3) return;  // Skip noise

   int actualDir = (priceChange > 0) ? 1 : -1;
   int r = g_barBuffer[evalIdx].regime;
   if(r < 0 || r > 2) r = 0;

   // v3.2 CRITICAL FIX: DO NOT update DA counters from bar-level learning
   // Problem: Even 0.05 weight × 10k bars = 5000 samples over 10 gens
   // This floods trade-based DA (13 samples) → strategy inversion NEVER triggers
   // Solution: Bar learning only trains WEIGHTS, not DA (DA = trade-only for inversion)
   
   // REMOVED: All g_dirCorrect/g_dirTotal updates from continuous learning
   // Bar learning now just accumulates for periodic weight recalc without corrupting DA

   g_contLearnEvals++;

   // Recalculate weights every 50 continuous evaluations
   // This uses EXISTING DA data (from trades only) to recompute weights
   if(g_contLearnEvals % 50 == 0) {
      RecalculateWeights();
      if(g_isTester && g_contLearnEvals % 200 == 0) {
         int cr = (int)g_regime.current;
         PrintFormat("📚 CL#%d Regime:%s W:[%.2f/%.2f/%.2f/%.2f/%.2f]",
            g_contLearnEvals, EnumToString(g_regime.current),
            g_regimeWeights[cr].w_smc, g_regimeWeights[cr].w_indicator,
            g_regimeWeights[cr].w_pattern, g_regimeWeights[cr].w_mtf, g_regimeWeights[cr].w_volume);
      }
   }
}

// === v3.0: STRATEGY INVERSION ===
// If a strategy's raw directional accuracy is consistently below 40% (with enough data),
// its signal is INVERTED. A predictor that's wrong 65% of the time is actually a GOOD
// predictor — you just need to flip the sign.
// This is computed once per generation start (in OnInit after LoadWeights).
void ComputeStrategyInversion()
{
   // Reset all to normal
   for(int s=0; s<5; s++) g_strategyMult[s] = 1;
   
   // Aggregate DA across all regimes for each strategy
   double totalCorrect[5], totalN[5];
   ArrayInitialize(totalCorrect, 0);
   ArrayInitialize(totalN, 0);
   
   for(int r=0; r<3; r++) {
      totalCorrect[0] += g_dirCorrect_smc[r]; totalN[0] += g_dirTotal_smc[r];
      totalCorrect[1] += g_dirCorrect_ind[r]; totalN[1] += g_dirTotal_ind[r];
      totalCorrect[2] += g_dirCorrect_pat[r]; totalN[2] += g_dirTotal_pat[r];
      totalCorrect[3] += g_dirCorrect_mtf[r]; totalN[3] += g_dirTotal_mtf[r];
      totalCorrect[4] += g_dirCorrect_vol[r]; totalN[4] += g_dirTotal_vol[r];
   }
   
   for(int s=0; s<5; s++) {
      if(totalN[s] >= 15) {  // Need sufficient data
         double da = totalCorrect[s] / totalN[s];
         // v3.2: Easier inversion (was < 0.40, now < 0.45)
         // If strategy is more wrong than right, flip it
         if(da < 0.45) {
            g_strategyMult[s] = -1;
            string sName;
            switch(s) {
               case 0: sName = "SMC"; break;
               case 1: sName = "IND"; break;
               case 2: sName = "PAT"; break;
               case 3: sName = "MTF"; break;
               default: sName = "VOL"; break;
            }
            PrintFormat("🔄 Strategy %s INVERTED: DA=%.1f%% (%d samples) — flipping signal",
               sName, da*100, (int)totalN[s]);
         }
      }
   }
}

// === v2.2: DIRECTIONAL ACCURACY ===
// How often does this strategy's signal direction match the actual market outcome?
// This is a MUCH better metric than trade-level win rate because:
//   - Win rate conflates all strategies (they all participated in the same trade)
//   - Dir. accuracy isolates each strategy's predictive power
double SafeDirAccuracy(double &correct[], double &totals[], int regime)
{
   double da_regime = 0.50;  // Default 50% (coin flip = no signal)
   double da_all = 0.50;

   if(totals[regime] >= 3) da_regime = correct[regime] / totals[regime];

   double totalAll = 0, correctAll = 0;
   for(int i=0; i<3; i++) { totalAll += totals[i]; correctAll += correct[i]; }
   if(totalAll >= 3) da_all = correctAll / totalAll;

   return da_regime * 0.7 + da_all * 0.3;
}

double SafeWinRate(double &wins[], double &totals[], int regime)
{
   // Blend: 70% current regime, 30% overall
   double wr_regime = 0.5; // default 50%
   double wr_all = 0.5;

   // Lower threshold from 5 to 3 for faster initial learning
   if(totals[regime] >= 3) wr_regime = wins[regime] / totals[regime];

   double totalAll = 0, winsAll = 0;
   for(int i=0; i<3; i++) { totalAll += totals[i]; winsAll += wins[i]; }
   if(totalAll >= 3) wr_all = winsAll / totalAll;

   return wr_regime * 0.7 + wr_all * 0.3;
}

// Profit magnitude: average profit per trade, normalized to 0-1 scale
double ProfitMagnitude(double &profitSums[], double &profitCounts[], int regime)
{
   double pm_regime = 0.0;
   double pm_all = 0.0;

   if(profitCounts[regime] >= 3)
      pm_regime = profitSums[regime] / profitCounts[regime];

   double totalCount = 0, totalSum = 0;
   for(int i=0; i<3; i++) { totalCount += profitCounts[i]; totalSum += profitSums[i]; }
   if(totalCount >= 3) pm_all = totalSum / totalCount;

   double avgProfit = pm_regime * 0.7 + pm_all * 0.3;

   // Normalize to 0-1 range using sigmoid
   // Positive profit -> score > 0.5, negative -> score < 0.5
   return 1.0 / (1.0 + MathExp(-avgProfit * 0.01));
}

//=== COMPOSITE SIGNAL =================================================
double ComputeComposite(int direction)
{
   // direction: 1=buy, -1=sell
   // v3.0: Apply strategy inversion multipliers
   // If a strategy is consistently wrong (DA<40%), its signal is INVERTED
   double s_smc = g_scores.smc       * direction * g_strategyMult[0];
   double s_ind = g_scores.indicator * direction * g_strategyMult[1];
   double s_pat = g_scores.pattern   * direction * g_strategyMult[2];
   double s_mtf = g_scores.mtf       * direction * g_strategyMult[3];
   double s_vol = g_scores.volume    * direction * g_strategyMult[4];

   int cr = (int)g_regime.current;

   // === v2.2: USE ALL SCORES (positive AND negative) ===
   // Weights sum to 1.0, so this is a proper weighted average.
   // Negative signals from bad strategies REDUCE the composite.
   // A high-weight strategy giving a negative signal = strong reduction.
   // A low-weight strategy giving a negative signal = small reduction.
   // THIS is how learned weights actually affect trading decisions.
   double weighted = s_smc * g_regimeWeights[cr].w_smc
                   + s_ind * g_regimeWeights[cr].w_indicator
                   + s_pat * g_regimeWeights[cr].w_pattern
                   + s_mtf * g_regimeWeights[cr].w_mtf
                   + s_vol * g_regimeWeights[cr].w_volume;

   // Conviction: count how many strategies agree vs disagree
   int agreeing = 0;
   int disagreeing = 0;
   if(s_smc > 5) agreeing++; else if(s_smc < -5) disagreeing++;
   if(s_ind > 5) agreeing++; else if(s_ind < -5) disagreeing++;
   if(s_pat > 5) agreeing++; else if(s_pat < -5) disagreeing++;
   if(s_mtf > 5) agreeing++; else if(s_mtf < -5) disagreeing++;
   if(s_vol > 3) agreeing++; else if(s_vol < -3) disagreeing++;

   // Strong disagreement = reduce score
   if(disagreeing >= 3) weighted *= 0.4;       // Majority disagree = strong penalty
   else if(agreeing <= 1) weighted *= 0.5;     // Only 1 agrees = halve
   else if(agreeing >= 4) weighted *= 1.2;     // 4+ agree = bonus

   // Regime-based adjustment
   if(g_regime.current == REGIME_TRENDING) weighted *= 1.1;
   else if(g_regime.current == REGIME_VOLATILE) weighted *= 0.9;

   return MathMin(100, MathMax(0, weighted));
}

int CountConfluence(int direction)
{
   // === v3.0: WEIGHT-SCALED CONFLUENCE WITH INVERSION ===
   // Strategies with very low weight (< 0.10) don't count toward confluence.
   // Strategy inversion flips the signal direction before checking agreement.
   int count = 0;
   int cr = (int)g_regime.current;
   double minVoteWeight = 0.10;  // Need at least 10% weight to "vote"

   if(g_scores.smc       * direction * g_strategyMult[0] > 5 && g_regimeWeights[cr].w_smc >= minVoteWeight) count++;
   if(g_scores.indicator * direction * g_strategyMult[1] > 5 && g_regimeWeights[cr].w_indicator >= minVoteWeight) count++;
   if(g_scores.pattern   * direction * g_strategyMult[2] > 5 && g_regimeWeights[cr].w_pattern >= minVoteWeight) count++;
   if(g_scores.mtf       * direction * g_strategyMult[3] > 5 && g_regimeWeights[cr].w_mtf >= minVoteWeight) count++;
   if(g_scores.volume    * direction * g_strategyMult[4] > 3 && g_regimeWeights[cr].w_volume >= minVoteWeight) count++;
   return count;
}

//=== STUDY MODE =======================================================
void RunStudyMode()
{
   g_studyBar++;

   int totalBars = Bars(g_symbol, Period());
   if(g_studyBar >= InpStudyBars || g_studyBar >= totalBars - InpLookAhead - 10) {
      g_studyDone = true;
      SaveWeights(); 
      int cr = (int)g_regime.current;
      Print("📚 STUDY COMPLETE after ", g_studyBar, " bars. Weights optimized and saved.");
      PrintFormat("📊 Final Weights (%s): SMC=%.3f | IND=%.3f | PAT=%.3f | MTF=%.3f | VOL=%.3f",
            EnumToString(g_regime.current),
            g_regimeWeights[cr].w_smc, g_regimeWeights[cr].w_indicator,
            g_regimeWeights[cr].w_pattern, g_regimeWeights[cr].w_mtf, g_regimeWeights[cr].w_volume);
      return;
   }

   // Look ahead to validate predictions
   double futureClose = iClose(g_symbol, Period(), 0);
   double pastClose   = iClose(g_symbol, Period(), InpLookAhead);
   if(pastClose == 0) return;

   double change = futureClose - pastClose;
   int actualDir = (change > 0) ? 1 : -1;

   // Create virtual trade record
   TradeRecord rec;
   rec.time = TimeCurrent();
   rec.type = (actualDir == 1) ? 0 : 1;
   rec.score_smc = g_scores.smc;
   rec.score_ind = g_scores.indicator;
   rec.score_pat = g_scores.pattern;
   rec.score_mtf = g_scores.mtf;
   rec.score_vol = g_scores.volume;
   rec.regime = (int)g_regime.current;

   // Check if each strategy predicted correctly
   bool smcCorrect = (g_scores.smc * actualDir > 0);
   bool indCorrect = (g_scores.indicator * actualDir > 0);
   bool patCorrect = (g_scores.pattern * actualDir > 0);
   bool mtfCorrect = (g_scores.mtf * actualDir > 0);
   bool volCorrect = (g_scores.volume * actualDir > 0);

   rec.profit = smcCorrect ? 1 : -1; // symbolic

   g_historyCount++;
   ArrayResize(g_history, g_historyCount);
   g_history[g_historyCount-1] = rec;

   // Update per-strategy accuracy + directional accuracy
   int rg = rec.regime;
   if(MathAbs(rec.score_smc)>5) {
      g_total_smc[rg]++; if(smcCorrect) g_wins_smc[rg]++;
      g_dirTotal_smc[rg]++; if(smcCorrect) g_dirCorrect_smc[rg]++;
   }
   if(MathAbs(rec.score_ind)>5) {
      g_total_ind[rg]++; if(indCorrect) g_wins_ind[rg]++;
      g_dirTotal_ind[rg]++; if(indCorrect) g_dirCorrect_ind[rg]++;
   }
   if(MathAbs(rec.score_pat)>5) {
      g_total_pat[rg]++; if(patCorrect) g_wins_pat[rg]++;
      g_dirTotal_pat[rg]++; if(patCorrect) g_dirCorrect_pat[rg]++;
   }
   if(MathAbs(rec.score_mtf)>5) {
      g_total_mtf[rg]++; if(mtfCorrect) g_wins_mtf[rg]++;
      g_dirTotal_mtf[rg]++; if(mtfCorrect) g_dirCorrect_mtf[rg]++;
   }
   if(MathAbs(rec.score_vol)>5) {
      g_total_vol[rg]++; if(volCorrect) g_wins_vol[rg]++;
      g_dirTotal_vol[rg]++; if(volCorrect) g_dirCorrect_vol[rg]++;
   }

   RecalculateWeights();

   if(g_studyBar % 100 == 0) {
      int cr = (int)g_regime.current;
      Print("📚 Study progress: ", g_studyBar, "/", InpStudyBars,
            " | Regime: ", EnumToString(g_regime.current),
            " | W: ", DoubleToString(g_regimeWeights[cr].w_smc,2), "/",
            DoubleToString(g_regimeWeights[cr].w_indicator,2), "/",
            DoubleToString(g_regimeWeights[cr].w_pattern,2), "/",
            DoubleToString(g_regimeWeights[cr].w_mtf,2), "/",
            DoubleToString(g_regimeWeights[cr].w_volume,2));
   }
}

//=====================================================================
//=== TRADE EXECUTION & RISK MANAGEMENT ===============================
//=====================================================================
void ExecuteTrade(ENUM_ORDER_TYPE type, double score)
{
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED) || !TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) {
      Print("❌ AutoTrading disabled!");
      return;
   }

   double ask = SymbolInfoDouble(g_symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(g_symbol, SYMBOL_BID);
   double price = (type == ORDER_TYPE_BUY) ? ask : bid;
   double spreadDist = (ask - bid); // Spread in price terms

   // --- Smart Spread Filter: skip if spread is too large relative to SL ---
   double atr[];
   ArraySetAsSeries(atr, true);
   CopyBuffer(h_atr, 0, 0, 3, atr);
   double atrVal = (ArraySize(atr) > 0) ? atr[0] : 100 * g_point;
   double slDist = atrVal * 1.8; // Tighter SL for M5 (1.8x ATR)

   // --- ANTI-SPREAD PROTECTION ---
   double spreadFloor = (ask - bid) * 2.5;
   if(slDist < spreadFloor) {
      slDist = spreadFloor;
   }

   // Clamp SL distance
   double minSL = 200 * g_point;
   double maxSL = 1500 * g_point; 
   if(slDist < minSL) slDist = minSL;
   if(slDist > maxSL) slDist = maxSL;

   // Skip trade if spread > 50% of SL
   if(spreadDist > slDist * 0.5) {
      PrintFormat("🚫 Trade skipped: spread (%.0f pts) > 50%% of SL (%.0f pts)",
         spreadDist/g_point, slDist/g_point);
      return;
   }

   int stopLevel = (int)SymbolInfoInteger(g_symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = (stopLevel + 10) * g_point;
   if(slDist < minDist) slDist = minDist;

   // --- SL / TP (Mahoraga adaptive) ---
   double tpDist = slDist * g_adaptTPRatio;
   double sl, tp;
   if(type == ORDER_TYPE_BUY) {
      sl = price - slDist;
      tp = price + tpDist;
   } else {
      sl = price + slDist;
      tp = price - tpDist;
   }

   // --- Dynamic Lot Sizing ---
   double lotSize = CalculateLotSize(slDist);

   // --- Normalize ---
   sl = NormalizeDouble(sl, g_digits);
   tp = NormalizeDouble(tp, g_digits);
   price = NormalizeDouble(price, g_digits);

   // --- Send Order ---
   MqlTradeRequest request;
   MqlTradeResult result;
   ZeroMemory(request); ZeroMemory(result);

   request.action   = TRADE_ACTION_DEAL;
   request.symbol   = g_symbol;
   request.volume   = lotSize;
   request.type     = type;
   request.price    = price;
   request.sl       = sl;
   request.tp       = tp;
   request.deviation = 20;
   request.magic    = InpMagicNumber;
    request.comment  = StringFormat("%.0f|%.0f|%.0f|%.0f|%.0f|%d",
                        g_scores.smc, g_scores.indicator, g_scores.pattern, 
                        g_scores.mtf, g_scores.volume, (int)g_regime.current);
   request.type_filling = ORDER_FILLING_IOC;

   if(!OrderSend(request, result)) {
      if(result.retcode == TRADE_RETCODE_INVALID_FILL) {
         request.type_filling = ORDER_FILLING_FOK;
         if(!OrderSend(request, result)) {
            Print("❌ Trade failed (FOK). Code: ", result.retcode);
            return;
         }
      } else {
         Print("❌ Trade failed. Code: ", result.retcode);
         return;
      }
   }

   if(result.retcode == TRADE_RETCODE_DONE) {
      PrintFormat("✅ %s executed | Lot: %.2f | Score: %.0f | Regime: %s | SL: %.5f | TP: %.5f",
         (type==ORDER_TYPE_BUY?"BUY":"SELL"), lotSize, score,
         EnumToString(g_regime.current), sl, tp);
   }
}

double CalculateLotSize(double slDist)
{
   double equity    = AccountInfoDouble(ACCOUNT_EQUITY);

   // --- EQUITY LOCK: Cap lot growth at 2x starting equity ---
   double maxEquityForLots = g_startEquity * 2.0;
   double effectiveEquity  = MathMin(equity, maxEquityForLots);

   // Adaptive risk based on phase and streaks
    double riskPct = InpRiskPercent;
    if(g_losingStreak >= 8 || g_adaptPhase == 2) riskPct *= 0.5; 
    if(g_adaptPhase == 1) riskPct *= 0.85;

   // 🧬 CONFIDENCE GATE: Reduce lot in early generations when learning is sparse
   if(g_generation <= 1) riskPct *= 0.5;       // Gen 1: Half risk (learning phase)
   else if(g_generation <= 2) riskPct *= 0.75;  // Gen 2: 75% risk
   // Gen 3+: Full risk (EA has enough data)

   double riskMoney = effectiveEquity * riskPct / 100.0;

   double tickVal   = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSz    = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickVal <= 0 || tickSz <= 0) return InpMinLot;

   double slTicks   = slDist / tickSz;
   double lotSize   = riskMoney / (slTicks * tickVal);

   double lotStep   = SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_STEP);
   lotSize = MathFloor(lotSize / lotStep) * lotStep;
   lotSize = MathMax(InpMinLot, MathMin(InpMaxLot, lotSize));

   return NormalizeDouble(lotSize, 2);
}

//=====================================================================
//=== TRADE MANAGEMENT ================================================
//=====================================================================
void ManageOpenPositions()
{
   for(int i = PositionsTotal()-1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionGetString(POSITION_SYMBOL) != g_symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double curPrice  = PositionGetDouble(POSITION_PRICE_CURRENT);
      double sl        = PositionGetDouble(POSITION_SL);
      double tp        = PositionGetDouble(POSITION_TP);
      long   type      = PositionGetInteger(POSITION_TYPE);
      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);

      // --- Minimum hold time: skip management if position too young ---
      int holdMinutes = (int)((TimeCurrent() - openTime) / 60);
      if(holdMinutes < InpMinHoldMinutes) continue; 

      int stopLevel = (int)SymbolInfoInteger(g_symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double minDist = (stopLevel + 10) * g_point;

      // --- Get ATR for dynamic management ---
      double atr_array[];
      ArraySetAsSeries(atr_array, true);
      double atrVal = 0;
      if(CopyBuffer(h_atr, 0, 0, 1, atr_array) > 0) atrVal = atr_array[0];
      if(atrVal <= 0) atrVal = 500 * g_point;

      // --- DYNAMIC TRADE MANAGEMENT (ATR-Based) ---
      double bTrigger = atrVal * 1.5;   // BEP trigger: 1.5x ATR
      double tDistance = atrVal * 2.5;   // Trailing: 2.5x ATR

      // Give slightly more room in trending markets
      if(g_structure.h1_trend != STRUCT_NONE && g_structure.h4_trend != STRUCT_NONE
         && g_structure.h1_trend == g_structure.h4_trend) {
         tDistance *= 1.3;
      }

      double posVol = PositionGetDouble(POSITION_VOLUME);
      double tpReach = MathAbs(tp - openPrice) * 0.5; // 50% of TP distance

      // Check if already partial-closed
      bool alreadyPartial = false;
      for(int j=0; j<g_partialClosedCnt; j++)
         if(g_partialClosed[j] == ticket) { alreadyPartial = true; break; }

      if(type == POSITION_TYPE_BUY) {
         double profit = (curPrice - openPrice);

         // --- Partial close at 50% TP (lock profit early) ---
         if(!alreadyPartial && InpPartialClose > 0 && profit >= tpReach && tpReach > 0 && posVol > InpMinLot) {
            double closeVol = NormalizeDouble(posVol * InpPartialClose / 100.0, 2);
            double lotStep2 = SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_STEP);
            closeVol = MathFloor(closeVol / lotStep2) * lotStep2;
            if(closeVol >= InpMinLot && (posVol - closeVol) >= InpMinLot) {
               PartialClose(ticket, closeVol);
               g_partialClosedCnt++;
               ArrayResize(g_partialClosed, g_partialClosedCnt);
               g_partialClosed[g_partialClosedCnt-1] = ticket;
            }
         }

         // --- Breakeven ---
         if(profit >= bTrigger && sl < openPrice) {
            double newSL = openPrice + (atrVal * 0.15);
            if(newSL > sl + minDist) ModifySL(ticket, newSL);
         }
         // --- Trailing stop ---
         if(profit >= tDistance) {
            double proposedSL = curPrice - tDistance;
            if(proposedSL > sl + (atrVal * 0.3)) ModifySL(ticket, proposedSL);
         }
      }
      else if(type == POSITION_TYPE_SELL) {
         double profit = (openPrice - curPrice);

         // --- Partial close at 50% TP ---
         if(!alreadyPartial && InpPartialClose > 0 && profit >= tpReach && tpReach > 0 && posVol > InpMinLot) {
            double closeVol = NormalizeDouble(posVol * InpPartialClose / 100.0, 2);
            double lotStep2 = SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_STEP);
            closeVol = MathFloor(closeVol / lotStep2) * lotStep2;
            if(closeVol >= InpMinLot && (posVol - closeVol) >= InpMinLot) {
               PartialClose(ticket, closeVol);
               g_partialClosedCnt++;
               ArrayResize(g_partialClosed, g_partialClosedCnt);
               g_partialClosed[g_partialClosedCnt-1] = ticket;
            }
         }

         // --- Breakeven ---
         if(profit >= bTrigger && (sl > openPrice || sl == 0)) {
            double newSL = openPrice - (atrVal * 0.15);
            if(newSL < sl - minDist || sl == 0) ModifySL(ticket, newSL);
         }
         // --- Trailing stop ---
         if(profit >= tDistance) {
            double proposedSL = curPrice + tDistance;
            if(proposedSL < sl - (atrVal * 0.3) || sl == 0) ModifySL(ticket, proposedSL);
         }
      }
   }
}

//=== ORDER HELPERS ====================================================
void ModifySL(ulong ticket, double newSL)
{
   if(!PositionSelectByTicket(ticket)) return;
   MqlTradeRequest req; MqlTradeResult res;
   ZeroMemory(req); ZeroMemory(res);
   req.action   = TRADE_ACTION_SLTP;
   req.symbol   = g_symbol;
   req.position = ticket;
   req.sl       = NormalizeDouble(newSL, g_digits);
   req.tp       = PositionGetDouble(POSITION_TP);
   req.magic    = InpMagicNumber;
   if(!OrderSend(req, res))
      Print("⚠️ SL modify failed #", ticket, " Err: ", GetLastError());
}

void PartialClose(ulong ticket, double vol)
{
   if(!PositionSelectByTicket(ticket)) return;
   MqlTradeRequest req; MqlTradeResult res;
   ZeroMemory(req); ZeroMemory(res);
   req.action   = TRADE_ACTION_DEAL;
   req.position = ticket;
   req.symbol   = g_symbol;
   req.volume   = vol;
   req.deviation = 20;
   req.magic    = InpMagicNumber;
   long posType = PositionGetInteger(POSITION_TYPE);
   if(posType == POSITION_TYPE_BUY) {
      req.type  = ORDER_TYPE_SELL;
      req.price = SymbolInfoDouble(g_symbol, SYMBOL_BID);
   } else {
      req.type  = ORDER_TYPE_BUY;
      req.price = SymbolInfoDouble(g_symbol, SYMBOL_ASK);
   }
   req.type_filling = ORDER_FILLING_IOC;
   if(!OrderSend(req, res)) {
      if(res.retcode == TRADE_RETCODE_INVALID_FILL) {
         req.type_filling = ORDER_FILLING_FOK;
         if(!OrderSend(req, res))
            Print("⚠️ Partial close failed. Code: ", res.retcode);
      }
   }
}

//=== UTILITY FUNCTIONS ================================================
int CountMyPositions()
{
   int count = 0;
   for(int i = PositionsTotal()-1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionGetString(POSITION_SYMBOL) == g_symbol &&
         PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         count++;
   }
   return count;
}

bool IsTradeAllowed()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return false;
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED)) return false;
   return true;
}

bool TimeFilter()
{
   if(g_isTester) return true; // No filter in tester
   MqlDateTime dt;
   TimeCurrent(dt);
   if(dt.hour < InpStartHour || dt.hour >= InpEndHour) return false;
   if(InpAvoidFriday && dt.day_of_week == 5 && dt.hour >= 18) return false;

   // === NEWS TIME AVOIDANCE ===
   if(InpAvoidNews) {
      // Avoid trading around known high-impact news hours
      // Check if current time is within InpNewsPadMinutes of news hours
      int curMinOfDay = dt.hour * 60 + dt.min;
      int news1Start  = InpNewsHour1 * 60 - InpNewsPadMinutes;
      int news1End    = InpNewsHour1 * 60 + InpNewsPadMinutes;
      int news2Start  = InpNewsHour2 * 60 - InpNewsPadMinutes;
      int news2End    = InpNewsHour2 * 60 + InpNewsPadMinutes;

      if((curMinOfDay >= news1Start && curMinOfDay <= news1End) ||
         (curMinOfDay >= news2Start && curMinOfDay <= news2End)) {
         return false; // Skip trading during news windows
      }

      // Also avoid Monday first hour (gaps) and Sunday open
      if(dt.day_of_week == 1 && dt.hour < 3) return false;
   }

   return true;
}

//=== DASHBOARD ========================================================
void UpdateDashboard()
{
   if(g_isTester) return; // Save performance in tester

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double ddPct = (g_peakEquity > 0) ? (g_peakEquity - equity)/g_peakEquity*100 : 0;

   // Compute overall stats
   int wins=0, losses=0;
   double totalProfit=0;
   int start = MathMax(0, g_historyCount - InpLearningWindow);
   for(int i=start; i < g_historyCount; i++) {
      if(g_history[i].profit > 0) { wins++; totalProfit += g_history[i].profit; }
      else losses++;
   }
   double winRate = (wins+losses > 0) ? (double)wins/(wins+losses)*100 : 0;

   string regimeStr = "RANGING";
   if(g_regime.current == REGIME_TRENDING) regimeStr = "TRENDING 📈";
   else if(g_regime.current == REGIME_VOLATILE) regimeStr = "VOLATILE ⚡";
   else regimeStr = "RANGING ↔️";

   string trendH4 = (g_structure.h4_trend==STRUCT_BULLISH?"🟢BULL":(g_structure.h4_trend==STRUCT_BEARISH?"🔴BEAR":"⚪NONE"));
   string trendH1 = (g_structure.h1_trend==STRUCT_BULLISH?"🟢BULL":(g_structure.h1_trend==STRUCT_BEARISH?"🔴BEAR":"⚪NONE"));

   string c = "";
   c += "╔═══════════════════════════════╗\n";
   c += "║  🧠 SELF-LEARNING EA v2.1    ║\n";
   c += "╠═══════════════════════════════╣\n";
   c += "║ Mode: " + (InpMode==MODE_STUDY?"📚 STUDY":"🔥 LIVE") + " | Gen #" + IntegerToString(g_generation) + "\n";
   c += "║ Learning: " + EnumToString(InpLiveLearning) + "\n";
   c += "║ Regime: " + regimeStr + "\n";
   c += "║ H4: " + trendH4 + " | H1: " + trendH1 + "\n";
   int cr = (int)g_regime.current;
   c += "╠═══ STRATEGY WEIGHTS (Active) ════╣\n";
   c += "║ SMC: " + DoubleToString(g_regimeWeights[cr].w_smc*100,1) + "%";
   c += " | IND: " + DoubleToString(g_regimeWeights[cr].w_indicator*100,1) + "%\n";
   c += "║ PAT: " + DoubleToString(g_regimeWeights[cr].w_pattern*100,1) + "%";
   c += " | MTF: " + DoubleToString(g_regimeWeights[cr].w_mtf*100,1) + "%\n";
   c += "║ VOL: " + DoubleToString(g_regimeWeights[cr].w_volume*100,1) + "%\n";
   c += "╠═══ LIVE SCORES ═════════════╣\n";
   c += "║ SMC: " + DoubleToString(g_scores.smc,0);
   c += " | IND: " + DoubleToString(g_scores.indicator,0);
   c += " | PAT: " + DoubleToString(g_scores.pattern,0) + "\n";
   c += "║ MTF: " + DoubleToString(g_scores.mtf,0);
   c += " | VOL: " + DoubleToString(g_scores.volume,0) + "\n";
   c += "╠═══ PERFORMANCE ═════════════╣\n";
   c += "║ Trades: " + IntegerToString(g_historyCount);
   c += " | WR: " + DoubleToString(winRate,1) + "%\n";
   c += "║ Equity: $" + DoubleToString(equity,2);
   c += " | DD: " + DoubleToString(ddPct,1) + "%\n";
   if(g_ddProtection) c += "║ ⛔ DRAWDOWN PROTECTION ACTIVE\n";
   c += "╠═══ POSITIONS ════════════════╣\n";

   int pos = CountMyPositions();
   c += "║ Open: " + IntegerToString(pos) + "/" + IntegerToString(InpMaxPositions) + "\n";

   for(int i=PositionsTotal()-1; i>=0; i--) {
      ulong t = PositionGetTicket(i);
      if(PositionGetString(POSITION_SYMBOL)==g_symbol && PositionGetInteger(POSITION_MAGIC)==InpMagicNumber) {
         double prof = PositionGetDouble(POSITION_PROFIT);
         string dir = (PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY)?"BUY":"SELL";
         c += "║ #" + IntegerToString((int)t) + " " + dir + " $" + DoubleToString(prof,2) + "\n";
      }
   }
   c += "╚═══════════════════════════════╝\n";

   Comment(c);
}
//+------------------------------------------------------------------+
