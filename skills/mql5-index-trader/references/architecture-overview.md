# Arquitectura del EA: Price Action Index Trader

## Módulos Principales

```
┌─────────────────────────────────────────────────────────────────┐
│                    OnTick() — Bucle principal                    │
│  Cada tick: gestión posiciones → nueva vela → filtros → señal   │
└────────────────────────────┬────────────────────────────────────┘
                             │
         ┌───────────────────┼───────────────────┐
         ▼                   ▼                   ▼
 ┌───────────────┐  ┌────────────────┐  ┌───────────────────┐
 │  1. RÉGIMEN   │  │  2. NIVELES    │  │  3. PATRONES      │
 │  DE MERCADO   │  │  S/R DINÁMICOS │  │  DE VELAS         │
 │               │  │                │  │                   │
 │ EMA200 (H1)   │  │ Swing Highs    │  │ Engulfing ↑↓      │
 │ EMA50  (M15)  │  │ Swing Lows     │  │ Pin Bar ↑↓        │
 │ EMA20  (M15)  │  │ Psicológicos   │  │ Inside Bar ↑↓     │
 │ ATR (volatil.)│  │ (100s y 50s)   │  │ (shift=1: cerrada)│
 └───────┬───────┘  └───────┬────────┘  └─────────┬─────────┘
         │                  │                      │
         └──────────────────┼──────────────────────┘
                            ▼
                 ┌──────────────────────┐
                 │  4. SEÑAL COMPOSER   │
                 │                      │
                 │ Régimen + Patrón     │
                 │ + Proximidad S/R     │
                 │ + Confirmación EMA   │
                 │ + Filtro spread      │
                 │ → Buy / Sell / None  │
                 └──────────┬───────────┘
                            │
               ┌────────────┴────────────┐
               ▼                         ▼
   ┌───────────────────────┐  ┌───────────────────────┐
   │  5. POSITION SIZING   │  │  6. TRADE MANAGER     │
   │                       │  │                       │
   │ Riesgo% × Balance     │  │ Cierre parcial 1:1    │
   │ SL distance × TickVal │  │ Trailing Stop 50%→TP  │
   │ Verificar margen      │  │ Daily DD circuit-bkr  │
   │ → Lotes exactos       │  │ Session time filter   │
   └───────────────────────┘  └───────────────────────┘
```

## Flujo Completo de una Operación

```
1. NUEVA VELA M15 detectada
   ↓
2. FILTROS previos:
   ✓ ¿Operaciones abiertas < 3?
   ✓ ¿Dentro del horario de sesión (07:00-21:00 UTC)?
   ✓ ¿DD diario < 5%?
   ✓ ¿Spread < 25% del ATR?
   ↓
3. CALCULAR niveles S/R (swing highs/lows del H1, últimas 100 barras)
   ↓
4. DETECTAR régimen (EMA200-H1, EMA50/20-M15, ATR-ratio)
   ↓
5. DETECTAR patrón en vela cerrada (M15, shift=1)
   ↓
6. ¿PATRÓN válido + precio CERCA de S/R?
   NO → Fin del tick
   SÍ ↓
7. CONFIRMAR con EMAs en M15:
   Buy:  ¿EMA20 > EMA50 en tendencia alcista?
   Sell: ¿EMA20 < EMA50 en tendencia bajista?
   ↓
8. CALCULAR SL (mínimo/máximo de la señal + buffer)
   CALCULAR TP (SL × ratio mínimo 1:2)
   AJUSTAR TP al S/R natural más cercano si mejora el trade
   ↓
9. VALIDAR ratio R/R ≥ 2.0
   ↓
10. CALCULAR LOTES: Riesgo$ / (SL_dist × TickValue)
    ↓
11. ENVIAR ORDEN (Buy/Sell a mercado con SL y TP)
    ↓
12. GESTIÓN CONTINUA en cada tick:
    - Al llegar al nivel 1:1 → cerrar 50%, mover SL a BE
    - Cuando progreso ≥ 50% del TP → activar trailing stop (15 pts)
    - En cada tick → verificar DD diario
```

## Lógica de Decisión por Régimen

| Régimen         | Compras                                      | Ventas                                       |
|-----------------|----------------------------------------------|----------------------------------------------|
| Tendencia ↑     | Pin Bar ↑ + Soporte, Engulfing ↑ + Soporte, Inside ↑ + Soporte | Solo si setup es excepcionalmente fuerte |
| Tendencia ↓     | Solo si setup es excepcionalmente fuerte     | Pin Bar ↓ + Resistencia, Engulfing ↓ + R, Inside ↓ + R |
| Rango ↔         | Pin Bar ↑ o Engulfing ↑ en soporte           | Pin Bar ↓ o Engulfing ↓ en resistencia       |
| Alta Volatilidad| Engulfing ↑ muy fuerte (body ≥ 2× anterior)  | Engulfing ↓ muy fuerte (body ≥ 2× anterior)  |

## Cálculo del Tamaño de Posición

```
Riesgo en dinero  = Balance × InpRiskPercent / 100
Valor del SL      = (distancia_SL / TickSize) × TickValue
Lotes             = Riesgo en dinero / Valor del SL

Ejemplo SP500:
  Balance:    $10,000
  Riesgo 1.5%: $150
  SL distancia: 20 puntos
  TickValue:   $1 por punto por lote
  → Lotes = 150 / 20 = 7.5 lotes (o lo más cercano al lotStep)
```

## Indicadores Utilizados

| Indicador | TF   | Parámetros | Función                              |
|-----------|------|------------|--------------------------------------|
| EMA 200   | H1   | Close      | Filtro de dirección macro            |
| EMA 50    | M15  | Close      | Confirmación de momento              |
| EMA 20    | M15  | Close      | Momentum a corto plazo               |
| ATR 14    | M15  | —          | Medición de volatilidad, filtro spread|

## Timeframes y Por Qué

- **H1 (dirección)**: Suficientemente alto para ignorar ruido; lo usan institucionales para ver tendencia
- **M15 (entrada)**: Granularidad suficiente para patrones de vela válidos en índices CFD; equilibrio entre señales y calidad

Para volatilidad más alta (apertura NY, datos macro) considerar H4/H1 como dirección y H1/M30 como entrada.
