import requests
import os
from dotenv import load_dotenv

load_dotenv()

def send_telegram_alert(message):
    """
    Sends a message to the configured Telegram Chat.
    """
    token = os.getenv("TELEGRAM_BOT_TOKEN")
    chat_id = os.getenv("TELEGRAM_CHAT_ID")
    
    if not token or not chat_id:
        print("[WARN] Telegram Token or Chat ID not set. Skipping notification.")
        return

    url = f"https://api.telegram.org/bot{token}/sendMessage"
    payload = {
        "chat_id": chat_id,
        "text": message,
        "parse_mode": "Markdown"
    }
    
    try:
        response = requests.post(url, json=payload, timeout=5)
        if response.status_code != 200:
            print(f"[ERROR] Telegram Send Failed: {response.text}")
    except Exception as e:
        print(f"[ERROR] Telegram Connection Error: {e}")
