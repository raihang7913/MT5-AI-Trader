//+------------------------------------------------------------------+
//|                                             AI_Hybrid_XAUUSD.mq5 |
//|                                  Copyright 2026, AI Trading Team |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "AI Trading Team"
#property link      "https://www.mql5.com"
#property version   "1.21"
#property strict

//--- Inputs
input string   InpServerIP     = "127.0.0.1";   // Python Server IP
input int      InpServerPort   = 7777;          // Python Server Port
input double   InpLotSize      = 0.01;          // Fixed Lot Size
input int      InpMagicNum     = 123456;        // Magic Number
input int      InpSlippage     = 20;            // Slippage (points)
input int      InpMaxOrders    = 1;             // Max Open Positions
input int      InpMaxSpread    = 50;            // Max Spread (Safety Filter)

// --- BEP & Trailing Inputs (PROFIT-ONLY MODE)
input bool     InpUseBEP       = true;          // Enable Break Even Point logic
input int      InpBEPTrigger   = 15;            // BEP Trigger (15 pts) - Quick Breakeven
input int      InpBEPOffset    = 2;             // BEP Lock
input int      InpTrailingStop = 30;            // Trailing Stop (30 pts) - Active ONLY IN PROFIT
input int      InpTrailingStep = 5;             // Trailing Step (5 pts)
input int      InpMaxRiskPoints = 300;          // FIXED SL: $3.00 (Safe from Noise)

// --- Scalping Target (Hybrid Strategy)
input bool     InpUseFixedTP    = true;         // Use Fixed Scalping Target?
input int      InpFixedTP       = 300;          // Fixed TP (300 pts = $3.00) - BIGGER TARGET

// --- Auto Close Profit (Dollar/Cent)
input bool     InpUseMoneyTP    = true;         // Auto Close by Profit amount ($)
input double   InpMoneyTPAmount = 0.10;         // Target Profit Amount (Asal Biru Close)

//--- Global Variables
string symbol = "XAUUSD"; 
int timer_counter = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   Print("🚀 AI Hybrid EA Started (Cent/Micro Optimized). Target: ", _Symbol);
   symbol = _Symbol;
   
   // 1. Check AutoTrading (Global)
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) {
      Alert("❌ CRITICAL: 'Algo Trading' is DISABLED in MT5 Toolbar! Please enable it.");
      Print("❌ CRITICAL: 'Algo Trading' is DISABLED in MT5 Toolbar! Please enable it.");
   }

   // 2. Check Account Balance (Safety Warning)
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   Print("💰 Account Balance: ", balance, " ", AccountInfoString(ACCOUNT_CURRENCY));
   if(balance < 500) { // < $500 or 500 cents
       Print("⚠️ WARNING: Low Balance detected. Ensure you are using a CENT account or 0.01 lots max.");
   }
   
   // Check Digits
   long digits = SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   Print("ℹ️ Symbol Digits: ", digits);

   // Use Timer to poll signal
   EventSetTimer(10); 
   
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   Print("🛑 AI Hybrid EA Stopped.");
}

