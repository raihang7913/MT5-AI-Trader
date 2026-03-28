import json
import random
import os
import requests
import pandas as pd
from dotenv import load_dotenv
import google.generativeai as genai

# Load API Key form .env
load_dotenv()
API_KEY = os.getenv("AI_API_KEY")
API_MODEL = os.getenv("AI_MODEL", "gemini-2.5-flash")

# Configure Gemini
if API_KEY and "xxx" not in API_KEY:
    genai.configure(api_key=API_KEY)

def load_prompt():
    """Reads the prompt template from prompt.txt"""
    try:
        # Get directory of the current script
        script_dir = os.path.dirname(os.path.abspath(__file__))
        prompt_path = os.path.join(script_dir, 'prompt.txt')
        
        with open(prompt_path, 'r', encoding='utf-8') as f:
            return f.read()
    except FileNotFoundError:
        print(f"[ERROR] prompt.txt not found at {prompt_path}")
        return "Analyze this data: {{market_data}}"

def call_ai_api_real(prompt_text):
    """
    Calls Gemini API.
    """
    if not API_KEY or "xxx" in API_KEY:
        print("[WARNING] API Key belum diset di file .env! Menggunakan mode simulasi.")
        return None

    print(f"[INFO] Menghubungi Gemini API ({API_MODEL})...")
    
    try:
        # Define model with safety settings and temperature
        model = genai.GenerativeModel(API_MODEL,
                                      system_instruction="You are a Senior Institutional Trader specializing in Smart Money Concepts (SMC). You must strictly follow the output format and negative constraints provided.")
        
        # Generation config to ensure JSON output and low temperature
        generation_config = genai.types.GenerationConfig(
            temperature=0.1,
            response_mime_type="application/json",
        )
        
        user_message = prompt_text + "\n\nCRITICAL REMINDER: DO NOT MENTION RSI/EMA/STOCHASTIC. USE ONLY SMC TERMS (Order Block, Liquidity, FVG) IN REASONING. STRICTLY RETURN ONLY A JSON OBJECT."
        
        # Call API
        response = model.generate_content(
            user_message,
            generation_config=generation_config
        )
        
        content = response.text
        # Remove markdown code blocks if present (though response_mime_type should handle this)
        if "```json" in content:
            content = content.replace("```json", "").replace("```", "")
            
        return content.strip()
        
    except Exception as e:
        print(f"[ERROR] Gemini API Error: {e}")
        return None

