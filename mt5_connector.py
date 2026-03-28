import MetaTrader5 as mt5
import pandas as pd
import pandas_ta as ta
from datetime import datetime
import time

def initialize_mt5(path=None):
    """
    Initializes connection to MT5 Terminal.
    Optionally accepts a specific path to terminal64.exe
    """
    if path:
        if not mt5.initialize(path=path):
            print(f"initialize('{path}') failed, error code = {mt5.last_error()}")
            return False
    else:
        if not mt5.initialize():
            print(f"initialize() failed, error code = {mt5.last_error()}")
            return False
    
    print(f"Connected to MT5 Terminal: {mt5.terminal_info().name}")
    print(f"Version: {mt5.version()}")
    
    # Check account info
    account_info = mt5.account_info()
    if account_info:
        print(f"Account: {account_info.login} | Balance: {account_info.balance} {account_info.currency}")
        print(f"Algo Trading: {'Enabled' if account_info.trade_allowed else 'Disabled (Please Enable Algo Trading)'}")
    
    return True

def get_mt5_data(symbol, timeframe_str='5m', n_candles=200):
    """
    Fetches historical candles from MT5 and calculates indicators.
    """
    # Map timeframe string to MT5 constant
    tf_map = {
        '1m': mt5.TIMEFRAME_M1,
        '5m': mt5.TIMEFRAME_M5,
        '15m': mt5.TIMEFRAME_M15,
        '1h': mt5.TIMEFRAME_H1,
        '4h': mt5.TIMEFRAME_H4,
        '1d': mt5.TIMEFRAME_D1
    }
    
    mt5_tf = tf_map.get(timeframe_str, mt5.TIMEFRAME_M5)
    
    # 1. Check if symbol exists and is visible
    if not mt5.symbol_select(symbol, True):
        print(f"Symbol '{symbol}' not found in Market Watch. Check name (e.g., BTCUSD.m?)")
        return pd.DataFrame()

    # 2. Add small delay to ensure data is ready
    time.sleep(0.1)

    # 3. Copy rates
    rates = mt5.copy_rates_from_pos(symbol, mt5_tf, 0, n_candles)
    
    if rates is None or len(rates) == 0:
        err = mt5.last_error()
        print(f"Failed to fetch data for {symbol} (Error: {err})")
        if err[0] == -1:
            print("   Check if: 1. Symbol name is correct? 2. History is downloaded? 3. MT5 is online?")
        return pd.DataFrame()
        
    # Convert to DataFrame
    df = pd.DataFrame(rates)
    df['time'] = pd.to_datetime(df['time'], unit='s')
    
    # Rename tick_volume to volume for consistency
    df.rename(columns={'tick_volume': 'volume'}, inplace=True)
    
    # --- CALCULATE INDICATORS (Sama seperti market_data.py) ---
    try:
        # 1. RSI (14)
        df['RSI'] = ta.rsi(df['close'], length=14)
        
        # 2. EMA (50, 200)
        df['EMA_50'] = ta.ema(df['close'], length=50)
        df['EMA_200'] = ta.ema(df['close'], length=200)
        
        # 3. ATR (14)
        df['ATR'] = ta.atr(df['high'], df['low'], df['close'], length=14)
        
        # 4. Volume SMA (20)
        df['VOL_SMA'] = ta.sma(df['volume'], length=20)
        
        # 5. Bollinger Bands (20, 2)
        bb = ta.bbands(df['close'], length=20, std=2)
        if bb is not None:
            # Rename columns to match what we need (BBL, BBM, BBU are standard from pandas_ta)
            # pandas_ta returns: BBL_20_2.0, BBM_20_2.0, BBU_20_2.0, BBP_20_2.0, BBB_20_2.0
            bb.columns = ['BBL', 'BBM', 'BBU', 'BBP', 'BBB']
            df = pd.concat([df, bb], axis=1)
            
            # 6. BB Width (For Sideways Detection)
            df['BB_WIDTH'] = df['BBU'] - df['BBL']
        
        # 7. Swing High/Swing Low (20 candles)
        df['Swing_High'] = df['high'].rolling(window=20).max()
        df['Swing_Low'] = df['low'].rolling(window=20).min()
        
        # Drop NaN
        df.dropna(inplace=True)
        
        # --- 8. CANDLE PATTERN RECOGNITION (Added for AI Accuracy) ---
        df['Pattern'] = 'None'
        # Reset index to make iteration cleaner after dropna
        df.reset_index(drop=True, inplace=True)
        
        for i in range(1, len(df)):
            curr_open = df.at[i, 'open']
            curr_close = df.at[i, 'close']
            curr_high = df.at[i, 'high']
            curr_low = df.at[i, 'low']
            
            # Previous candle for Engulfing check
            prev_open = df.at[i-1, 'open']
            prev_close = df.at[i-1, 'close']
            
            body = abs(curr_close - curr_open)
            candle_range = curr_high - curr_low
            upper_wick = curr_high - max(curr_close, curr_open)
            lower_wick = min(curr_close, curr_open) - curr_low
            
            pattern = "None"
            
            # 1. Doji (Body < 10% Range)
            if candle_range > 0 and body <= (0.1 * candle_range):
                pattern = "Doji (Indecision)"
            
            # 2. Pinbar (Hammer / Shooting Star)
            elif lower_wick >= (2 * body) and lower_wick >= (2 * upper_wick) and candle_range > 0:
                pattern = "Bullish Pinbar (Rejection)"
            elif upper_wick >= (2 * body) and upper_wick >= (2 * lower_wick) and candle_range > 0:
                pattern = "Bearish Pinbar (Rejection)"
            
            # 3. Engulfing
            elif curr_close > curr_open and prev_close < prev_open: # Bullish (Green after Red)
                 if curr_close > prev_open and curr_open < prev_close:
                     pattern = "Bullish Engulfing"
            elif curr_close < curr_open and prev_close > prev_open: # Bearish (Red after Green)
                 if curr_close < prev_open and curr_open > prev_close:
                     pattern = "Bearish Engulfing"
            
            df.at[i, 'Pattern'] = pattern
        
    except Exception as e:
        print(f"Error calculating indicators for {symbol}: {e}")
        return pd.DataFrame()
    
    return df[['time', 'open', 'high', 'low', 'close', 'volume', 
               'RSI', 'EMA_50', 'EMA_200', 'ATR', 'VOL_SMA', 
               'BBL', 'BBM', 'BBU', 'BB_WIDTH', 'Swing_High', 'Swing_Low', 'Pattern']]