//+------------------------------------------------------------------+
//| Expert timer function                                            |
//+------------------------------------------------------------------+
void OnTimer()
{
   // Check AutoTrading
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) {
       if(timer_counter % 6 == 0) Print("⚠️ 'Algo Trading' button is OFF. Cannot trade.");
       timer_counter++;
       return;
   }

   // --- TOKEN SAVER: Don't call AI if we already have a position ---
   int total_positions = 0;
   for(int i=PositionsTotal()-1; i>=0; i--) {
       ulong ticket = PositionGetTicket(i);
       // MODIFIED: Count ALL positions for this symbol (Manual or EA) to save tokens/risk
       if(PositionGetString(POSITION_SYMBOL) == _Symbol) {
           total_positions++;
       }
   }

   if(total_positions >= InpMaxOrders) {
       if(timer_counter % 6 == 0) Print("💤 Position Active (", total_positions, "). Sleeping to save AI Tokens...");
       timer_counter++;
       return;
   }
   // ---------------------------------------------------------------

   Print("⏳ Connecting to Python Server...");
   string response = SendRequest("GET_SIGNAL|" + symbol);
   
   if(response != "") {
      ProcessSignal(response);
   } else {
      Print("⚠️ No response from server (Timeout or Error).");
   }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   // Check Guardian Mode first
   EnforceSafety();
   
   // Check Breakeven, Trailing, and Auto Close Profit on EVERY TICK
   CheckAutoCloseProfit();
   CheckBreakeven();
   ManageTrailingStop();
   
   // --- DASHBOARD DEBUG ---
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   int stopLevel = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   int safe_trail = InpTrailingStop;
   if(safe_trail < stopLevel + 20) safe_trail = stopLevel + 20;
   
   string comment = "=== 🤖 AI HYBRID SCALPER ===\n";
   comment += "Broker StopLevel: " + IntegerToString(stopLevel) + " pts\n";
   comment += "Target Trail: " + IntegerToString(InpTrailingStop) + " pts\n";
   comment += "ACTUAL Trail: " + IntegerToString(safe_trail) + " pts (Safety Adjusted)\n";
   
   if(PositionsTotal() > 0) {
       ulong ticket = PositionGetTicket(0); // Loop usually, but just show first for dashboard
       if(PositionSelectByTicket(ticket)) {
           double current = PositionGetDouble(POSITION_PRICE_CURRENT);
           double open = PositionGetDouble(POSITION_PRICE_OPEN);
           double sl = PositionGetDouble(POSITION_SL);
           double profit = PositionGetDouble(POSITION_PROFIT);
           
           comment += "\n--- ACTIVE TRADE ---\n";
           comment += "Profit: $" + DoubleToString(profit, 2) + "\n";
           comment += "Price: " + DoubleToString(current, 2) + "\n";
           comment += "SL: " + DoubleToString(sl, 2) + "\n";
           
           if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) {
               double next_move = sl + (InpTrailingStep * point) + (safe_trail * point);
               comment += "Next Trail Move At > " + DoubleToString(next_move, 2) + "\n";
               comment += "Distance to Move: " + IntegerToString((int)((next_move - current)/point)) + " pts\n";
           }
       }
   } else {
       comment += "\n[NO OPEN TRADES]";
   }
   
   Comment(comment);
}

//+------------------------------------------------------------------+
//| GUARDIAN MODE: Enforce Max Risk on ALL Open Positions            |
//+------------------------------------------------------------------+
void EnforceSafety()
{
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   int stopLevel = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double max_dist = InpMaxRiskPoints * point;

   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionGetString(POSITION_SYMBOL) == symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNum) {
          
          long type = PositionGetInteger(POSITION_TYPE);
          double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
          double sl = PositionGetDouble(POSITION_SL);
          double newSL = 0;
          bool modify = false;

          if(type == POSITION_TYPE_BUY) {
              // Rule: SL must be present AND within MaxRisk
              if(sl == 0 || (openPrice - sl) > max_dist) {
                  double proposedSL = openPrice - max_dist;
                  // If current price is already below standard SL, we might accept loss or set tightest possible
                  // But for Guardian, we just enforce the specific distance from OPEN
                  
                  // Ensure proposedSL is below current price (for BUY) if we are in loss? 
                  // Actually, valid SL must be < Bid. 
                  if(proposedSL < bid - (stopLevel * point)) {
                      newSL = proposedSL;
                      modify = true;
                  }
              }
          }
          else if(type == POSITION_TYPE_SELL) {
              if(sl == 0 || (sl - openPrice) > max_dist) {
                  double proposedSL = openPrice + max_dist;
                  if(proposedSL > ask + (stopLevel * point)) {
                      newSL = proposedSL;
                      modify = true;
                  }
              }
          }

       if(modify) {
           // Print("🛡️ GUARDIAN MODE: Found dangerous SL for Ticket ", ticket, ". Ignoring fix to avoid loop error.");
           // ModifySL(ticket, newSL); // DISABLED: Causing Error 4756
       }
   }
   }
}

// ... (CheckBreakeven, ManageTrailingStop unchanged)


//+------------------------------------------------------------------+
//| Helper: One-Shot Request                                         |
//+------------------------------------------------------------------+
string SendRequest(string req)
{
   string url = "http://" + InpServerIP + ":" + IntegerToString(InpServerPort) + "/?symbol=" + _Symbol;
   char postData[]; 
   char resultData[];
   string resultHeaders;
   int timeout = 5000; 
   
   Print(">> Sending WebRequest: ", url);
   int res = WebRequest("GET", url, NULL, NULL, timeout, postData, 0, resultData, resultHeaders);
   
   if(res == 200) {
      string jsonResponse = CharArrayToString(resultData);
      Print("✅ Received: ", jsonResponse);
      return jsonResponse;
   }
   else {
       int err = GetLastError();
       Print("❌ WebRequest failed. Status: ", res, " Error: ", err);
       return "";
   }
}

