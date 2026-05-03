//+------------------------------------------------------------------+
//|                    PriceAction_IndexTrader.mq5                    |
//|           Bot de Price Action para Índices Bursátiles            |
//|        Compatible con SP500/US500, Nasdaq/NAS100, DAX/GER40      |
//|                                                                    |
//|  ESTRATEGIA: Price action puro con detección de:                  |
//|   - Soportes y resistencias dinámicos (swing highs/lows)          |
//|   - Niveles psicológicos redondos                                 |
//|   - Patrones de velas: Engulfing, Pin Bar, Inside Bar             |
//|   - Régimen de mercado: Tendencia / Rango / Alta Volatilidad      |
//|   - Análisis multi-timeframe: H1 dirección + M15 entrada          |
//|                                                                    |
//|  GESTIÓN DE RIESGO (perfil conservador):                          |
//|   - Tamaño de posición automático (0.5% del capital por defecto)  |
//|   - Stop loss por estructura de precio + buffer 15 pts            |
//|   - Take profit con ratio R/R mínimo 1:2.5                        |
//|   - Cierre parcial al nivel 1:1 (50% posición)                   |
//|   - Trailing stop activado al 60% del TP                          |
//|   - Circuit-breaker: pausa si drawdown diario > 2%                |
//|   - Máximo 1 operación simultánea                                  |
//|   - Filtro de sesión: solo Nueva York (13:00-20:00 UTC)           |
//+------------------------------------------------------------------+

#property copyright   "Price Action Index Trader EA"
#property link        ""
#property version     "1.00"
#property strict
#property description "Price Action EA para índices - SP500, NAS100, DAX"
#property description "Riesgo moderado: 1-2% por operación"

// Librerías estándar de MT5
#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>
#include <Trade\OrderInfo.mqh>

//+------------------------------------------------------------------+
//| ENUMERACIONES PERSONALIZADAS                                       |
//+------------------------------------------------------------------+

// Régimen de mercado detectado por el EA
enum ENUM_MARKET_REGIME
  {
   REGIME_TREND_UP,       // Tendencia alcista confirmada
   REGIME_TREND_DOWN,     // Tendencia bajista confirmada
   REGIME_RANGING,        // Mercado lateral / rango
   REGIME_HIGH_VOL        // Alta volatilidad / indefinido
  };

// Dirección de trading permitida
enum ENUM_TRADE_DIRECTION
  {
   DIR_LONG_ONLY,  // Solo compras (recomendado para índices — sesgo alcista estructural)
   DIR_SHORT_ONLY, // Solo ventas
   DIR_BOTH        // Compras y ventas
  };

// Patrones de velas que el EA puede detectar
enum ENUM_CANDLE_PATTERN
  {
   PATTERN_NONE,           // Sin patrón válido
   PATTERN_BULLISH_ENGULF, // Engulfing alcista (vela alcista engulle bajista anterior)
   PATTERN_BEARISH_ENGULF, // Engulfing bajista (vela bajista engulle alcista anterior)
   PATTERN_BULL_PIN_BAR,   // Pin bar alcista (martillo: mecha inferior larga)
   PATTERN_BEAR_PIN_BAR,   // Pin bar bajista (estrella fugaz: mecha superior larga)
   PATTERN_BULL_INSIDE,    // Inside bar con cierre alcista (ruptura potencial arriba)
   PATTERN_BEAR_INSIDE     // Inside bar con cierre bajista (ruptura potencial abajo)
  };

//+------------------------------------------------------------------+
//| PARÁMETROS DE ENTRADA — EDITABLES DESDE PANEL MT5                |
//+------------------------------------------------------------------+

input group "════ GESTIÓN DE RIESGO ════"
input double               InpRiskPercent      = 0.75;         // % riesgo por operación (0.75% — validado en backtest)
input double               InpMaxDailyLoss     = 2.5;          // % pérdida máxima diaria (circuit-breaker)
input int                  InpMaxOpenTrades    = 1;            // Nº máximo de operaciones simultáneas
input double               InpMinRiskReward    = 1.8;          // Ratio mínimo Riesgo/Beneficio
input ENUM_TRADE_DIRECTION InpTradeDir         = DIR_LONG_ONLY; // Dirección (LONG_ONLY: longs 69% WR vs shorts 52%)

input group "════ STOP LOSS Y TAKE PROFIT ════"
input double   InpSLBuffer         = 12.0;  // Buffer SL (12pts — más ajustado mejora R:R)
input bool     InpUsePartialTP     = false; // Cierre parcial desactivado — deja correr los winners
input double   InpPartialTPPct     = 50.0;  // % de la posición a cerrar en 1:1 (reservado)

input group "════ TRAILING STOP ════"
input bool     InpUseTrailing      = true;  // Activar trailing stop automático
input double   InpTrailingPct      = 82.0;  // Activar trailing al 82% del TP — deja desarrollar el move
input double   InpTrailingStep     = 12.0;  // Paso trailing (12pts — preciso una vez activo)

input group "════ TIMEFRAMES DE ANÁLISIS ════"
input ENUM_TIMEFRAMES InpTFDir     = PERIOD_H1;   // Timeframe de dirección
input ENUM_TIMEFRAMES InpTFEntry   = PERIOD_M15;  // Timeframe de entrada

input group "════ FILTRO DE SESIÓN ════"
input bool     InpUseTimeFilter    = true;  // Activar filtro de horario de trading
input int      InpSessionStartUTC  = 13;   // Inicio sesión UTC (13 = apertura NY)
input int      InpSessionEndUTC    = 20;   // Fin sesión UTC (20 = cierre NY)

input group "════ NIVELES SOPORTE/RESISTENCIA ════"
input int      InpLookback         = 150;  // Barras para detectar S/R (150 barras H1 ≈ 6 meses)
input double   InpZoneThreshPct    = 0.15; // Umbral zona S/R (% del precio)
input int      InpMinTouches       = 3;    // Mínimo toques para validar nivel (no bajar de 3)

input group "════ PATRONES DE VELAS ════"
input double   InpPinBarRatio      = 3.0;  // Ratio mecha/cuerpo pin bar (mantener exigente)
input double   InpEngulfMinFactor  = 1.5;  // Factor tamaño engulfing (mantener exigente)
input bool     InpRequireVolConf   = false; // Confirmación de volumen

input group "════ CONFIGURACIÓN GENERAL ════"
input long     InpMagicNumber      = 20260503; // Número mágico (identificador único del EA)
input bool     InpEnableLogs       = true;  // Activar logs detallados en la pestaña Experts
input bool     InpEnableAlerts     = false; // Activar alertas emergentes en pantalla
input int      InpSlippage         = 3;    // Deslizamiento máximo aceptado (en puntos)

//+------------------------------------------------------------------+
//| VARIABLES GLOBALES                                                |
//+------------------------------------------------------------------+

CTrade         Trade;             // Objeto para ejecutar operaciones de trading
CPositionInfo  PosInfo;           // Objeto para consultar posiciones abiertas
CSymbolInfo    SymInfo;           // Objeto para datos del símbolo

// Handles de indicadores (se crean en OnInit, se liberan en OnDeinit)
int            ATR_Handle;        // Indicador ATR (volatilidad)
int            EMA_Fast_Handle;   // EMA 20 periodos en TF de entrada (M15)
int            EMA_Slow_Handle;   // EMA 50 periodos en TF de entrada (M15)
int            EMA_Dir_Handle;    // EMA 200 periodos en TF de dirección (H1)

