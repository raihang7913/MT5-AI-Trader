import json
import time
import threading
from datetime import datetime
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
import urllib.parse
import mt5_connector as mt5_conn
import ai_connector as ai

# Configure Logging
def log(msg):
    timestamp = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
    formatted_msg = f"[{timestamp}] {msg}"
    print(formatted_msg)
    try:
        with open("server_log.txt", "a", encoding="utf-8") as f:
            f.write(formatted_msg + "\n")
    except Exception:
        pass

# Configuration
HOST = '127.0.0.1' # Listen on localhost only for HTTP
PORT = 7777

class AIRequestHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        # Override default logging to use our log function
        pass

    def do_GET(self):
        # 1. Parse URL parameters
        parsed_path = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed_path.query)
        
        # Expecting /?symbol=XAUUSDm
        symbol = query.get('symbol', [''])[0]
        
        if not symbol:
            self.send_error(400, "Missing 'symbol' parameter")
            return

        log(f"Request: {self.path} from {self.client_address}")
        log(f"   Analyzing {symbol}...")

        response = {"status": "error", "message": "Unknown Error"}

        try:
            # 2. Fetch Data via MT5 Connector
            # FETCH 1000 candles to ensure indicators (EMA 200) have enough data!
            df_h1 = mt5_conn.get_mt5_data(symbol, timeframe_str='1h', n_candles=1000)
            df_m5 = mt5_conn.get_mt5_data(symbol, timeframe_str='5m', n_candles=1000)
            df_m1 = mt5_conn.get_mt5_data(symbol, timeframe_str='1m', n_candles=1000)

            if not df_h1.empty and not df_m5.empty and not df_m1.empty:
                # 3. Get Account Equity
                equity = mt5_conn.get_account_equity()

                # 4. Call AI
                log("   Calling AI...")
                t_start = time.time()
                # Updated signature to include df_m1
                decision = ai.get_ai_signal(df_m1, df_m5, df_h1, symbol_name=symbol, equity=equity)
                t_end = time.time()
                log(f"   AI Finished in {t_end - t_start:.2f}s")

                # Add timestamp to response
                decision['timestamp'] = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
                response = decision
            else:
                response = {"signal": "NEUTRAL", "reasoning": "Not enough data fetched from MT5"}
                log("   Data fetch failed.")
        
        except Exception as e:
            log(f"   Error processing request: {e}")
            response = {"status": "error", "message": str(e)}

        # 5. Send Response
        # Truncate reasoning to avoid extremely long URLs or headers if ever needed, 
        # though body is safe.
        if "reasoning" in response and len(response["reasoning"]) > 500:
             response["reasoning"] = response["reasoning"][:500] + "..."

        response_str = json.dumps(response, ensure_ascii=True)
        log(f"   => Sending: {response_str[:100]}...")

        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(response_str.encode('utf-8'))


def start_server():
    log("--- Hybrid AI Server Starting (HTTP Mode) ---")
    
    # 1. Initialize MT5 Connection
    path = r"C:\Program Files\HFM Metatrader 5\terminal64.exe"
    if not mt5_conn.initialize_mt5(path=path):
        log("Failed to initialize MT5. Please check terminal.")
        return

    # 2. Start HTTP Server
    server_address = (HOST, PORT)
    httpd = HTTPServer(server_address, AIRequestHandler)
    log(f"Server Listening on http://{HOST}:{PORT}")
    log("Waiting for MQL5 WebRequest...")
    
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        log("\nServer Stopped by User.")
        httpd.server_close()
    except Exception as e:
        log(f"Server Error: {e}")

if __name__ == "__main__":
    start_server()