def get_account_equity():
    """Retrieve current account equity."""
    account_info = mt5.account_info()
    if account_info is None:
        print(f"Failed to get account info: {mt5.last_error()}")
        return 0.0
    return account_info.equity

def execute_trade(symbol, action, lot_size=0.01, sl_dist_pips=50, tp_dist_pips=100):
    """
    Executes a market order (Buy/Sell).
    """
    tick = mt5.symbol_info_tick(symbol)
    symbol_info = mt5.symbol_info(symbol)
    
    if not tick or not symbol_info:
        print(f"Failed to get tick/info for {symbol}")
        return

    point = symbol_info.point
    digits = symbol_info.digits
    price = tick.ask if action == "BUY" else tick.bid
    
    # Calculate SL/TP (Standard Pips)
    # Note: For Crypto, adjust logic if needed (e.g. 1 pip = $1 or $10?)
    # Here we assume standard MetaTrader pip logic (1 pip = 10 points)
    sl_points = sl_dist_pips * 10 
    tp_points = tp_dist_pips * 10
    
    # Check Minimum Stops Level & Spread
    min_stops = symbol_info.trade_stops_level
    spread_points = symbol_info.spread
    
    # Critical Fix for "Invalid Stops": SL must be > Spread
    min_required_dist = max(min_stops, spread_points) + 10 # Buffer 10 points
    
    if sl_points < min_required_dist:
        print(f"SL too close ({sl_points} pts < {min_required_dist} pts)! Adjusting to Spread + Buffer...")
        sl_points = min_required_dist
        
    # Ensure TP is also valid (optional, but good practice)
    if tp_points < min_required_dist:
         tp_points = min_required_dist

    if action == "BUY":
        sl = price - (sl_points * point)
        tp = price + (tp_points * point)
        type_order = mt5.ORDER_TYPE_BUY
    else:
        sl = price + (sl_points * point)
        tp = price - (tp_points * point)
        type_order = mt5.ORDER_TYPE_SELL
        
    # NORMALIZE PRICES (Critical for Error 10016)
    price = round(price, digits)
    sl = round(sl, digits)
    tp = round(tp, digits)
    
    print(f"DEBUG ORDER: {action} {symbol}")
    print(f"   Price: {price} | SL: {sl} | TP: {tp}")
    print(f"   Digits: {digits} | Point: {point} | StopsLvl: {min_stops}")

    request = {
        "action": mt5.TRADE_ACTION_DEAL,
        "symbol": symbol,
        "volume": float(lot_size),
        "type": type_order,
        "price": price,
        "sl": sl,
        "tp": tp,
        "deviation": 20,
        "magic": 123456,
        "comment": "AI Crypto Bot",
        "type_time": mt5.ORDER_TIME_GTC,
        "type_filling": mt5.ORDER_FILLING_IOC,
    }
    
    # Send order
    result = mt5.order_send(request)
    
    if result.retcode != mt5.TRADE_RETCODE_DONE:
        print(f"Order Failed: {result.comment} (Code: {result.retcode})")
    else:
        print(f"Order Executed: {action} {symbol} @ {price}")