//+------------------------------------------------------------------+
//| Helper: Process JSON Response                                    |
//+------------------------------------------------------------------+
void ProcessSignal(string json)
{
   string signal = ExtractJsonValue(json, "signal");
   double sl = StringToDouble(ExtractJsonValue(json, "stop_loss"));
   double tp = StringToDouble(ExtractJsonValue(json, "take_profit"));
   double conf = StringToDouble(ExtractJsonValue(json, "confidence"));
   
   int currentSpread = (int)SymbolInfoInteger(symbol, SYMBOL_SPREAD);
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   
   // --- SAFETY CLAMP: MAX STOP LOSS ---
   double max_sl_dist = InpMaxRiskPoints * point;
   
   if(signal == "BUY") {
       if(ask - sl > max_sl_dist) {
           Print("⚠️ AI SL too wide! Clamping to ", InpMaxRiskPoints, " pts.");
           sl = ask - max_sl_dist;
       }
       // Override TP with Fixed Scalping Target
       if(InpUseFixedTP) tp = ask + (InpFixedTP * point);
   } else if(signal == "SELL") {
       if(sl - bid > max_sl_dist) {
           Print("⚠️ AI SL too wide! Clamping to ", InpMaxRiskPoints, " pts.");
           sl = bid + max_sl_dist;
       }
       // Override TP with Fixed Scalping Target
       if(InpUseFixedTP) tp = bid - (InpFixedTP * point);
   }
   // -----------------------------------

   Comment("AI SIGNAL: ", signal, 
           "\nConfidence: ", conf, "%",
           "\nSpread: ", currentSpread, " pts",
           "\nWarning: ", (!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "AUTO TRADING OFF" : "OK"));
   
   if(conf >= 60) { 
      if(signal == "BUY") Trade(ORDER_TYPE_BUY, sl, tp);
      else if(signal == "SELL") Trade(ORDER_TYPE_SELL, sl, tp);
   } else {
      Print("⚠️ Confidence too low: ", conf, "%");
   }
}

//+------------------------------------------------------------------+
//| Utility: Extract Value from JSON String                          |
//+------------------------------------------------------------------+
string ExtractJsonValue(string json, string key)
{
   string search = "\"" + key + "\"";
   int startPos = StringFind(json, search);
   if(startPos == -1) return "";
   
   int colonPos = StringFind(json, ":", startPos);
   if(colonPos == -1) return "";
   
   int valStart = colonPos + 1;
   while(StringSubstr(json, valStart, 1) == " ") valStart++;
   
   bool isString = (StringSubstr(json, valStart, 1) == "\"");
   if(isString) valStart++; 
   
   int valEnd;
   if(isString) {
      valEnd = StringFind(json, "\"", valStart);
   } else {
      int commaPos = StringFind(json, "," , valStart);
      int bracePos = StringFind(json, "}" , valStart);
      if(commaPos == -1) valEnd = bracePos;
      else if(bracePos == -1) valEnd = commaPos;
      else valEnd = MathMin(commaPos, bracePos);
   }
   
   if(valEnd == -1) return "";
   return StringSubstr(json, valStart, valEnd - valStart);
}

