import time
import mt5_connector as mt5_conn
from datetime import datetime

# CONFIGURATION
# Match these with your bot settings or make them stricter
SCALP_TARGET_USD = 0.15  # Close if profit >= $0.15
MAX_LOSS_USD = -2.0      # Hard Stop if loss exceeds $2.0 (Safety Net)
LOOP_INTERVAL = 0.5      # Check every 0.5 seconds (Very Fast)

def main():
    print("🛡️ PROFIT GUARDIAN STARTED...")
    print(f"   Target: +${SCALP_TARGET_USD} | Max Loss: ${MAX_LOSS_USD}")
    print("   Waiting for connection...")

    # Initialize MT5
    if not mt5_conn.initialize_mt5():
        print("❌ Failed to connect to MT5. Exiting.")
        return

    print("✅ Connected. Monitoring positions...")

    try:
        while True:
            # 1. Get All Open Positions
            positions = mt5_conn.get_open_positions()
            
            if positions:
                print(f"\r🔍 Monitoring {len(positions)} positions... Last Check: {datetime.now().strftime('%H:%M:%S')}", end="", flush=True)
                
                for pos in positions:
                    symbol = pos['symbol']
                    ticket = pos['ticket']
                    profit = pos['profit']
                    pos_type = pos['type']

                    # A. CHECK SCALP TARGET (TAKE PROFIT)
                    if profit >= SCALP_TARGET_USD:
                        print(f"\n💰 PROFIT HIT! {symbol} Profit: ${profit:.2f} >= ${SCALP_TARGET_USD}")
                        print(f"   Closing {ticket}...")
                        mt5_conn.close_position(ticket)
                    
                    # B. CHECK HARD STOP (SAFETY NET)
                    # Note: MT5 SL is preferred, but this acts as a fail-safe
                    elif profit <= MAX_LOSS_USD:
                        print(f"\n⚠️ HARD STOP TRIGGERED! {symbol} Loss: ${profit:.2f} <= ${MAX_LOSS_USD}")
                        print(f"   Closing {ticket} EMERGENCY...")
                        mt5_conn.close_position(ticket)

            else:
                 print(f"\r💤 No open positions. Last Check: {datetime.now().strftime('%H:%M:%S')}", end="", flush=True)

            # High Speed Loop
            time.sleep(LOOP_INTERVAL)

    except KeyboardInterrupt:
        print("\n🛑 Profit Guardian Stopped.")
    except Exception as e:
        print(f"\n❌ Error: {e}")
        time.sleep(5)

if __name__ == "__main__":
    main()