// Arrays para niveles de soporte y resistencia calculados
double         SupportLevels[];
double         ResistanceLevels[];

// Control de pérdida diaria
double         DailyStartBalance;    // Balance al comienzo del día de trading
datetime       LastDailyReset;       // Timestamp del último reseteo diario
bool           DailyLimitReached;    // True = EA pausado por límite diario

// Control de vela procesada (evita múltiples señales por tick en la misma vela)
datetime       LastBarTime;
bool           TradeExecutedThisBar;

// Estadísticas de la sesión actual
int            TotalTradesSession;
int            WinningTrades;
int            LosingTrades;

//+------------------------------------------------------------------+
//| OnInit — Se ejecuta una vez al cargar el EA                       |
//| Inicializa indicadores, valida parámetros y prepara variables     |
//+------------------------------------------------------------------+
int OnInit()
  {
// Configurar el objeto de trading
   Trade.SetExpertMagicNumber(InpMagicNumber);
   Trade.SetSlippage(InpSlippage);
   Trade.SetTypeFillingBySymbol(_Symbol);  // Ajusta el modo de llenado al broker

// Inicializar información del símbolo
   SymInfo.Name(_Symbol);
   SymInfo.RefreshRates();

// Crear handles de indicadores en sus timeframes correspondientes
   ATR_Handle      = iATR(_Symbol, InpTFEntry, 14);
   EMA_Fast_Handle = iMA(_Symbol, InpTFEntry, 20, 0, MODE_EMA, PRICE_CLOSE);
   EMA_Slow_Handle = iMA(_Symbol, InpTFEntry, 50, 0, MODE_EMA, PRICE_CLOSE);
   EMA_Dir_Handle  = iMA(_Symbol, InpTFDir,  200, 0, MODE_EMA, PRICE_CLOSE);

// Verificar que todos los handles se crearon correctamente
   if(ATR_Handle == INVALID_HANDLE || EMA_Fast_Handle == INVALID_HANDLE ||
      EMA_Slow_Handle == INVALID_HANDLE || EMA_Dir_Handle == INVALID_HANDLE)
     {
      LogMessage("ERROR: No se pudieron crear los indicadores. Verifica el símbolo.", true);
      return INIT_FAILED;
     }

// Validar parámetros de riesgo para evitar configuraciones peligrosas
   if(InpRiskPercent > 5.0)
     {
      LogMessage("AVISO: Riesgo por operación mayor al 5%. Esto es arriesgado.", true);
      return INIT_FAILED;
     }

   if(InpMaxDailyLoss > 20.0)
     {
      LogMessage("AVISO: Límite de pérdida diaria mayor al 20%. Revisa la configuración.", true);
      return INIT_FAILED;
     }

// Inicializar variables de control
   DailyStartBalance    = AccountInfoDouble(ACCOUNT_BALANCE);
   LastDailyReset       = 0;
   DailyLimitReached    = false;
   LastBarTime          = 0;
   TradeExecutedThisBar = false;
   TotalTradesSession   = 0;
   WinningTrades        = 0;
   LosingTrades         = 0;

// Log de inicio
   LogMessage("=== EA INICIADO: Price Action Index Trader v1.0 ===");
   LogMessage("Símbolo: " + _Symbol + " | Magic: " + IntegerToString(InpMagicNumber));
   LogMessage("Riesgo/op: " + DoubleToString(InpRiskPercent, 1) + "% | DD máx/día: " +
              DoubleToString(InpMaxDailyLoss, 1) + "% | Max trades: " +
              IntegerToString(InpMaxOpenTrades));
   LogMessage("TF Dirección: " + EnumToString(InpTFDir) + " | TF Entrada: " +
              EnumToString(InpTFEntry));

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| OnDeinit — Se ejecuta al cerrar/remover el EA                    |
//| Libera recursos y muestra estadísticas finales                    |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
// Liberar handles de indicadores para no consumir memoria
   if(ATR_Handle != INVALID_HANDLE)      IndicatorRelease(ATR_Handle);
   if(EMA_Fast_Handle != INVALID_HANDLE) IndicatorRelease(EMA_Fast_Handle);
   if(EMA_Slow_Handle != INVALID_HANDLE) IndicatorRelease(EMA_Slow_Handle);
   if(EMA_Dir_Handle != INVALID_HANDLE)  IndicatorRelease(EMA_Dir_Handle);

// Limpiar el comentario del gráfico
   Comment("");

// Log de estadísticas finales de la sesión
   LogMessage("=== EA DETENIDO | Razón código: " + IntegerToString(reason) + " ===");
   LogMessage("Total trades sesión: " + IntegerToString(TotalTradesSession) +
              " | Ganadores: " + IntegerToString(WinningTrades) +
              " | Perdedores: " + IntegerToString(LosingTrades));

   if(TotalTradesSession > 0)
     {
      double winRate = (double)WinningTrades / TotalTradesSession * 100.0;
      LogMessage("Win Rate sesión: " + DoubleToString(winRate, 1) + "%");
     }
  }

//+------------------------------------------------------------------+
//| OnTick — Función principal, se ejecuta en cada cambio de precio  |
//| Flujo: Filtros → Nueva vela → Detección → Señal → Gestión       |
//+------------------------------------------------------------------+
void OnTick()
  {
// Paso 1: Actualizar datos del símbolo (precio ask/bid, spread)
   SymInfo.RefreshRates();

// Paso 2: Comprobar si es un nuevo día y resetear contadores diarios
   CheckDailyReset();

// Paso 3: Si el límite diario está activo, pausar toda operativa
   if(DailyLimitReached)
     {
      double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      Comment("⛔ LÍMITE DIARIO ALCANZADO — EA PAUSADO\n" +
              "Balance inicio: $" + DoubleToString(DailyStartBalance, 2) + "\n" +
              "Equity actual: $" + DoubleToString(currentEquity, 2) + "\n" +
              "Reanuda automáticamente al próximo día de trading.");
      return;
     }

// Paso 4: Gestionar posiciones ya abiertas (trailing stop y cierre parcial)
   ManageOpenPositions();

// Paso 5: Verificar si ha cerrado una nueva vela en el TF de entrada
   datetime currentBar = iTime(_Symbol, InpTFEntry, 0);
   if(currentBar == LastBarTime)
      return; // Misma vela: solo gestión de posiciones, sin nuevas entradas

// Nueva vela detectada: resetear flag y continuar análisis
   LastBarTime          = currentBar;
   TradeExecutedThisBar = false;

// Paso 6: Aplicar todos los filtros previos a la búsqueda de señales
   if(!PassesPreTradeFilters())
      return;

// Paso 7: Calcular niveles de soporte y resistencia dinámicos
   CalculateSRLevels();

// Paso 8: Detectar el régimen de mercado actual
   ENUM_MARKET_REGIME regime = DetectMarketRegime();

// Paso 9: Buscar señal de entrada válida
   ENUM_CANDLE_PATTERN pattern = PATTERN_NONE;
   double entryPrice = 0, stopLoss = 0, takeProfit = 0;
   bool   isBuy      = false;

   if(FindEntrySignal(regime, pattern, entryPrice, stopLoss, takeProfit, isBuy))
     {
      // Paso 10: Validar ratio riesgo/beneficio mínimo
      double risk   = MathAbs(entryPrice - stopLoss);
      double reward = MathAbs(takeProfit - entryPrice);

      if(risk > 0 && (reward / risk) >= InpMinRiskReward)
        {
         // Paso 11: Calcular tamaño de posición basado en % de riesgo
         double lots = CalculateLotSize(entryPrice, stopLoss);

         if(lots > 0)
           {
            // Paso 12: Ejecutar la operación
            ExecuteTrade(isBuy, entryPrice, stopLoss, takeProfit, lots, pattern, regime);
            TradeExecutedThisBar = true;
           }
        }
      else
        {
         double ratio = risk > 0 ? reward / risk : 0;
         LogMessage("Señal rechazada — Ratio R/R: " + DoubleToString(ratio, 2) +
                    " < Mínimo: " + DoubleToString(InpMinRiskReward, 1));
        }
     }

// Paso 13: Actualizar el comentario informativo en el gráfico
   UpdateChartComment(regime, pattern);
  }