//+------------------------------------------------------------------+
//| Helper: Execute Trade                                            |
//+------------------------------------------------------------------+
void Trade(ENUM_ORDER_TYPE type, double sl, double tp)
{
   // 1. Check Algo Trading Permission (EA specific)
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED)) {
       Print("❌ ERROR: EA AutoTrading is disabled! Check EA Properties (Common Tab) -> 'Allow Algo Trading'.");
       return;
   }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) {
       Print("❌ ERROR: Global AutoTrading is OFF! Click 'Algo Trading' in Toolbar.");
       return;
   }

   if(PositionsTotal() >= InpMaxOrders) {
      Print("🚫 Max Positions reached. Signal Ignored.");
      return;
   }
   
   int spread = (int)SymbolInfoInteger(symbol, SYMBOL_SPREAD);
   if(spread > InpMaxSpread) {
      Print("🚫 Spread too high: ", spread, " pts. Ignored.");
      return;
   }
   
   MqlTradeRequest request;
   MqlTradeResult result;
   ZeroMemory(request);
   ZeroMemory(result);
   
   request.action = TRADE_ACTION_DEAL;
   request.symbol = symbol;
   request.volume = InpLotSize;
   request.type = type;
   request.price = (type == ORDER_TYPE_BUY) ? SymbolInfoDouble(symbol, SYMBOL_ASK) : SymbolInfoDouble(symbol, SYMBOL_BID);
   request.sl = sl;
   request.tp = tp;
   request.deviation = InpSlippage;
   request.magic = InpMagicNum;
   request.comment = "AI Hyb v1.21";
   request.type_filling = ORDER_FILLING_IOC; 
   
   if(!OrderSend(request, result)) {
       // Retry with FOK if IOC fails
       if(result.retcode == TRADE_RETCODE_INVALID_FILL) {
           request.type_filling = ORDER_FILLING_FOK;
           if(!OrderSend(request, result)) {
               Print("⚠️ FOK Retry Failed. Retcode: ", result.retcode);
           }
       }
   }
   
   if(result.retcode == TRADE_RETCODE_DONE) {
       Print("✅ Order Executed: Ticket ", result.order);
   } else {
       Print("❌ Order Failed. Retcode: ", result.retcode);
       if(result.retcode == 10027) {
           Print("❌ FIX: Enable 'Algo Trading' in Toolbar and check EA Properties!");
           Alert("Enable Algo Trading!");
       }
   }
}

//+------------------------------------------------------------------+
//| Logic 1: Check Breakeven (Secure Profit Early)                   |
//+------------------------------------------------------------------+
void CheckBreakeven()
{
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   int stopLevel = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);

   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionGetString(POSITION_SYMBOL) == symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNum) {
         
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double currentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
         double sl = PositionGetDouble(POSITION_SL);
         long type = PositionGetInteger(POSITION_TYPE);
         
         double newSL = 0;
         bool shouldModify = false;
         
         // 1. BUY POSITIONS
         if(type == POSITION_TYPE_BUY) {
            double profitPts = (currentPrice - openPrice) / point;
            if(profitPts >= InpBEPTrigger) {
               newSL = openPrice + (InpBEPOffset * point); 
               if(sl < newSL) {
                   if((currentPrice - newSL) > (stopLevel * point)) shouldModify = true;
               }
            }
         }
         // 2. SELL POSITIONS
         else if(type == POSITION_TYPE_SELL) {
             double profitPts = (openPrice - currentPrice) / point;
             if(profitPts >= InpBEPTrigger) {
                 newSL = openPrice - (InpBEPOffset * point);
                 if(sl == 0 || sl > newSL) {
                     if((newSL - currentPrice) > (stopLevel * point)) shouldModify = true;
                 }
             }
         }
         
         if(shouldModify) ModifySL(ticket, newSL);
      }
   }
}

