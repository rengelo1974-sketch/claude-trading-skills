# Guía de Backtesting: Strategy Tester de MT5

## Configuración Óptima del Strategy Tester

### Paso a Paso

1. **Abrir Strategy Tester**: `Ctrl+R` en MT5 o menú Ver → Strategy Tester
2. **Pestaña Configuración**:

| Campo              | Valor recomendado               | Por qué                                         |
|--------------------|---------------------------------|-------------------------------------------------|
| Expert Advisor     | PriceAction_IndexTrader         | —                                               |
| Símbolo            | US500 / NAS100 / GER40          | Según tu broker (nombres varían)                |
| Período            | M15                             | TF de entrada del EA                            |
| Modelo             | Every tick based on real ticks  | Más preciso; simula cada tick real              |
| Fecha inicio       | 2022-01-01                      | Mínimo 2 años para estadística válida           |
| Fecha fin          | Fecha actual                    | —                                               |
| Depósito inicial   | 10,000                          | Capital de referencia                           |
| Moneda             | USD                             | Coincide con cuenta real                        |
| Apalancamiento     | 1:100                           | Típico para índices CFD                         |
| Optimización       | Desactivada (primera pasada)    | Primero validar la estrategia, luego optimizar  |

3. **Parámetros del EA**: Usar valores por defecto en la primera pasada (InpRiskPercent=1.5, resto defaults)

---

## Métricas a Evaluar

### Métricas Primarias (más importantes)

| Métrica                  | Valor aceptable | Valor bueno | Por qué importa                    |
|--------------------------|-----------------|-------------|------------------------------------|
| **Profit Factor**        | > 1.2           | > 1.5       | Bruto ganado / bruto perdido       |
| **Max Drawdown %**       | < 20%           | < 12%       | Riesgo real en el peor escenario   |
| **Win Rate**             | > 40%           | > 50%       | Con R:R 1:2, el 40% ya es rentable |
| **Trades totales**       | > 100           | > 200       | Significancia estadística          |
| **Recovery Factor**      | > 2.0           | > 3.0       | Net Profit / Max Drawdown          |

### Métricas Secundarias

| Métrica                    | Referencia             |
|----------------------------|------------------------|
| Sharpe Ratio               | > 1.0 deseable         |
| Consecutive Losses (max)   | No debe superar 6-8    |
| Average Win / Average Loss | Debe superar 1.8:1     |
| Expected Payoff            | > 0 (positivo)         |

---

## Interpretación de Resultados

### Resultado Aceptable
```
Profit Factor: 1.35 | Drawdown: 18% | Win Rate: 44% | Trades: 320
→ La estrategia funciona. Reducir InpRiskPercent a 1.0% para bajar el DD.
```

### Resultado a Rechazar
```
Profit Factor: 1.05 | Drawdown: 32% | Win Rate: 31% | Trades: 80
→ Muy pocos trades (sin significancia) o estrategia mal optimizada para este mercado.
→ Ajustar InpMinTouches, InpLookback o cambiar el par.
```

### Señales de Overfitting (¡cuidado!)
```
Profit Factor: 3.8 | Win Rate: 78% | Trades: 45
→ Con solo 45 trades el resultado es estadísticamente irrelevante.
→ Probablemente los parámetros están sobre-optimizados para el período testeado.
```

---

## Parámetros Recomendados por Mercado

### SP500 (US500)
```
InpLookback       = 100    ← 100 barras H1 = ~4 meses de historia
InpZoneThreshPct  = 0.20   ← 0.2% de ~5000 = 10 puntos de zona
InpSLBuffer       = 8      ← Buffer de 8 puntos sobre/bajo el swing
InpSessionStartUTC = 13    ← Prioritizar sesión NY (13:30-20:00 UTC)
InpSessionEndUTC   = 20
```

### Nasdaq (NAS100)
```
InpLookback       = 80     ← Más reactivo, menos historia necesaria
InpZoneThreshPct  = 0.25   ← Más amplio por mayor volatilidad
InpSLBuffer       = 15     ← Buffer más amplio (mueve más rápido)
InpPinBarRatio    = 2.0    ← Menos exigente (velas más volátiles)
```

### DAX (GER40)
```
InpSessionStartUTC = 7     ← Frankfurt abre a las 08:00 CET = 07:00 UTC
InpSessionEndUTC   = 16    ← Cierre europeo
InpLookback       = 120
InpZoneThreshPct  = 0.18
```

---

## Proceso de Optimización (después del backtest inicial)

**IMPORTANTE**: Solo optimizar si el backtest inicial dio Profit Factor > 1.2.
Nunca optimizar para maximizar el beneficio — optimizar para maximizar la robustez.

### Variables a Optimizar (por orden de importancia)

1. `InpLookback` (rango: 50–200, paso: 25)
2. `InpZoneThreshPct` (rango: 0.10–0.40, paso: 0.05)
3. `InpMinTouches` (rango: 2–4, paso: 1)
4. `InpPinBarRatio` (rango: 2.0–3.5, paso: 0.25)

### Variables a NO optimizar
- `InpRiskPercent` — Define el riesgo, no optimizar por rendimiento
- `InpMaxDailyLoss` — Regla de gestión de capital, no tocar
- `InpMinRiskReward` — El ratio 1:2 es una regla de negocio

### Test de Robustez Post-Optimización

Después de encontrar parámetros óptimos en el período 2022-2024, valida en:
1. Un período no visto (ej: 2019-2021 — incluye el crash del COVID)
2. Otro instrumento correlacionado (ej: si optimizaste en US500, testa en NAS100)
3. Variando los parámetros ±10% para verificar que no hay "cliff edge"

---

## Errores Comunes en Backtesting

### 1. Usar "OHLC on M1" en vez de "Real ticks"
- Resultados artificialmente buenos porque el tester asume que el precio llegó al TP antes que al SL
- Siempre usar "Every tick based on real ticks" para resultados creíbles

### 2. Backtesting con spread = 0
- El spread real en índices CFD puede ser de 0.5–2 puntos según broker y hora
- Configurar el spread realista: en Properties del backtest, ajusta el spread al del broker en horas líquidas

### 3. Curva de capital perfectamente suave
- Indica overfitting grave
- Una curva real tiene drawdowns y períodos laterales

### 4. No verificar los datos históricos
- En MT5: Herramientas → History Center → descarga datos M15 y H1 del símbolo
- Datos incompletos generan señales fantasma y resultados inválidos

### 5. Capital inicial irrealista
- Testar con $10,000 y luego vivir con $1,000 real no funciona
- El lot mínimo se vuelve un porcentaje de riesgo muy diferente