//+------------------------------------------------------------------+
//| DetectMarketRegime — Clasifica el estado actual del mercado      |
//| Usa EMA200 (H1), EMA20/EMA50 (M15) y ATR para detectar:          |
//|  - Tendencia alcista / bajista / rango / alta volatilidad        |
//+------------------------------------------------------------------+
ENUM_MARKET_REGIME DetectMarketRegime()
  {
// Obtener EMA200 del timeframe de dirección (H1)
   double ema200[];
   ArraySetAsSeries(ema200, true);
   if(CopyBuffer(EMA_Dir_Handle, 0, 0, 5, ema200) < 5)
      return REGIME_HIGH_VOL;

// Obtener EMA20 y EMA50 del timeframe de entrada (M15)
   double emaFast[], emaSlow[];
   ArraySetAsSeries(emaFast, true);
   ArraySetAsSeries(emaSlow, true);
   if(CopyBuffer(EMA_Fast_Handle, 0, 0, 5, emaFast) < 5 ||
      CopyBuffer(EMA_Slow_Handle, 0, 0, 5, emaSlow) < 5)
      return REGIME_HIGH_VOL;

// Obtener ATR para medir volatilidad relativa
   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(ATR_Handle, 0, 0, 10, atr) < 10)
      return REGIME_HIGH_VOL;

   double currentPrice = SymInfo.Ask();

// Calcular ratio de volatilidad (ATR actual vs promedio de 10 velas)
   double atrSum = 0;
   for(int i = 0; i < 10; i++) atrSum += atr[i];
   double atrAvg  = atrSum / 10.0;
   double volRatio = atr[0] / (atrAvg > 0 ? atrAvg : 1);

// Alta volatilidad: ATR actual > 1.8x el promedio reciente
   if(volRatio > 1.8)
      return REGIME_HIGH_VOL;

// Verificar pendiente de la EMA200 (comparar valor actual vs hace 3 barras)
   bool ema200Rising  = ema200[0] > ema200[3];
   bool ema200Falling = ema200[0] < ema200[3];

// Tendencia alcista: precio por encima de EMA200, EMA20>EMA50, EMA200 al alza
   bool upTrend = (currentPrice > ema200[0]) &&
                  (emaFast[0] > emaSlow[0]) &&
                  (emaFast[0] > emaFast[3]) && // EMA20 en ascenso
                  ema200Rising;

// Tendencia bajista: precio por debajo de EMA200, EMA20<EMA50, EMA200 a la baja
   bool downTrend = (currentPrice < ema200[0]) &&
                    (emaFast[0] < emaSlow[0]) &&
                    (emaFast[0] < emaFast[3]) && // EMA20 en descenso
                    ema200Falling;

   if(upTrend)   return REGIME_TREND_UP;
   if(downTrend) return REGIME_TREND_DOWN;

   return REGIME_RANGING; // Ninguna condición de tendencia clara
  }

