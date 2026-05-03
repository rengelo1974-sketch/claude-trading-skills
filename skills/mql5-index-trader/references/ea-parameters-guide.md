# Guía Completa de Parámetros del EA

## Tabla de Referencia Rápida

| Parámetro             | Default | Rango Válido    | Impacto                                      |
|-----------------------|---------|-----------------|----------------------------------------------|
| InpRiskPercent        | 1.5     | 0.5 – 2.0       | Mayor → más ganancia Y más pérdida potencial |
| InpMaxDailyLoss       | 5.0     | 3.0 – 10.0      | Mayor → más trades posibles al día           |
| InpMaxOpenTrades      | 3       | 1 – 5           | Mayor → más exposición simultánea            |
| InpMinRiskReward      | 2.0     | 1.5 – 3.0       | Mayor → menos señales, mejor calidad         |
| InpSLBuffer           | 10.0    | 5 – 20          | Mayor → menos stop hunted, más riesgo/trade  |
| InpUsePartialTP       | true    | —               | Mejora el win rate psicológico               |
| InpPartialTPPct       | 50.0    | 25 – 75         | Porción que se cierra al 1:1                 |
| InpUseTrailing        | true    | —               | Protege ganancias en tendencias largas       |
| InpTrailingPct        | 50.0    | 30 – 70         | Cuándo activar (% del camino al TP)         |
| InpTrailingStep       | 15.0    | 8 – 30          | Distancia del trailing al precio             |
| InpTFDir              | H1      | M30/H1/H4       | Timeframe de análisis macro                  |
| InpTFEntry            | M15     | M5/M15/M30      | Timeframe de patrones de entrada             |
| InpUseTimeFilter      | true    | —               | Evita operar fuera de horas líquidas         |
| InpSessionStartUTC    | 7       | 0 – 23          | Inicio de sesión (hora UTC)                  |
| InpSessionEndUTC      | 21      | 0 – 23          | Fin de sesión (hora UTC)                     |
| InpLookback           | 100     | 50 – 300        | Barras para detectar S/R                     |
| InpZoneThreshPct      | 0.20    | 0.10 – 0.50     | Tolerancia de zona S/R                       |
| InpMinTouches         | 2       | 2 – 4           | Validez mínima de un nivel S/R               |
| InpPinBarRatio        | 2.5     | 2.0 – 4.0       | Exigencia de la mecha del pin bar            |
| InpEngulfMinFactor    | 1.2     | 1.0 – 2.0       | Factor de tamaño del engulfing               |
| InpRequireVolConf     | false   | —               | Activa filtro de volumen (poco fiable en CFD)|
| InpMagicNumber        | 20260503| Único por EA    | Identificador del EA                         |
| InpEnableLogs         | true    | —               | Log detallado en pestaña Experts             |
| InpEnableAlerts       | false   | —               | Alertas emergentes de escritorio             |
| InpSlippage           | 3       | 1 – 10          | Tolerancia de deslizamiento                  |

---

## Parámetros de Riesgo: Impacto Detallado

### InpRiskPercent (% de riesgo por operación)

```
Capital $10,000 | SL = 20 puntos | TickValue = $1/punto/lote

1.0% riesgo → $100 → 5.0 lotes
1.5% riesgo → $150 → 7.5 lotes
2.0% riesgo → $200 → 10.0 lotes
```

**Recomendación**: Empezar con 1.0% en cuenta real nueva. Subir a 1.5% solo después de validar 50+ operaciones en vivo.

### InpMaxDailyLoss + InpRiskPercent

Con riesgo 1.5% y límite diario 5%, el EA se detiene después de aproximadamente 3 operaciones perdedoras consecutivas.

```
3 × 1.5% = 4.5% → cerca del límite de 5%
```

Este es el comportamiento deseado: no escalar pérdidas en un día malo.

---

## Configuraciones por Perfil de Usuario

### Perfil Conservador (recomendado para empezar)
```ini
InpRiskPercent     = 1.0
InpMaxDailyLoss    = 3.0
InpMaxOpenTrades   = 2
InpMinRiskReward   = 2.5
InpSLBuffer        = 12
InpMinTouches      = 3      ← Solo S/R muy validados
InpEngulfMinFactor = 1.5    ← Solo engulfings potentes
```

### Perfil Moderado (default — recomendado)
```ini
InpRiskPercent     = 1.5
InpMaxDailyLoss    = 5.0
InpMaxOpenTrades   = 3
InpMinRiskReward   = 2.0
InpSLBuffer        = 10
InpMinTouches      = 2
InpEngulfMinFactor = 1.2
```

### Perfil Más Activo (solo con sólido track record de 3+ meses)
```ini
InpRiskPercent     = 2.0
InpMaxDailyLoss    = 6.0
InpMaxOpenTrades   = 3
InpMinRiskReward   = 1.8
InpSLBuffer        = 8
InpMinTouches      = 2
InpZoneThreshPct   = 0.25   ← Zona más amplia = más señales
```

---

## Configuración de Sesiones por Mercado

### SP500 (US500) — Sesión prioritaria: Nueva York
```ini
InpSessionStartUTC = 13    ← 13:30 UTC = 09:30 ET (apertura NYSE)
InpSessionEndUTC   = 20    ← 20:00 UTC = 16:00 ET (cierre NYSE)
```

### Nasdaq (NAS100) — Misma sesión que SP500
```ini
InpSessionStartUTC = 13
InpSessionEndUTC   = 20
```

### DAX (GER40) — Sesión europea
```ini
InpSessionStartUTC = 7     ← 07:00 UTC = 09:00 CET
InpSessionEndUTC   = 15    ← 15:00 UTC = 17:00 CET (cierre Xetra)
```

### Solapamiento Londres + Nueva York (máxima liquidez)
```ini
InpSessionStartUTC = 12    ← 12:00-16:00 UTC = mayor volumen global
InpSessionEndUTC   = 16
```

---

## InpTFDir e InpTFEntry: Combinaciones Recomendadas

| Estilo        | InpTFDir | InpTFEntry | Descripción                                    |
|---------------|----------|------------|------------------------------------------------|
| Scalping      | M30      | M5         | Muchas señales, requiere monitoreo constante   |
| **Default**   | **H1**   | **M15**    | **Equilibrio óptimo para índices CFD**         |
| Swing corto   | H4       | H1         | Menos señales, stops más amplios               |
| Swing largo   | D1       | H4         | 1-2 señales por semana, swings grandes         |

**Importante**: Al cambiar los TFs, recuerda ajustar InpSLBuffer proporcialmente:
- M15 → 8-12 puntos
- H1  → 15-25 puntos
- H4  → 30-50 puntos

---

## Ajuste de InpZoneThreshPct por Nivel de Precio del Índice

El threshold es un porcentaje del precio, por lo que se adapta automáticamente:

```
SP500 @ 5,000:  0.20% = 10 puntos  ← zona de ±10 pts alrededor del nivel
NAS100 @ 18,000: 0.20% = 36 puntos
DAX @ 18,500:   0.20% = 37 puntos
```

Si el EA genera demasiadas señales falsas → subir a 0.25% o 0.30%.
Si el EA genera muy pocas señales → bajar a 0.15%.

---

## Parámetros del Magic Number

El Magic Number es crítico cuando:
1. Tienes múltiples EAs corriendo en el mismo símbolo
2. Tienes el EA en múltiples gráficos del mismo símbolo (diferente TF)

```
Recomendación de numeración:
  US500 M15 → 20260101
  NAS100 M15 → 20260102
  GER40 M15  → 20260103
```

Cada instancia del EA solo gestiona sus propias posiciones (filtra por Magic Number).