def get_ai_signal(df_m1, df_m5, df_h1, symbol_name="Unknown", equity=0.0):
    """
    Analyzes market data using Gemini API with Multi-Timeframe Analysis (MTF).
    """
    if df_m1.empty or df_m5.empty or df_h1.empty:
        return {"signal": "NEUTRAL", "reasoning": "Incomplete data (M1, M5 or H1 missing)."}
        
    # Get latest data
    latest_m1 = df_m1.iloc[-1]
    latest_m5 = df_m5.iloc[-1]
    latest_h1 = df_h1.iloc[-1]
    
    # DEBUG: Print Current Prices
    print(f"[DEBUG] Latest Prices -> M1: {latest_m1['close']}, M5: {latest_m5['close']}, H1: {latest_h1['close']}")
    
    # Get last 120 candles for M1 Price Action Context (Approx 2 Hours)
    last_candles_m1 = df_m1.tail(120).copy()
    candles_str_m1 = ""
    for index, row in last_candles_m1.iterrows():
        dt = index.strftime('%H:%M') if isinstance(index, pd.Timestamp) else str(index)
        pattern = row.get('Pattern', 'None')
        pat_str = f" | PATTERN: {pattern}" if pattern != 'None' else ""
        candles_str_m1 += f"[{dt}] O:{row['open']:.5f} H:{row['high']:.5f} L:{row['low']:.5f} C:{row['close']:.5f}{pat_str}\n"

    # Get last 40 candles for M5 Price Action Context (Approx 3.5 Hours)
    last_candles_m5 = df_m5.tail(40).copy()
    candles_str_m5 = ""
    for index, row in last_candles_m5.iterrows():
        dt = index.strftime('%H:%M') if isinstance(index, pd.Timestamp) else str(index)
        pattern = row.get('Pattern', 'None')
        pat_str = f" | PATTERN: {pattern}" if pattern != 'None' else ""
        candles_str_m5 += f"[{dt}] O:{row['open']:.5f} H:{row['high']:.5f} L:{row['low']:.5f} C:{row['close']:.5f}{pat_str}\n"

    # Calculate RVOL (Relative Volume) for M1
    vol_sma_m1 = latest_m1.get('VOL_SMA', 1)
    current_vol_m1 = latest_m1.get('volume', 0)
    rvol_m1 = current_vol_m1 / vol_sma_m1 if vol_sma_m1 > 0 else 0
    
    # Calculate H1 BB Width (for Sideways Detection)
    h1_bb_width = latest_h1.get('BB_WIDTH', 0)
    
    # Prepare data string
    # Top-Down Analysis Data (SMC FOCUSED - RAW DATA ONLY)
    market_data_str = f"""
    Symbol: {symbol_name}
    Account Equity: ${equity:,.2f}
    
    --- H1 MACRO DATA (Trend & Structure) ---
    Current Price: ${latest_h1['close']:,.5f}
    EMA 50: ${latest_h1['EMA_50']:,.5f}
    EMA 200: ${latest_h1['EMA_200']:,.5f}
    RSI: {latest_h1['RSI']:.2f}
    BB Width: {h1_bb_width:.5f}
    
    --- M5 INTERMEDIATE DATA (Structure & Liquidity) ---
    Current Price: ${latest_m5['close']:,.5f}
    EMA 200: ${latest_m5['EMA_50']:,.5f}
    RSI: {latest_m5['RSI']:.2f}
    ATR: ${latest_m5['ATR']:,.5f}

    Recent M5 PRICE ACTION LOG (Last 40 Candles):
    {candles_str_m5}
    
    --- M1 MICRO DATA (Order Flow & Entry) ---
    Current Price: ${latest_m1['close']:,.5f}
    RSI: {latest_m1['RSI']:.2f}
    EMA 50: ${latest_m1['EMA_50']:,.5f}
    EMA 200: ${latest_m1['EMA_200']:,.5f}
    Bollinger Upper: ${latest_m1['BBU']:,.5f}
    Bollinger Lower: ${latest_m1['BBL']:,.5f}
    Volume: {current_vol_m1:,.0f} (RVOL: {rvol_m1:.2f}x)
    
    Recent M1 PRICE ACTION LOG (Last 120 Candles - RAW OHLC):
    {candles_str_m1}
    """
    
    # Load Prompt and Inject Data
    prompt_template = load_prompt()
    final_prompt = prompt_template.replace("{{market_data}}", market_data_str)
    
    print(f"\n[DEBUG] Prompt dikirim ke AI:\n{'-'*20}\n{market_data_str.strip()}\n{'-'*20}")

    # 1. COBA PANGGIL AI BENERAN
    ai_response_text = call_ai_api_real(final_prompt)
    
    if ai_response_text:
        try:
            # Parsing JSON dari respon AI
            response = json.loads(ai_response_text)
            return response
        except Exception as e:
            print(f"Error parsing AI response: {e}")
            # Fallback ke simulasi jika respon AI error/bukan JSON valid
    
    # 2. FALLBACK: Mode Simulasi (Jika API Key belum ada)
    # Smart Rule-Based Fallback
    signal = "NEUTRAL"
    reason = "Mode Simulasi (API Key belum diisi)."
    
    # Logic: Golden Cross or RSI Oversold
    if latest_m5['close'] > latest_m5['EMA_200'] and latest_m5['RSI'] < 40:
        signal = "BUY"
        reason = "Teknikal: Harga > EMA200 dan RSI Oversold."
    elif latest_m5['close'] < latest_m5['EMA_200'] and latest_m5['RSI'] > 60:
        signal = "SELL"
        reason = "Teknikal: Harga < EMA200 dan RSI Overbought."

    # Calculate Entry, TP, SL based on ATR
    entry_price = latest_m5['close']
    atr = latest_m5['ATR']
    
    if signal == "BUY":
        stop_loss = entry_price - (1.5 * atr)
        take_profit = entry_price + (2.0 * atr)
    elif signal == "SELL":
        stop_loss = entry_price + (1.5 * atr)
        take_profit = entry_price - (2.0 * atr)
    else:
        stop_loss = 0
        take_profit = 0

    return {
        "signal": signal,
        "confidence": 85,
        "reasoning": reason,
        "entry_price": entry_price,
        "stop_loss": stop_loss,
        "take_profit": take_profit
    }

if __name__ == "__main__":
    # Test
    import pandas as pd
    # Create dummy data
    data = {'close': 50000, 'RSI': 30, 'EMA_50': 49000, 'EMA_200': 48000, 'ATR': 500}
    df = pd.DataFrame([data])
    print(get_ai_signal(df))