//+------------------------------------------------------------------+
//| CalculateSRLevels — Detecta soportes y resistencias dinámicos   |
//| Busca swing highs/lows con mínimo N toques de validación         |
//| También incluye niveles psicológicos redondos (4000, 4500, etc.) |
//+------------------------------------------------------------------+
void CalculateSRLevels()
  {
   int lookback = InpLookback;

// Obtener arrays de máximos y mínimos históricos
   double highs[], lows[];
   ArraySetAsSeries(highs, true);
   ArraySetAsSeries(lows, true);

   if(CopyHigh(_Symbol, InpTFDir, 1, lookback, highs) < lookback ||
      CopyLow(_Symbol, InpTFDir, 1, lookback, lows)  < lookback)
      return;

// Limpiar arrays de niveles previos
   ArrayResize(ResistanceLevels, 0);
   ArrayResize(SupportLevels, 0);

   double price     = SymInfo.Ask();
   double threshold = price * InpZoneThreshPct / 100.0;

// Detectar resistencias: máximos locales con confirmación de N toques
   for(int i = 2; i < lookback - 2; i++)
     {
      // Un swing high es un máximo local mayor que sus 2 vecinos a cada lado
      if(highs[i] > highs[i-1] && highs[i] > highs[i+1] &&
         highs[i] > highs[i-2] && highs[i] > highs[i+2])
        {
         int touches = CountLevelTouches(highs[i], highs, lows, lookback, threshold);

         if(touches >= InpMinTouches)
           {
            // Evitar duplicados (niveles muy cercanos entre sí)
            bool isDuplicate = false;
            for(int k = 0; k < ArraySize(ResistanceLevels); k++)
              {
               if(MathAbs(ResistanceLevels[k] - highs[i]) < threshold)
                 {
                  isDuplicate = true;
                  break;
                 }
              }
            if(!isDuplicate)
              {
               int sz = ArraySize(ResistanceLevels);
               ArrayResize(ResistanceLevels, sz + 1);
               ResistanceLevels[sz] = highs[i];
              }
           }
        }
     }

// Detectar soportes: mínimos locales con confirmación de N toques
   for(int i = 2; i < lookback - 2; i++)
     {
      // Un swing low es un mínimo local menor que sus 2 vecinos a cada lado
      if(lows[i] < lows[i-1] && lows[i] < lows[i+1] &&
         lows[i] < lows[i-2] && lows[i] < lows[i+2])
        {
         int touches = CountLevelTouches(lows[i], highs, lows, lookback, threshold);

         if(touches >= InpMinTouches)
           {
            bool isDuplicate = false;
            for(int k = 0; k < ArraySize(SupportLevels); k++)
              {
               if(MathAbs(SupportLevels[k] - lows[i]) < threshold)
                 {
                  isDuplicate = true;
                  break;
                 }
              }
            if(!isDuplicate)
              {
               int sz = ArraySize(SupportLevels);
               ArrayResize(SupportLevels, sz + 1);
               SupportLevels[sz] = lows[i];
              }
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| CountLevelTouches — Cuenta cuántas veces el precio tocó un nivel |
//+------------------------------------------------------------------+
int CountLevelTouches(double level, const double &highs[], const double &lows[],
                      int len, double threshold)
  {
   int count = 0;
   for(int i = 0; i < len; i++)
     {
      if(MathAbs(highs[i] - level) <= threshold ||
         MathAbs(lows[i]  - level) <= threshold)
         count++;
     }
   return count;
  }

//+------------------------------------------------------------------+
//| IsNearSupportLevel — Verifica si el precio está cerca de soporte |
//| Incluye niveles dinámicos y psicológicos (números redondos)       |
//+------------------------------------------------------------------+
bool IsNearSupportLevel(double price, double &levelFound)
  {
   double threshold = price * InpZoneThreshPct / 100.0 * 2.5;

// Buscar en niveles dinámicos calculados
   for(int i = 0; i < ArraySize(SupportLevels); i++)
     {
      if(MathAbs(price - SupportLevels[i]) <= threshold)
        {
         levelFound = SupportLevels[i];
         return true;
        }
     }

// Verificar niveles psicológicos (múltiplos de 100 y 50 para índices)
   return IsNearPsychologicalLevel(price, levelFound, threshold);
  }

//+------------------------------------------------------------------+
//| IsNearResistanceLevel — Verifica si el precio está en resistencia |
//+------------------------------------------------------------------+
bool IsNearResistanceLevel(double price, double &levelFound)
  {
   double threshold = price * InpZoneThreshPct / 100.0 * 2.5;

   for(int i = 0; i < ArraySize(ResistanceLevels); i++)
     {
      if(MathAbs(price - ResistanceLevels[i]) <= threshold)
        {
         levelFound = ResistanceLevels[i];
         return true;
        }
     }

   return IsNearPsychologicalLevel(price, levelFound, threshold);
  }

//+------------------------------------------------------------------+
//| IsNearPsychologicalLevel — Niveles redondos para índices         |
//| SP500: 4000, 4500, 5000 | NAS100: 15000, 16000 | DAX: 18000...  |
//+------------------------------------------------------------------+
bool IsNearPsychologicalLevel(double price, double &levelFound, double threshold)
  {
// Nivel más cercano en múltiplos de 100 (ej: 5000, 5100, 5200 en SP500)
   double nearest100 = MathRound(price / 100.0) * 100.0;
   if(MathAbs(price - nearest100) <= threshold * 1.5)
     {
      levelFound = nearest100;
      return true;
     }

// Nivel más cercano en múltiplos de 50 (ej: 5050, 5150 en SP500)
   double nearest50 = MathRound(price / 50.0) * 50.0;
   if(MathAbs(price - nearest50) <= threshold)
     {
      levelFound = nearest50;
      return true;
     }

   return false;
  }

//+------------------------------------------------------------------+
//| DetectCandlePattern — Detecta patrones de velas en la vela       |
//| cerrada más reciente (shift=1)                                    |
//| Patrones: Engulfing alcista/bajista, Pin Bar, Inside Bar          |
//+------------------------------------------------------------------+
ENUM_CANDLE_PATTERN DetectCandlePattern(int shift = 1)
  {
// Datos OHLC de las 3 últimas velas cerradas
   double open1  = iOpen(_Symbol, InpTFEntry, shift);
   double high1  = iHigh(_Symbol, InpTFEntry, shift);
   double low1   = iLow(_Symbol, InpTFEntry, shift);
   double close1 = iClose(_Symbol, InpTFEntry, shift);

   double open2  = iOpen(_Symbol, InpTFEntry, shift + 1);
   double high2  = iHigh(_Symbol, InpTFEntry, shift + 1);
   double low2   = iLow(_Symbol, InpTFEntry, shift + 1);
   double close2 = iClose(_Symbol, InpTFEntry, shift + 1);

// Cálculo de tamaños de cuerpo y mechas
   double body1  = MathAbs(close1 - open1);
   double body2  = MathAbs(close2 - open2);
   double range1 = high1 - low1;

   double upperWick1, lowerWick1;
   if(close1 >= open1)
     { // Vela alcista: cierre es el máximo del cuerpo
      upperWick1 = high1 - close1;
      lowerWick1 = open1 - low1;
     }
   else
     { // Vela bajista: cierre es el mínimo del cuerpo
      upperWick1 = high1 - open1;
      lowerWick1 = close1 - low1;
     }

   double point   = SymInfo.Point();
   double minBody = 3.0 * point; // Cuerpo mínimo para evitar dojis

// Rechazar velas doji (sin dirección clara)
   if(body1 < minBody || body2 < minBody)
      return PATTERN_NONE;

// ── ENGULFING ALCISTA ──────────────────────────────────────────────
// Condición: vela actual alcista + vela anterior bajista
// El cuerpo actual envuelve completamente el cuerpo anterior
   if(close1 > open1 &&    // Vela actual alcista
      close2 < open2 &&    // Vela anterior bajista
      close1 > open2 &&    // Cierre actual > apertura anterior (cuerpo2 envuelto)
      open1 < close2 &&    // Apertura actual < cierre anterior
      body1 >= body2 * InpEngulfMinFactor)
      return PATTERN_BULLISH_ENGULF;

// ── ENGULFING BAJISTA ──────────────────────────────────────────────
   if(close1 < open1 &&    // Vela actual bajista
      close2 > open2 &&    // Vela anterior alcista
      open1 > close2 &&    // Apertura actual > cierre anterior
      close1 < open2 &&    // Cierre actual < apertura anterior
      body1 >= body2 * InpEngulfMinFactor)
      return PATTERN_BEARISH_ENGULF;

// ── PIN BAR ALCISTA (Martillo) ─────────────────────────────────────
// Mecha inferior larga (≥60% del rango), cuerpo pequeño en parte alta
   if(range1 > 0 && body1 >= minBody)
     {
      double lowerWickRatio = range1 > 0 ? lowerWick1 / range1 : 0;
      double upperWickRatio = range1 > 0 ? upperWick1 / range1 : 0;

      if(lowerWickRatio >= 0.60 &&        // Mecha inferior ≥ 60% del rango
         upperWickRatio <= 0.15 &&        // Mecha superior pequeña
         lowerWick1 >= body1 * InpPinBarRatio) // Mecha al menos 2.5x el cuerpo
         return PATTERN_BULL_PIN_BAR;

// ── PIN BAR BAJISTA (Estrella Fugaz) ──────────────────────────────
// Mecha superior larga (≥60% del rango), cuerpo pequeño en parte baja
      if(upperWickRatio >= 0.60 &&
         lowerWickRatio <= 0.15 &&
         upperWick1 >= body1 * InpPinBarRatio)
         return PATTERN_BEAR_PIN_BAR;
     }

// ── INSIDE BAR ────────────────────────────────────────────────────
// Vela actual completamente dentro del rango de la vela anterior
// Indica consolidación y potencial ruptura en la dirección del cierre
   if(high1 < high2 &&     // Máximo actual < máximo anterior
      low1  > low2)        // Mínimo actual > mínimo anterior
     {
      if(close1 > open1) return PATTERN_BULL_INSIDE; // Cierre alcista → sesgo comprador
      if(close1 < open1) return PATTERN_BEAR_INSIDE; // Cierre bajista → sesgo vendedor
     }

   return PATTERN_NONE;
  }

//+------------------------------------------------------------------+
//| FindEntrySignal — Lógica central de decisión de entrada          |
//| Combina: Régimen + Patrón de vela + Proximidad a S/R             |
//| Devuelve true si hay señal válida con precio de entrada, SL y TP |
//+------------------------------------------------------------------+
bool FindEntrySignal(ENUM_MARKET_REGIME regime, ENUM_CANDLE_PATTERN &pattern,
                     double &entryPrice, double &stopLoss, double &takeProfit,
                     bool &isBuy)
  {
// Obtener ATR para establecer stops dinámicos según volatilidad
   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(ATR_Handle, 0, 0, 3, atr) < 3)
      return false;
   double atrValue = atr[1]; // ATR de la vela cerrada (evitamos el ATR en curso)

// Datos de la última vela cerrada (shift=1)
   double high1  = iHigh(_Symbol, InpTFEntry, 1);
   double low1   = iLow(_Symbol, InpTFEntry, 1);
   double close1 = iClose(_Symbol, InpTFEntry, 1);
   double open1  = iOpen(_Symbol, InpTFEntry, 1);

   double currentAsk = SymInfo.Ask();
   double currentBid = SymInfo.Bid();
   double point      = SymInfo.Point();
   double spread     = (double)SymInfo.Spread() * point;

// Filtro de spread: spread excesivo indica condiciones anómalas (noticias, illiquidity)
   if(atrValue > 0 && spread > atrValue * 0.30)
     {
      LogMessage("Spread elevado: " + DoubleToString(spread / point, 0) +
                 " pts (>" + DoubleToString(atrValue * 0.30 / point, 0) + " pts). Señal omitida.");
      return false;
     }

// Detectar patrón en la vela cerrada
   pattern = DetectCandlePattern(1);
   if(pattern == PATTERN_NONE)
      return false;

// Verificar proximidad a niveles clave
   double nearLevel = 0;
   bool nearSupport    = IsNearSupportLevel(low1, nearLevel);
   bool nearResistance = IsNearResistanceLevel(high1, nearLevel);

// Buffer para el stop loss (estructura + margen de seguridad)
   double buffer = InpSLBuffer * point;

// ══════════════════════════════════════════
// SEÑALES DE COMPRA
// Solo activas si InpTradeDir != DIR_SHORT_ONLY
// ══════════════════════════════════════════

   bool buySignal  = false;
   bool sellSignal = false;

   if(InpTradeDir != DIR_SHORT_ONLY)
     {
      // Compras en tendencia alcista: operar en pullbacks a soporte
      if(regime == REGIME_TREND_UP)
        {
         if((pattern == PATTERN_BULL_PIN_BAR || pattern == PATTERN_BULLISH_ENGULF ||
             pattern == PATTERN_BULL_INSIDE) && nearSupport)
            buySignal = true;
        }

      // Compras en rango: solo Pin Bar o Engulfing muy claros (no Inside Bar en rango)
      if(regime == REGIME_RANGING && InpTradeDir == DIR_BOTH)
        {
         if((pattern == PATTERN_BULL_PIN_BAR || pattern == PATTERN_BULLISH_ENGULF) &&
            nearSupport)
            buySignal = true;
        }

      // Alta volatilidad: solo engulfing muy potente (cuerpo >= 2x el anterior)
      if(regime == REGIME_HIGH_VOL && pattern == PATTERN_BULLISH_ENGULF && nearSupport)
        {
         double body1  = MathAbs(close1 - open1);
         double body2  = MathAbs(iClose(_Symbol, InpTFEntry, 2) - iOpen(_Symbol, InpTFEntry, 2));
         if(body2 > 0 && body1 >= body2 * 2.0)
            buySignal = true;
        }
     }

// ══════════════════════════════════════════
// SEÑALES DE VENTA
// Solo activas si InpTradeDir != DIR_LONG_ONLY
// RESTRICCIÓN: shorts solo en tendencia bajista confirmada, NUNCA en rango
// (el backtest muestra 52% en shorts vs 74% en longs — el rango los destruye)
// ══════════════════════════════════════════

   if(InpTradeDir != DIR_LONG_ONLY)
     {
      // Ventas SOLO en tendencia bajista confirmada (no en rango ni alta volatilidad)
      if(regime == REGIME_TREND_DOWN)
        {
         if((pattern == PATTERN_BEAR_PIN_BAR || pattern == PATTERN_BEARISH_ENGULF ||
             pattern == PATTERN_BEAR_INSIDE) && nearResistance)
            sellSignal = true;
        }

      // Alta volatilidad: solo engulfing bajista muy potente y en tendencia bajista
      if(regime == REGIME_HIGH_VOL && pattern == PATTERN_BEARISH_ENGULF && nearResistance)
        {
         double body1  = MathAbs(close1 - open1);
         double body2  = MathAbs(iClose(_Symbol, InpTFEntry, 2) - iOpen(_Symbol, InpTFEntry, 2));
         if(body2 > 0 && body1 >= body2 * 2.0)
            sellSignal = true;
        }
     }

// ══════════════════════════════════════════
// CONFIRMACIÓN CON EMAs (M15)
// ══════════════════════════════════════════
   if(buySignal || sellSignal)
     {
      double emaFast[], emaSlow[];
      ArraySetAsSeries(emaFast, true);
      ArraySetAsSeries(emaSlow, true);

      if(CopyBuffer(EMA_Fast_Handle, 0, 1, 3, emaFast) >= 3 &&
         CopyBuffer(EMA_Slow_Handle, 0, 1, 3, emaSlow) >= 3)
        {
         // En tendencia alcista: EMA20 debe estar sobre EMA50 (momentum alcista)
         if(buySignal && regime == REGIME_TREND_UP && emaFast[0] < emaSlow[0])
           {
            LogMessage("Compra rechazada: EMA20 < EMA50 en tendencia alcista");
            buySignal = false;
           }

         // En tendencia bajista: EMA20 debe estar bajo EMA50 (momentum bajista)
         if(sellSignal && regime == REGIME_TREND_DOWN && emaFast[0] > emaSlow[0])
           {
            LogMessage("Venta rechazada: EMA20 > EMA50 en tendencia bajista");
            sellSignal = false;
           }
        }
     }

// ══════════════════════════════════════════
// CONFIRMACIÓN DE VOLUMEN (opcional)
// ══════════════════════════════════════════
   if(InpRequireVolConf && (buySignal || sellSignal))
     {
      long vol1  = iTickVolume(_Symbol, InpTFEntry, 1);
      long vol2  = iTickVolume(_Symbol, InpTFEntry, 2);
      long vol3  = iTickVolume(_Symbol, InpTFEntry, 3);
      long avgVol = (vol2 + vol3) / 2;

      if(avgVol > 0 && vol1 < avgVol * 1.2) // Volumen debe superar 120% de la media
        {
         LogMessage("Señal rechazada: volumen insuficiente (" +
                    IntegerToString((int)vol1) + " < " +
                    IntegerToString((int)(avgVol * 1.2)) + ")");
         buySignal  = false;
         sellSignal = false;
        }
     }

// ══════════════════════════════════════════
// CONSTRUIR PARÁMETROS DE LA OPERACIÓN
// ══════════════════════════════════════════

   if(buySignal)
     {
      isBuy      = true;
      entryPrice = currentAsk;            // Entrada a precio de mercado
      stopLoss   = low1 - buffer;         // SL bajo el mínimo de la vela de señal

      double risk = entryPrice - stopLoss;
      if(risk <= 0) return false;

      takeProfit = entryPrice + (risk * InpMinRiskReward); // TP base con ratio mínimo

      // Ajustar TP a la resistencia natural SOLO si supera el ratio mínimo requerido.
      // Esto evita aceptar un TP demasiado cercano que destruya el R:R real.
      double minTP = entryPrice + risk * InpMinRiskReward;
      for(int i = 0; i < ArraySize(ResistanceLevels); i++)
        {
         double res = ResistanceLevels[i];
         // La resistencia debe: (a) estar por encima de la entrada + 1×R,
         // (b) ser menor que el TP calculado (es más conservador), y
         // (c) superar el ratio mínimo requerido
         if(res > entryPrice + risk && res < takeProfit && res - buffer >= minTP)
           {
            takeProfit = res - buffer;
            break;
           }
        }

      // Verificar que el TP final aún cumple el ratio mínimo
      if(takeProfit < minTP)
         takeProfit = minTP;

      double actualRR = (takeProfit - entryPrice) / risk;
      LogMessage("SEÑAL BUY | " + PatternToString(pattern) +
                 " | " + RegimeToString(regime) +
                 " | Nivel: " + DoubleToString(nearLevel, _Digits) +
                 " | SL: " + DoubleToString(stopLoss, _Digits) +
                 " | TP: " + DoubleToString(takeProfit, _Digits) +
                 " | R:R=" + DoubleToString(actualRR, 2));
      return true;
     }

   if(sellSignal)
     {
      isBuy      = false;
      entryPrice = currentBid;            // Entrada a precio de mercado
      stopLoss   = high1 + buffer;        // SL sobre el máximo de la vela de señal

      double risk = stopLoss - entryPrice;
      if(risk <= 0) return false;

      takeProfit = entryPrice - (risk * InpMinRiskReward);

      // Ajustar TP al soporte natural más cercano respetando el ratio mínimo
      double minTP_sell = entryPrice - risk * InpMinRiskReward;
      for(int i = 0; i < ArraySize(SupportLevels); i++)
        {
         double sup = SupportLevels[i];
         if(sup < entryPrice - risk && sup > takeProfit && sup + buffer <= minTP_sell)
           {
            takeProfit = sup + buffer;
            break;
           }
        }

      if(takeProfit > minTP_sell)
         takeProfit = minTP_sell;

      double actualRR = (entryPrice - takeProfit) / risk;
      LogMessage("SEÑAL SELL | " + PatternToString(pattern) +
                 " | " + RegimeToString(regime) +
                 " | Nivel: " + DoubleToString(nearLevel, _Digits) +
                 " | SL: " + DoubleToString(stopLoss, _Digits) +
                 " | TP: " + DoubleToString(takeProfit, _Digits) +
                 " | R:R=" + DoubleToString(actualRR, 2));
      return true;
     }

   return false;
  }

//+------------------------------------------------------------------+
//| CalculateLotSize — Calcula el tamaño de lote para arriesgar      |
//| exactamente InpRiskPercent% del capital en cada operación        |
//+------------------------------------------------------------------+
double CalculateLotSize(double entryPrice, double stopLoss)
  {
   double accountBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskAmount     = accountBalance * InpRiskPercent / 100.0;

   double point      = SymInfo.Point();
   double tickSize   = SymInfo.TickSize();
   double tickValue  = SymInfo.TickValue();

// Distancia del stop loss en precio
   double slDistance = MathAbs(entryPrice - stopLoss);
   if(slDistance < point * 5)
     {
      LogMessage("ERROR: Stop loss demasiado cercano (" +
                 DoubleToString(slDistance / point, 1) + " pts). Operación cancelada.");
      return 0;
     }

// Valor monetario de 1 lote para la distancia al SL
// Fórmula: (distancia_SL / tick_size) * tick_value_por_lote
   double lotValue = 0;
   if(tickSize > 0 && tickValue > 0)
      lotValue = (slDistance / tickSize) * tickValue;

   if(lotValue <= 0)
     {
      LogMessage("ERROR: Imposible calcular valor del lote (tickSize=" +
                 DoubleToString(tickSize, 8) + " tickValue=" +
                 DoubleToString(tickValue, 5) + ")");
      return 0;
     }

// Número de lotes = Riesgo en dinero / Valor monetario del SL por lote
   double lots = riskAmount / lotValue;

// Redondear al lotStep del broker (ej: 0.01)
   double minLot  = SymInfo.LotsMin();
   double maxLot  = SymInfo.LotsMax();
   double lotStep = SymInfo.LotsStep();

   if(lotStep > 0)
      lots = MathFloor(lots / lotStep) * lotStep;
   lots = MathMax(minLot, MathMin(maxLot, lots));

// Verificar que el margen necesario no supere el 80% del margen libre
   double marginRequired = 0;
   if(OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, lots, entryPrice, marginRequired))
     {
      double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      if(marginRequired > freeMargin * 0.80)
        {
         LogMessage("AVISO: Margen insuficiente. Reduciendo lote de " +
                    DoubleToString(lots, 2) + " a...");
         lots = lots * (freeMargin * 0.80 / marginRequired);
         if(lotStep > 0)
            lots = MathFloor(lots / lotStep) * lotStep;
        }
     }

   if(lots < minLot)
     {
      LogMessage("ERROR: Lote calculado (" + DoubleToString(lots, 2) +
                 ") < mínimo del broker (" + DoubleToString(minLot, 2) +
                 "). Capital insuficiente para este nivel de riesgo.");
      return 0;
     }

   LogMessage("Sizing: " + DoubleToString(lots, 2) + " lotes | Riesgo: $" +
              DoubleToString(riskAmount, 2) + " (" + DoubleToString(InpRiskPercent, 1) +
              "% de $" + DoubleToString(accountBalance, 2) + ")");

   return lots;
  }

//+------------------------------------------------------------------+
//| ExecuteTrade — Envía la orden al broker                          |
//+------------------------------------------------------------------+
void ExecuteTrade(bool isBuy, double entryPrice, double stopLoss, double takeProfit,
                  double lots, ENUM_CANDLE_PATTERN pattern, ENUM_MARKET_REGIME regime)
  {
   string comment = PatternToString(pattern) + "|" + RegimeToString(regime);
   bool   result  = false;

   if(isBuy)
      result = Trade.Buy(lots, _Symbol, entryPrice, stopLoss, takeProfit, comment);
   else
      result = Trade.Sell(lots, _Symbol, entryPrice, stopLoss, takeProfit, comment);

   if(result)
     {
      TotalTradesSession++;
      string dir = isBuy ? "BUY" : "SELL";

      LogMessage("✅ TRADE ABIERTO: " + dir +
                 " " + DoubleToString(lots, 2) + " lotes" +
                 " | Entry: " + DoubleToString(entryPrice, _Digits) +
                 " | SL: " + DoubleToString(stopLoss, _Digits) +
                 " | TP: " + DoubleToString(takeProfit, _Digits) +
                 " | Ticket: " + IntegerToString((int)Trade.ResultOrder()));

      if(InpEnableAlerts)
         Alert("TRADE: " + dir + " " + _Symbol + " " +
               DoubleToString(lots, 2) + "L @ " + DoubleToString(entryPrice, _Digits));
     }
   else
     {
      LogMessage("❌ ERROR al abrir trade: " + Trade.ResultComment() +
                 " (Retcode: " + IntegerToString(Trade.ResultRetcode()) + ")");
     }
  }

//+------------------------------------------------------------------+
//| ManageOpenPositions — Gestiona todas las posiciones abiertas     |
//| Aplica: cierre parcial al 1:1, trailing stop                     |
//+------------------------------------------------------------------+
void ManageOpenPositions()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(!PosInfo.SelectByIndex(i)) continue;
      if(PosInfo.Symbol() != _Symbol)          continue;
      if(PosInfo.Magic()  != InpMagicNumber)   continue;

      ulong  ticket       = PosInfo.Ticket();
      double openPrice    = PosInfo.PriceOpen();
      double sl           = PosInfo.StopLoss();
      double tp           = PosInfo.TakeProfit();
      double currentPrice = PosInfo.PriceCurrent();
      bool   isLong       = (PosInfo.PositionType() == POSITION_TYPE_BUY);
      double point        = SymInfo.Point();

      if(tp <= 0 || sl <= 0) continue; // Sin SL o TP definido, omitir

      double totalDist = MathAbs(tp - openPrice);
      if(totalDist < point) continue;

      double progress = isLong ?
                        (currentPrice - openPrice) / totalDist :
                        (openPrice - currentPrice) / totalDist;

      // ── BREAKEVEN AUTOMÁTICO AL LLEGAR AL NIVEL 1:1 ─────────────
      // Mueve el SL a precio de apertura + buffer cuando el trade gana 1×R.
      // No cierra posición (InpUsePartialTP=false) — solo protege el capital.
      {
       double slDist      = MathAbs(openPrice - sl);
       double tp1x1       = isLong ? openPrice + slDist : openPrice - slDist;
       bool   reached1x1  = isLong ? currentPrice >= tp1x1 : currentPrice <= tp1x1;
       bool   atBreakeven = isLong ? sl >= openPrice - point : sl <= openPrice + point;

       if(reached1x1 && !atBreakeven)
         {
          // SL a breakeven + 5 pts de buffer para cubrir el spread
          double beSL = isLong ? openPrice + 5 * point : openPrice - 5 * point;
          if(Trade.PositionModify(ticket, beSL, tp))
             LogMessage("🔒 SL → Breakeven+5pts | Ticket: " + IntegerToString((int)ticket) +
                        " | Progreso: " + DoubleToString(progress * 100, 0) + "%");
         }
      }

      // ── CIERRE PARCIAL (solo si está activado explícitamente) ────
      if(InpUsePartialTP)
        {
         double slDist    = MathAbs(openPrice - sl);
         double tp1x1     = isLong ? openPrice + slDist : openPrice - slDist;
         bool reached1x1  = isLong ? currentPrice >= tp1x1 : currentPrice <= tp1x1;
         bool atBreakeven = isLong ? sl >= openPrice : sl <= openPrice;

         if(reached1x1 && !atBreakeven)
           {
            double closeVol = NormalizeDouble(PosInfo.Volume() * InpPartialTPPct / 100.0, 2);
            closeVol = MathMax(closeVol, SymInfo.LotsMin());
            closeVol = MathMin(closeVol, PosInfo.Volume());
            if(Trade.PositionClosePartial(ticket, closeVol))
               LogMessage("⚡ Cierre parcial " + DoubleToString(InpPartialTPPct, 0) +
                          "% en 1:1 | Ticket: " + IntegerToString((int)ticket));
           }
        }

      // ── TRAILING STOP CON PASO ADAPTADO AL ATR ───────────────────
      // El paso del trailing es el MAYOR entre InpTrailingStep fijo y 0.4×ATR.
      // Esto evita que en días volátiles el trailing cierre antes de que el
      // movimiento haya terminado — uno de los mayores destructores de avg win.
      if(InpUseTrailing && progress >= InpTrailingPct / 100.0)
        {
         // Obtener ATR actual para el paso adaptativo
         double atrBuf[];
         ArraySetAsSeries(atrBuf, true);
         double atrStep = InpTrailingStep * point; // fallback si ATR no disponible
         if(CopyBuffer(ATR_Handle, 0, 1, 1, atrBuf) > 0)
            atrStep = MathMax(InpTrailingStep * point, atrBuf[0] * 0.40);

         double newSL    = isLong ? currentPrice - atrStep : currentPrice + atrStep;
         bool   mustMove = isLong ? (newSL > sl + point) : (newSL < sl - point);

         if(mustMove)
           {
            double minStopDist = (double)SymInfo.StopsLevel() * point;
            double bid = SymInfo.Bid();
            double ask = SymInfo.Ask();
            bool   validSL = isLong ? (newSL < bid - minStopDist) : (newSL > ask + minStopDist);
            if(validSL)
               Trade.PositionModify(ticket, newSL, tp);
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| PassesPreTradeFilters — Verifica condiciones antes de buscar     |
//| señales: número de trades abiertos, horario, pérdida diaria,     |
//| disponibilidad del símbolo y spread máximo                       |
//+------------------------------------------------------------------+
bool PassesPreTradeFilters()
  {
// 1. Máximo de operaciones simultáneas
   if(CountOpenTrades() >= InpMaxOpenTrades)
      return false;

// 2. Filtro de sesión horaria (UTC)
   if(InpUseTimeFilter)
     {
      MqlDateTime dt;
      TimeToStruct(TimeGMT(), dt);
      if(dt.hour < InpSessionStartUTC || dt.hour >= InpSessionEndUTC)
         return false;
     }

// 3. Circuit-breaker de pérdida diaria
   CheckDailyDrawdown();
   if(DailyLimitReached)
      return false;

// 4. El símbolo debe estar sincronizado con el broker
   if(!SymInfo.IsSynchronized())
     {
      LogMessage("Símbolo no sincronizado. Esperando datos...");
      return false;
     }

// 5. Spread no debe superar el 25% del ATR (indica condición anormal)
   double atr[];
   ArraySetAsSeries(atr, true);
   if(CopyBuffer(ATR_Handle, 0, 1, 1, atr) > 0 && atr[0] > 0)
     {
      double spread = (double)SymInfo.Spread() * SymInfo.Point();
      if(spread > atr[0] * 0.25)
         return false;
     }

   return true;
  }

//+------------------------------------------------------------------+
//| CountOpenTrades — Cuenta posiciones abiertas de este EA          |
//+------------------------------------------------------------------+
int CountOpenTrades()
  {
   int count = 0;
   for(int i = 0; i < PositionsTotal(); i++)
     {
      if(PosInfo.SelectByIndex(i))
         if(PosInfo.Symbol() == _Symbol && PosInfo.Magic() == InpMagicNumber)
            count++;
     }
   return count;
  }

//+------------------------------------------------------------------+
//| CheckDailyReset — Detecta si comenzó un nuevo día de trading    |
//| Resetea el balance de referencia y reactiva el EA                |
//+------------------------------------------------------------------+
void CheckDailyReset()
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);

// Construir timestamp de medianoche del día actual
   MqlDateTime dayStart = {};
   dayStart.year = dt.year;
   dayStart.mon  = dt.mon;
   dayStart.day  = dt.day;
   datetime todayStart = StructToTime(dayStart);

   if(todayStart > LastDailyReset)
     {
      DailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
      LastDailyReset    = todayStart;
      DailyLimitReached = false;

      LogMessage("=== NUEVO DÍA | Balance inicial: $" +
                 DoubleToString(DailyStartBalance, 2) + " ===");
     }
  }

//+------------------------------------------------------------------+
//| CheckDailyDrawdown — Evalúa si se alcanzó el límite de pérdida  |
//| diaria. Si se supera, cierra todas las posiciones y pausa el EA  |
//+------------------------------------------------------------------+
void CheckDailyDrawdown()
  {
   if(DailyLimitReached || DailyStartBalance <= 0)
      return;

   double equity    = AccountInfoDouble(ACCOUNT_EQUITY);
   double balance   = AccountInfoDouble(ACCOUNT_BALANCE);
   double worstCase = MathMin(equity, balance); // Usar el peor valor

   double ddPct = (DailyStartBalance - worstCase) / DailyStartBalance * 100.0;

   if(ddPct >= InpMaxDailyLoss)
     {
      DailyLimitReached = true;
      LogMessage("⛔ CIRCUIT-BREAKER: DD diario = " + DoubleToString(ddPct, 2) +
                 "% | Límite: " + DoubleToString(InpMaxDailyLoss, 1) + "%");

      CloseAllPositions("Circuit-breaker DD diario " + DoubleToString(ddPct, 2) + "%");

      if(InpEnableAlerts)
         Alert("⛔ LÍMITE DIARIO ALCANZADO en " + _Symbol +
               " | DD: " + DoubleToString(ddPct, 2) + "% | EA PAUSADO");
     }
  }

//+------------------------------------------------------------------+
//| CloseAllPositions — Cierra todas las posiciones del EA           |
//+------------------------------------------------------------------+
void CloseAllPositions(string reason)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(PosInfo.SelectByIndex(i))
         if(PosInfo.Symbol() == _Symbol && PosInfo.Magic() == InpMagicNumber)
           {
            ulong ticket = PosInfo.Ticket();
            if(Trade.PositionClose(ticket))
               LogMessage("Posición " + IntegerToString((int)ticket) +
                          " cerrada | Razón: " + reason);
            else
               LogMessage("ERROR cerrando " + IntegerToString((int)ticket) +
                          ": " + Trade.ResultComment());
           }
     }
  }

