---
layout: default
title: "Mql5 Index Trader"
grand_parent: English
parent: Skill Guides
nav_order: 11
lang_peer: /ja/skills/mql5-index-trader/
permalink: /en/skills/mql5-index-trader/
---

# Mql5 Index Trader
{: .no_toc }

Develops, explains, and configures a complete MQL5 Expert Advisor (EA) for MetaTrader 5 that trades equity indices (SP500/US500, Nasdaq/NAS100, DAX/GER40) using pure price action. Trigger when the user asks to create, configure, backtest, or troubleshoot an MQL5 trading bot, EA, or automated strategy for indices on MetaTrader 5.

{: .fs-6 .fw-300 }

<span class="badge badge-free">No API</span>

[View Source on GitHub](https://github.com/tradermonty/claude-trading-skills/tree/main/skills/mql5-index-trader){: .btn .fs-5 .mb-4 .mb-md-0 }

<details open markdown="block">
  <summary>Table of Contents</summary>
  {: .text-delta }
- TOC
{:toc}
</details>

---

## 1. Overview

Build and deploy a professional-grade MetaTrader 5 Expert Advisor that trades equity indices
using pure price action: dynamic support/resistance, candlestick patterns (Pin Bar, Engulfing,
Inside Bar), order block detection, and multi-timeframe confirmation. The EA includes full
automatic risk management (1–2% per trade), trailing stops, partial TPs, session filters,
and a daily drawdown circuit-breaker.

---

## 2. When to Use

Invoke this skill when the user asks to:
- Create or improve an MQL5 EA for indices (SP500, Nasdaq, DAX, etc.)
- Understand the architecture or logic of the `PriceAction_IndexTrader.mq5` EA
- Configure input parameters for specific market conditions
- Run backtests in MT5 Strategy Tester
- Troubleshoot compilation errors or runtime issues in the EA
- Combine the EA with other skills (e.g., Economic Calendar, Earnings Calendar) to filter news events

---

## 3. Prerequisites

- **API Key:** None required
- **Python 3.9+** recommended

---

## 4. Quick Start

### Step 1 — Understand the Request

Clarify the user's goal:
- New EA from scratch → deliver `PriceAction_IndexTrader.mq5` from `scripts/`
- Configuration help → read `references/ea-parameters-guide.md`
- Backtesting guidance → read `references/backtesting-guide.md`
- Architecture question → read `references/architecture-overview.md`
- Installation → follow the Quick Start section below

---

## 5. Workflow

### Step 1 — Understand the Request

Clarify the user's goal:
- New EA from scratch → deliver `PriceAction_IndexTrader.mq5` from `scripts/`
- Configuration help → read `references/ea-parameters-guide.md`
- Backtesting guidance → read `references/backtesting-guide.md`
- Architecture question → read `references/architecture-overview.md`
- Installation → follow the Quick Start section below

### Step 2 — Deliver the EA

Read `skills/mql5-index-trader/scripts/PriceAction_IndexTrader.mq5` and present it to the user
as a complete, ready-to-compile file. Explain each section at the level of detail the user needs.

### Step 3 — Explain Architecture

Present the five-module architecture:
1. **Market Regime Detector** — EMA200/EMA50/EMA20 + ATR to classify Trend Up / Trend Down / Ranging / High Volatility
2. **S/R Engine** — Scans last N bars for swing highs/lows with configurable touch-count validation; adds psychological round numbers
3. **Pattern Scanner** — Detects Engulfing, Pin Bar, and Inside Bar on the entry timeframe (M15 default)
4. **Signal Composer** — Combines regime + pattern + S/R proximity to produce Buy/Sell decisions with entry, SL, and TP prices
5. **Risk & Trade Manager** — Lot sizing by account %, partial TP at 1:1, ATR-based trailing stop, daily drawdown circuit-breaker

### Step 4 — Configure Parameters

Guide the user through key input groups:
- **GESTIÓN DE RIESGO**: `InpRiskPercent` (1–2%), `InpMaxDailyLoss` (5%), `InpMaxOpenTrades` (3)
- **STOP LOSS & TAKE PROFIT**: `InpSLBuffer`, `InpUsePartialTP`, `InpPartialTPPct`
- **TRAILING STOP**: `InpUseTrailing`, `InpTrailingPct` (activate at 50% to TP), `InpTrailingStep`
- **TIMEFRAMES**: `InpTFDir` (H1), `InpTFEntry` (M15)
- **FILTRO HORARIO**: UTC session start/end; default 07:00–21:00 UTC covers London + New York
- **NIVELES S/R**: `InpLookback` (100 bars), `InpZoneThreshPct` (0.20%), `InpMinTouches` (2)

### Step 5 — Installation

1. Copy `PriceAction_IndexTrader.mq5` to `<MT5 data folder>/MQL5/Experts/`
2. Open MetaEditor → File → Open → select the file → Compile (F7). Zero errors expected.
3. In MT5 chart: drag EA from Navigator → Experts onto an index chart (US500, NAS100, GER40)
4. Enable **Allow Algo Trading** in EA properties
5. Enable **AutoTrading** button in MT5 toolbar

### Step 6 — Backtesting

1. Open Strategy Tester (Ctrl+R)
2. Select Expert Advisor: `PriceAction_IndexTrader`
3. Symbol: `US500` or `NAS100` (CFD index from your broker)
4. Model: **Every tick based on real ticks** (most accurate)
5. Period: M15
6. Date range: minimum 2 years for statistical significance
7. Deposit: $10,000 with the account currency of your broker
8. Key metrics to evaluate: Profit Factor > 1.5, Max Drawdown < 20%, Win Rate > 45% with R:R ≥ 2

### Step 7 — Risk Warnings

Always communicate these before live deployment:
- Disable EA during NFP, FOMC, CPI releases (use `InpUseTimeFilter` + broker economic calendar)
- Use demo/paper trading for minimum 3 months before live
- Capital minimum: $5,000 for 1% risk to keep lot sizes above broker minimums
- Gaps at market open can gap through stop losses — widen `InpSLBuffer` on Mondays
- Spread spikes during news can trigger false entries — `InpMaxSpreadFactor` guards against this

---

## 6. Resources

**References:**

- `skills/mql5-index-trader/references/architecture-overview.md`
- `skills/mql5-index-trader/references/backtesting-guide.md`
- `skills/mql5-index-trader/references/ea-parameters-guide.md`
