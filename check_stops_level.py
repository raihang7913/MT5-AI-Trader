import MetaTrader5 as mt5
import time

def check_symbol_properties(symbol):
    if not mt5.initialize():
        print("initialize() failed")
        return

    selected = mt5.symbol_select(symbol, True)
    if not selected:
        print(f"Failed to select {symbol}")
        mt5.shutdown()
        return

    info = mt5.symbol_info(symbol)
    if info is None:
        print(f"Failed to get info for {symbol}")
        mt5.shutdown()
        return

    print(f"--- {symbol} Properties ---")
    print(f"Digits: {info.digits}")
    print(f"Point: {info.point}")
    print(f"Spread: {info.spread}")
    print(f"Trade Stops Level: {info.trade_stops_level}")
    print(f"Trade Tick Size: {info.trade_tick_size}")
    print(f"Contract Size: {info.trade_contract_size}")
    print(f"Volume Min: {info.volume_min}")
    print(f"Volume Step: {info.volume_step}")
    
    # Calculate what 150 points means
    val_150_pts = 150 * info.point
    print(f"Value of 150 points: {val_150_pts}")
    
    mt5.shutdown()

if __name__ == "__main__":
    check_symbol_properties("BTCUSDm")