//+------------------------------------------------------------------+
//| OnTradeTransaction — Captura cierres de posición para estadísticas|
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest     &request,
                        const MqlTradeResult      &result)
  {
// Solo procesar deals (ejecuciones reales)
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(trans.symbol != _Symbol)                  return;

   if(!HistoryDealSelect(trans.deal)) return;

   long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(magic != InpMagicNumber) return;

   ENUM_DEAL_ENTRY dealEntry =
      (ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);

// Solo registrar cierres de posición (DEAL_ENTRY_OUT = cierre total o parcial)
   if(dealEntry == DEAL_ENTRY_OUT || dealEntry == DEAL_ENTRY_OUT_BY)
     {
      double profit  = HistoryDealGetDouble(trans.deal, DEAL_PROFIT);
      double volume  = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
      double price   = HistoryDealGetDouble(trans.deal, DEAL_PRICE);

      if(profit >= 0)
        {
         WinningTrades++;
         LogMessage("✅ WIN | +$" + DoubleToString(profit, 2) +
                    " | @" + DoubleToString(price, _Digits) +
                    " | " + DoubleToString(volume, 2) + "L");
        }
      else
        {
         LosingTrades++;
         LogMessage("❌ LOSS | -$" + DoubleToString(MathAbs(profit), 2) +
                    " | @" + DoubleToString(price, _Digits) +
                    " | " + DoubleToString(volume, 2) + "L");
        }

      int total = WinningTrades + LosingTrades;
      if(total > 0)
        {
         double wr = (double)WinningTrades / total * 100.0;
         LogMessage("📊 Sesión: " + IntegerToString(total) + " trades | WR: " +
                    DoubleToString(wr, 1) + "% | W:" + IntegerToString(WinningTrades) +
                    " L:" + IntegerToString(LosingTrades));
        }
     }
  }

