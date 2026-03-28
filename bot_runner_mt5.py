import time
import mt5_connector as mt5_conn
import ai_connector as ai
import telegram_utils as tg
from datetime import datetime

# --- CONFIGURATION PER SYMBOL ---
# Format: 'SYMBOL': {'SL': Pips, 'TP': Pips, 'Lot': LotSize}
# Hati-hati: BTC Pips beda dengan Forex. (1 BTC Pip biasanya $0.1 atau $1 tergantung broker)
SYMBOL_CONFIG = {
    # 'XAUUSDm': {'SL': 500, 'TP': 1000, 'Lot': 0.01}, 
    # BTCUSDm (Micro Scalping Mode)
    # SL = 300 pips ($30) -> Required to clear Spread ($18)
    # TP = 100 pips ($10) -> Quick Profit Target ("Untung Kecil Gpp")
    'BTCUSDm': {'SL': 300, 'TP': 100, 'Lot': 0.01}, 
    # 'EURUSDm': {'SL': 50, 'TP': 100, 'Lot': 0.01}
}

ASSETS = list(SYMBOL_CONFIG.keys()) 
TIMEFRAME_H1 = '1h'
TIMEFRAME_M5 = '5m'

# [PENTING] Masukkan Path ke terminal64.exe Exness Bapak di sini
MT5_PATH = r"C:\Program Files\MetaTrader 5\terminal64.exe" 

def main():
    print("🚀 AI MT5 Auto-Trading Bot Started...")
    print(f"Assets: {ASSETS}")
    print("Waiting for connection...")

    # 1. Initialize Connection (Custom Path)
    if not mt5_conn.initialize_mt5(path=MT5_PATH):
        print("❌ Failed to connect to MT5. Exiting.")
        return

    tg.send_telegram_alert("🚀 AI Bot Started (MT5 Auto-Trading Mode)")

    while True:
        try:
            print(f"\n--- SCANNING CYCLE [{datetime.now().strftime('%H:%M:%S')}] ---")
            
            for symbol in ASSETS:
                print(f"Scanning {symbol}...")
                
                # Get Config for Symbol
                config = SYMBOL_CONFIG.get(symbol, {'SL': 50, 'TP': 100, 'Lot': 0.01})
                sl_pips = config['SL']
                tp_pips = config['TP']
                lot_size = config['Lot']

                # A. MANAGE EXISTING POSITIONS (PRIORITY: CHECK PROFIT FIRST)
                positions = mt5_conn.get_open_positions(symbol=symbol)
                current_positions_count = len(positions)
                
                # Check Profit & Stop Loss (Before Asking AI)
                position_closed = False
                if current_positions_count > 0:
                    for pos in positions:
                        # 1. AUTO TAKE PROFIT (SCALPING) -> $0.15
                        if pos['profit'] >= 0.15:
                            print(f"   💰 SCALP TARGET REACHED! Closing {symbol} (Profit: ${pos['profit']})...")
                            mt5_conn.close_position(pos['ticket'])
                            position_closed = True
                            continue # Check next position
                        
                        print(f"   ⚠️ Existing Position: {pos['type']} {symbol} (Profit: {pos['profit']})")
                    
                    if position_closed:
                        print(f"   ✅ Position closed. Skipping AI analysis for this cycle.")
                        continue # Skip to next symbol
                
                # 2. Fetch Data (Multi-Timeframe)
                # Macro View (H1)
                df_h1 = mt5_conn.get_mt5_data(symbol, timeframe_str=TIMEFRAME_H1, n_candles=1000)
                # Micro View (M5)
                df_m5 = mt5_conn.get_mt5_data(symbol, timeframe_str=TIMEFRAME_M5, n_candles=1000)
                
                if df_h1.empty or df_m5.empty:
                    print(f"⚠️ No data for {symbol}. Skipping...")
                    continue
                
                # 3. Analyze with AI
                # Get Account Equity for Risk Management
                equity = mt5_conn.get_account_equity()
                decision = ai.get_ai_signal(df_m5, df_h1, symbol_name=symbol, equity=equity)
                
                # DEBUG: Print raw decision to see what AI is saying
                print(f"   [DEBUG_RAW] AI Response: {decision}")

                signal = decision.get('signal', 'NEUTRAL')
                confidence = decision.get('confidence', 0)
                reason = decision.get('reasoning', 'No reason')
                
                # Get Lot Size (FORCE FIXED 0.01)
                # User Request: "HANYA BUKA LOT 0.01"
                # The previous dynamic calculation was too risky for this account size.
                lot_size = config['Lot'] 
                
                print(f"   ⚖️ Risk Logic: FORCED FIXED LOT -> {lot_size}")
                
                print(f"   👉 Signal: {signal} ({confidence}%) | {reason[:80]}...")
                
                # B. CHECK REVERSAL (SWITCH SIGNAL)
                if current_positions_count > 0:
                    for pos in positions:
                        # Logic: CUT LOSS / SWITCH SIGNAL based on New AI Signal
                        if pos['type'] == 'BUY' and signal == 'SELL' and confidence >= 60:
                            print(f"   🔄 SWITCH SIGNAL DETECTED! Closing BUY to Sell...")
                            mt5_conn.close_position(pos['ticket'])
                        
                        elif pos['type'] == 'SELL' and signal == 'BUY' and confidence >= 60:
                            print(f"   🔄 SWITCH SIGNAL DETECTED! Closing SELL to Buy...")
                            mt5_conn.close_position(pos['ticket'])
                            
                    # Cek Max Entry (Max 5 Posisi per Symbol)
                    # We check AGAIN because positions might have closed
                    new_positions_count = len(mt5_conn.get_open_positions(symbol=symbol))
                    if new_positions_count >= 5:
                        print(f"   🚫 Max Positions Reached ({new_positions_count}/5). Skipping Entry.")
                        continue 
                
                # 4. EXECUTE TRADE (AUTO ENTRY)
                # Lowered threshold to 60 for testing!
                if signal in ["BUY", "SELL"] and confidence >= 60:
                    print(f"⚡ EXECUTION TRIGGERED: {signal} {symbol}")
                    
                    # Execute Order via MT5
                    mt5_conn.execute_trade(symbol, signal, lot_size=lot_size, sl_dist_pips=sl_pips, tp_dist_pips=tp_pips)
                    
                    # Send Telegram Alert
                    entry_msg = (
                        f"🤖 **AUTO-TRADE EXECUTED**\n"
                        f"Symbol: {symbol}\n"
                        f"Action: {signal} ({confidence}%)\n"
                        f"Reason: {reason}\n"
                        f"SL: {sl_pips} pts | TP: {tp_pips} pts"
                    )
                    tg.send_telegram_alert(entry_msg)
                
                # Sleep small amount between assets
                time.sleep(1)
            
            print("Cycle finished. Sleeping 5s...")
            time.sleep(5)

        except KeyboardInterrupt:
            print("\n🛑 Bot Stopped by User.")
            break
        except Exception as e:
            print(f"❌ Error in Main Loop: {e}")
            time.sleep(10)

if __name__ == "__main__":
    main()
