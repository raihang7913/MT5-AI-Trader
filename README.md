# MT5 AI Trader - Adaptive Hybrid Trading System

**MT5 AI Trader** is an institutional-grade, adaptive algorithmic trading bot designed for MetaTrader 5 (MT5), specifically optimized for XAUUSD (Gold). It leverages a combination of **Large Language Models (Google Gemini API)**, **Local Machine Learning Models (XGBoost, LightGBM)**, and **Reinforcement Learning** combined with **Smart Money Concepts (SMC)** to predict market direction and execute trades automatically.

## 🧠 Project Architecture

This project is built with a dual-layer AI approach:
1. **External AI Engine (Gemini LLM):** A local Python server pulls multi-timeframe OHLC data (M1, M5, H1) and technical indicators from MT5, packages them into a targeted prompt based on Smart Money Concepts, and requests trade decisions (BUY/SELL) with Take Profit (TP), Stop Loss (SL), and Confidence levels from Google Gemini.
2. **Local Machine Learning (ML) Engine:** Uses custom-trained `XGBoost` and `LightGBM` models evaluating over 60+ engineered features (Fair Value Gaps, Order Blocks, Break of Structure, market regimes via Hidden Markov Models) to act as an independent or supplementary automated trader.

It also contains **Reinforcement Learning / Self-Learning** loops where the bot evaluates its own historical trades to update and adjust its neural network weights `partial_fit()` automatically.

## 📑 Core Components

### 1. MT5 & Execution Connectors
- `mt5_connector.py` - Core bridge to MetaTrader 5 API for fetching data, indicators, and executing trades.
- `bot_runner_mt5.py` - The main orchestrator/event loop. Monitors positions, manages risk (scalping auto close), and calls the AI for trade signals.
- `ai_server.py & ai_connector.py` - HTTP Flask/REST server that communicates with MT5 via WebRequests to provide LLM (Gemini) trading signals.

### 2. MetaTrader 5 Expert Advisors (.mq5)
- `AI_Hybrid_XAUUSD.mq5` - Main EA. Polls the local Python server (`http://127.0.0.1:7777`) every 10 seconds for AI-generated trades.
- `SelfLearning_EA.mq5` - A standalone pure-MQL5 EA that uses local multi-timeframe analysis and self-adapts during MT5 strategy tester.

### 3. Predictive Modeling (Machine Learning)
- Located in `mt local model/` directory.
- `ml_v2_feature_eng.py` - Extracts 60+ SMC & technical features.
- `ml_core.py` - The decision engine powered by XGBoost.
- `regime_detector.py` - Detects market volatility (ranging vs trending) via Hidden Markov Models.

### 4. Reinforcement & Adaptive Learning
- `self_learning_loop.py` & `walk_forward_learning.py` - Analyzes past trading outcomes and retrains models chronologically to adapt to the latest market regime.

## 🚀 Prerequisites
- Python 3.9+
- MetaTrader 5 installed and logged into a broker account.
- Google Gemini API Key (for LLM engine).
- Required Python Packages (can be inferred from scripts):
  `MetaTrader5`, `pandas`, `polars`, `xgboost`, `lightgbm`, `requests`, `google-generativeai`, `numpy`, `scikit-learn`.

## ⚙️ Installation & Usage Setup

1. **Clone the repository:**
   ```bash
   git clone https://github.com/raihang7913/MT5-AI-Trader.git
   cd MT5-AI-Trader
   ```

2. **Run MetaTrader 5:**
   Ensure MetaTrader 5 is running. Enable "Allow WebRequest for listed URL" in `Tools -> Options -> Expert Advisors` and add `http://127.0.0.1:7777`.

3. **Set up AI Server (LLM Mode):**
   Set your Google Gemini API Key as an environment variable or inside the connector script.
   ```bash
   python ai_server.py
   ```
   *The server will start listening on port 7777.*

4. **Attach Expert Advisor in MT5:**
   Compile `AI_Hybrid_XAUUSD.mq5` in MetaEditor and attach it to the `XAUUSD` M5 chart.

5. **Alternatively, Run the Python Bot Runner:**
   If you prefer the Python loop to handle execution rather than the `.mq5` Expert Advisor:
   ```bash
   python bot_runner_mt5.py
   ```

## ⚠️ Disclaimer
This software is for educational and research purposes only. Trading in financial markets involves significant risk. The developers are not responsible for any financial losses incurred through the use of this software. Always test strategies thoroughly on demo accounts before considering live deployment.