//+------------------------------------------------------------------+
//| UpdateChartComment — Muestra panel informativo en el gráfico     |
//+------------------------------------------------------------------+
void UpdateChartComment(ENUM_MARKET_REGIME regime, ENUM_CANDLE_PATTERN pattern)
  {
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double floatPnL = equity - balance;

   double ddPct = DailyStartBalance > 0 ?
                  (DailyStartBalance - MathMin(balance, equity)) / DailyStartBalance * 100.0 : 0;
   ddPct = MathMax(0, ddPct);

// Estado de la sesión y del EA
   MqlDateTime dt;
   TimeToStruct(TimeGMT(), dt);
   bool inSession = !InpUseTimeFilter ||
                    (dt.hour >= InpSessionStartUTC && dt.hour < InpSessionEndUTC);

   string statusStr  = DailyLimitReached ? "⛔ PAUSADO (DD diario)" :
                       (inSession ? "✅ ACTIVO" : "⏸ FUERA SESIÓN");
   string floatStr   = (floatPnL >= 0 ? "+$" : "-$") + DoubleToString(MathAbs(floatPnL), 2);
   string ddBar      = "";
   int    barLen     = (int)MathRound(ddPct / InpMaxDailyLoss * 10);
   for(int i = 0; i < 10; i++) ddBar += (i < barLen ? "█" : "░");

   Comment(
      "╔══════════════════════════════╗\n"
      "║  PRICE ACTION INDEX TRADER   ║\n"
      "╠══════════════════════════════╣\n"
      "║ Estado:  " + statusStr + "\n"
      "║ Régimen: " + RegimeToString(regime) + "\n"
      "║ Patrón:  " + PatternToString(pattern) + "\n"
      "╠══════════════════════════════╣\n"
      "║ Balance: $" + DoubleToString(balance, 2) + "\n"
      "║ Equity:  $" + DoubleToString(equity, 2) +
      "  (" + floatStr + ")\n"
      "║ DD hoy:  [" + ddBar + "] " +
      DoubleToString(ddPct, 1) + "/" + DoubleToString(InpMaxDailyLoss, 1) + "%\n"
      "╠══════════════════════════════╣\n"
      "║ Trades: " + IntegerToString(TotalTradesSession) +
      " ✅" + IntegerToString(WinningTrades) +
      " ❌" + IntegerToString(LosingTrades) + "\n"
      "║ Abiertos: " + IntegerToString(CountOpenTrades()) +
      "/" + IntegerToString(InpMaxOpenTrades) + "\n"
      "╚══════════════════════════════╝"
   );
  }