def get_open_positions(symbol=None):
    """
    Returns a list of open positions.
    If symbol is provided, returns positions only for that symbol.
    """
    if symbol:
        positions = mt5.positions_get(symbol=symbol)
    else:
        positions = mt5.positions_get()

    if positions is None:
        return []
        
    # Convert to standard dict list for easier usage
    data = []
    for pos in positions:
        data.append({
            'ticket': pos.ticket,
            'symbol': pos.symbol,
            'type': 'BUY' if pos.type == mt5.ORDER_TYPE_BUY else 'SELL',
            'volume': pos.volume,
            'open_price': pos.price_open,
            'sl': pos.sl,
            'tp': pos.tp,
            'profit': pos.profit
        })
    return data

def close_position(ticket):
    """
    Closes a specific position by ticket number.
    """
    # Get position details
    positions = mt5.positions_get(ticket=ticket)
    if not positions:
        print(f"Position {ticket} not found.")
        return False
        
    pos = positions[0]
    tick = mt5.symbol_info_tick(pos.symbol)
    
    # Determine close price (Bid for Buy positions, Ask for Sell positions)
    type_close = mt5.ORDER_TYPE_SELL if pos.type == mt5.ORDER_TYPE_BUY else mt5.ORDER_TYPE_BUY
    price = tick.bid if type_close == mt5.ORDER_TYPE_SELL else tick.ask
    
    request = {
        "action": mt5.TRADE_ACTION_DEAL,
        "position": ticket,
        "symbol": pos.symbol,
        "volume": pos.volume,
        "type": type_close,
        "price": price,
        "deviation": 20,
        "magic": 123456,
        "comment": "AI Close",
        "type_time": mt5.ORDER_TIME_GTC,
        "type_filling": mt5.ORDER_FILLING_IOC,
    }
    
    result = mt5.order_send(request)
    if result.retcode != mt5.TRADE_RETCODE_DONE:
        print(f"Close Failed: {result.comment}")
        return None
    else:
        print(f"Position Closed: {ticket} | Profit: {pos.profit}")
        return float(pos.profit)
    # Test Connection
    if initialize_mt5():
        print("\n--- Testing Data Fetch ---")
        # Sesuaikan simbol dengan yang ada di Market Watch MT5 (misal 'BTCUSD' atau 'XAUUSD')
        # Coba fetch XAUUSD
        df = get_mt5_data("XAUUSD", "5m", 10)
        if not df.empty:
            print(df.tail())
        else:
            print("Coba cek Market Watch, pastikan simbol 'XAUUSD' ada (atau ganti nama).")

        mt5.shutdown()
