# GaboRisk MT5

EA gratuito para MetaTrader 5: vos cargás cuánto querés arriesgar y cuánto querés ganar, arrastrás la línea roja del stop en el gráfico y el EA calcula los lotes solo. Incluye SL y TP automáticos, break-even, trailing, tope de lotes y límite diario.

Parte de [gabomondo](https://gabomondo.com) · Trading sin humo.

Hermano del [GaboRisk Panel para NinjaTrader 8](https://github.com/gabomondo/gaborisk-panel).

## Descarga

👉 **[gabomondo.com/gaborisk-mt5](https://gabomondo.com/gaborisk-mt5/)** — ahí está el video, el manual en PDF y las instrucciones de instalación.

O directo desde este repo: [Releases](https://github.com/gabomondo/gaborisk-mt5/releases) → `GaboRiskMT5.ex5` (ya compilado, listo para usar) y `GaboRiskMT5.mq5` (código fuente).

## Qué incluye

- `GaboRiskMT5.mq5` — el código fuente del EA: panel, líneas arrastrables y zonas roja y verde en un solo archivo. No hay indicador aparte. El `.ex5` ya compilado está en los [Releases](https://github.com/gabomondo/gaborisk-mt5/releases).
- `manual-gaborisk-mt5.pdf` — el manual, campo por campo.

## Qué hace

- **Lote automático por SL:** arrastrás la línea roja y el EA calcula los lotes para que, si salta el stop, pierdas lo que cargaste (Riesgo en USD o en %).
- **SL y TP puestos al entrar:** el TP sale de tu Profit $ y también se arrastra.
- **Canasta por símbolo:** si sumás posiciones, reajusta SL y TP para que el riesgo total siga siendo el que definiste.
- **Break-even y trailing:** con botón o automáticos, con valor de arranque configurable.
- **Tope de lotes** por cuenta y **límite diario** de ganancia y pérdida: al llegar cierra todo y bloquea hasta el día siguiente.
- **Extras:** aviso al 80 % del límite, R:R en el estado, filtro de spread, comisión por lote, registro CSV de operaciones, botón para girar el SL de BUY a SELL y letra del estado en tres tamaños.

## Instalación

**Opción recomendada (ya compilado):**

1. Descargá `GaboRiskMT5.ex5` del último [Release](https://github.com/gabomondo/gaborisk-mt5/releases).
2. En MetaTrader 5: `Archivo > Abrir carpeta de datos`, entrá a `MQL5\Experts` y pegá el archivo ahí.
3. En el Navegador, clic derecho sobre *Asesores Expertos* > *Actualizar* (si no aparece `GaboRiskMT5`).
4. Arrastrá `GaboRiskMT5` al gráfico del activo, con el botón **Algo Trading** activado y "Permitir trading algorítmico" tildado en las propiedades del EA.

**Desde el código fuente:** si querés ver el código, o tu MetaTrader no carga el `.ex5`, copiá `GaboRiskMT5.mq5` a `MQL5\Experts`, abrilo en el MetaEditor (`F4`) y compilalo con `F7`. Tiene que decir 0 errores.

Un EA por gráfico; usa el símbolo del gráfico donde lo ponés. Para actualizar, pegá el archivo nuevo encima, sacá el EA del gráfico y volvelo a arrastrar: MetaTrader no lo recarga solo.

Detalle completo en el manual (PDF).

## Aviso

Herramienta de gestión personal, con fines educativos. No da señales ni dice cuándo entrar. No constituye asesoramiento financiero ni de inversión y se ofrece "tal cual", sin garantías. Operar CFDs y Forex implica riesgo de pérdida. Probado en cuentas demo de Exness, Windsor y Axi (tipo HEDGING); no probado en cuentas NETTING o EXCHANGE. Probalo siempre en demo antes de usarlo con plata real: esto manda órdenes de verdad.

## Licencia

Código fuente abierto, de uso libre. Sin garantías (ver aviso arriba).
