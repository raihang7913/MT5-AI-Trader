import mt5_connector as mt5_conn
import pandas as pd

def test():
    # Initialize
    path = r"C:\Program Files\MetaTrader 5\terminal64.exe"
    if not mt5_conn.initialize_mt5(path):
        print("Failed to init MT5")
        return

    # Fetch Data
    symbol = "XAUUSD"
    print(f"Fetching data for {symbol}...")
    df = mt5_conn.get_mt5_data(symbol, "5m", 100)
    
    if df.empty:
        print("No data found")
        return

    # Check Patterns
    print("\n--- Last 20 Candles Analysis ---")
    print(df[['time', 'close', 'Pattern']].tail(20))
    
    # Check if any pattern was found in the last 100 candles
    patterns_found = df[df['Pattern'] != 'None']
    if not patterns_found.empty:
        print("\n✅ PATTERNS FOUND:")
        print(patterns_found[['time', 'Pattern']].tail(10))
    else:
        print("\n⚠️ No patterns found in last 100 candles. Logic might be too strict or market is boring.")

    mt5_conn.mt5.shutdown()

if __name__ == "__main__":
    test()