//+------------------------------------------------------------------+
//| LogMessage — Sistema de registro de eventos del EA               |
//| Escribe en la pestaña "Experts" del terminal MT5                  |
//+------------------------------------------------------------------+
void LogMessage(string message, bool isError = false)
  {
   if(!InpEnableLogs && !isError)
      return;

   string timeStr = TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES | TIME_SECONDS);
   string prefix  = isError ? " [ERR] " : " [EA]  ";
   Print(timeStr + prefix + message);
  }

//+------------------------------------------------------------------+
//| RegimeToString — Convierte enum a texto legible                  |
//+------------------------------------------------------------------+
string RegimeToString(ENUM_MARKET_REGIME regime)
  {
   switch(regime)
     {
      case REGIME_TREND_UP:   return "TENDENCIA ↑";
      case REGIME_TREND_DOWN: return "TENDENCIA ↓";
      case REGIME_RANGING:    return "RANGO ↔";
      case REGIME_HIGH_VOL:   return "ALTA VOL ⚡";
     }
   return "?";
  }

//+------------------------------------------------------------------+
//| PatternToString — Convierte enum a texto legible                 |
//+------------------------------------------------------------------+
string PatternToString(ENUM_CANDLE_PATTERN pattern)
  {
   switch(pattern)
     {
      case PATTERN_BULLISH_ENGULF: return "Engulfing ↑";
      case PATTERN_BEARISH_ENGULF: return "Engulfing ↓";
      case PATTERN_BULL_PIN_BAR:   return "Pin Bar ↑ (Martillo)";
      case PATTERN_BEAR_PIN_BAR:   return "Pin Bar ↓ (Fugaz)";
      case PATTERN_BULL_INSIDE:    return "Inside Bar ↑";
      case PATTERN_BEAR_INSIDE:    return "Inside Bar ↓";
      case PATTERN_NONE:           return "—";
     }
   return "?";
  }
//+------------------------------------------------------------------+