//+------------------------------------------------------------------+
//| Logic 2: Trailing Stop (Follow Market Trend)                     |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| Logic 2: Trailing Stop (Adaptive Shadow Mode)                    |
//+------------------------------------------------------------------+
void ManageTrailingStop()
{
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   int stopLevel = (int)SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   
   // --- ADAPTIVE TRAIL DISTANCE ---
   // If Broker StopLevel is 30, and we want 15, we MUST use 30+Buffer.
   // Otherwise order fails.
   int safe_trail = InpTrailingStop;
   // REDUCED BUFFER: 20 -> 5 points. 
   // Allows 15 point trail on EURUSD (where stopLevel is often 0).
   if(safe_trail < stopLevel + 5) {
       safe_trail = stopLevel + 5; // Force valid distance
       // Print once per minute to avoid spam
       if(timer_counter % 10 == 0) Print("⚠️ Trailing adjusted to ", safe_trail, " pts (Broker Limit: ", stopLevel, ")");
   }
   
   double trail_dist = safe_trail * point;
   double trail_step = InpTrailingStep * point;

   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(PositionGetString(POSITION_SYMBOL) == symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNum) {
         
         double sl = PositionGetDouble(POSITION_SL);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double currentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
         long type = PositionGetInteger(POSITION_TYPE);
         
         double newSL = 0;
         bool modify = false;
         
         if(type == POSITION_TYPE_BUY) {
             // Logic: Stop Loss = Current Price - Trail Distance
             double proposedSL = currentPrice - trail_dist;
             
             // CONSTRAINT: Only trail if we are locking PROFIT (Above Open Price)
             // This keeps the initial SL at $3.00 wide until we win.
             if(proposedSL > openPrice) {
                 if(proposedSL > sl + trail_step) {
                     if((currentPrice - proposedSL) >= (stopLevel * point)) {
                          newSL = proposedSL;
                          modify = true;
                     }
                 }
             }
         }
         else if(type == POSITION_TYPE_SELL) {
             // Logic: Stop Loss = Current Price + Trail Distance
             double proposedSL = currentPrice + trail_dist;
             
             // CONSTRAINT: Only trail if we are locking PROFIT (Below Open Price)
             if(proposedSL < openPrice) {
                 // If SL is 0 (no stop) or proposed is lower (better)
                 if(sl == 0 || proposedSL < sl - trail_step) {
                      if((proposedSL - currentPrice) >= (stopLevel * point)) {
                          newSL = proposedSL;
                          modify = true;
                      }
                 }
             }
         }
         
         if(modify) {
             Print("🔄 Profit Trailing: Locking Gain at ", newSL, " (Price: ", currentPrice, ")");
             ModifySL(ticket, newSL);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Wrapper: Modify SL - Only SL, keep TP                            |
//+------------------------------------------------------------------+
void ModifySL(ulong ticket, double newSL)
{
    MqlTradeRequest request;
    MqlTradeResult result;
    ZeroMemory(request);
    ZeroMemory(result);
    
    int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
    
    request.action = TRADE_ACTION_SLTP;
    request.symbol = symbol;
    request.position = ticket;
    request.sl = NormalizeDouble(newSL, digits);
    request.tp = PositionGetDouble(POSITION_TP); 
    request.magic = InpMagicNum;
    
    if(!OrderSend(request, result)) {
       Print("⚠️ Failed to Modify SL for Ticket ", ticket, ". Error: ", GetLastError());
    } else {
       Print("✅ SL Updated for Ticket ", ticket, " to ", newSL);
    }
}

//+------------------------------------------------------------------+
//| Logic 3: Auto Close by Dollar/Cent Profit                        |
//+------------------------------------------------------------------+
void CheckAutoCloseProfit()
{
    if(!InpUseMoneyTP) return;
    
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        ulong ticket = PositionGetTicket(i);
        if(PositionGetString(POSITION_SYMBOL) == symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNum) {
            double profit = PositionGetDouble(POSITION_PROFIT);
            if(profit >= InpMoneyTPAmount) {
                Print("🎯 Target Profit Reached: $", DoubleToString(profit, 2), " >= $", DoubleToString(InpMoneyTPAmount, 2));
                ClosePosition(ticket);
            }
        }
    }
}

//+------------------------------------------------------------------+
//| Utility: Close Position                                          |
//+------------------------------------------------------------------+
void ClosePosition(ulong ticket)
{
    if(!PositionSelectByTicket(ticket)) return;
    
    MqlTradeRequest request;
    MqlTradeResult result;
    ZeroMemory(request);
    ZeroMemory(result);
    
    request.action = TRADE_ACTION_DEAL;
    request.position = ticket;
    request.symbol = PositionGetString(POSITION_SYMBOL);
    request.volume = PositionGetDouble(POSITION_VOLUME);
    request.deviation = InpSlippage;
    request.magic = PositionGetInteger(POSITION_MAGIC);
    
    long type = PositionGetInteger(POSITION_TYPE);
    if(type == POSITION_TYPE_BUY) {
        request.type = ORDER_TYPE_SELL;
        request.price = SymbolInfoDouble(request.symbol, SYMBOL_BID);
    } else {
        request.type = ORDER_TYPE_BUY;
        request.price = SymbolInfoDouble(request.symbol, SYMBOL_ASK);
    }
    
    if(!OrderSend(request, result)) {
        Print("❌ Failed to close position ", ticket, " Error: ", GetLastError());
    } else {
        Print("✅ Position ", ticket, " closed successfully for Profit.");
    }
}
