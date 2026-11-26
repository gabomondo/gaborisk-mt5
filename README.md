# GaboRisk MT5

EA gratuito para MetaTrader 5: vos cargás cuánto querés arriesgar y cuánto querés ganar, arrastrás la línea roja del stop en el gráfico y el EA calcula los lotes solo. Incluye SL y TP automáticos, break-even, trailing, tope de lotes y límite diario.

Parte de [gabomondo](https://gabomondo.com) · Trading sin humo.

Hermano del [GaboRisk Panel para NinjaTrader 8](https://github.com/gabomondo/gaborisk-panel).

## Descarga

👉 **[gabomondo.com/gaborisk-mt5](https://gabomondo.com/gaborisk-mt5/)** — ahí está el video, el manual en PDF y las instrucciones de instalación.

O directo desde este repo: [Releases](https://github.com/gabomondo/gaborisk-mt5/releases) → `GaboRiskMT5.mq5`.

## Qué incluye

- `GaboRiskMT5.mq5` — un solo EA que trae el panel, las líneas arrastrables y las zonas roja y verde. No hay indicador aparte.
- `manual-gaborisk-mt5.pdf` — el manual, campo por campo.

## Qué hace

- **Lote automático por SL:** arrastrás la línea roja y el EA calcula los lotes para que, si salta el stop, pierdas lo que cargaste (Riesgo en USD o en %).
- **SL y TP puestos al entrar:** el TP sale de tu Profit $ y también se arrastra.
- **Canasta por símbolo:** si sumás posiciones, reajusta SL y TP para que el riesgo total siga siendo el que definiste.
- **Break-even y trailing:** con botón o automáticos, con valor de arranque configurable.
- **Tope de lotes** por cuenta y **límite diario** de ganancia y pérdida: al llegar cierra todo y bloquea hasta el día siguiente.
- **Extras:** aviso al 80 % del límite, R:R en el estado, filtro de spread, comisión por lote, registro CSV de operaciones, botón para girar el SL de BUY a SELL y letra del estado en tres tamaños.

## Instalación

1. Descargá `GaboRiskMT5.mq5` del último [Release](https://github.com/gabomondo/gaborisk-mt5/releases).
2. En MetaTrader 5: `Archivo > Abrir carpeta de datos`, entrá a `MQL5\Experts` y copiá el archivo ahí.
3. Abrí el MetaEditor (`F4`), abrí el archivo y compilalo con `F7`. Tiene que decir 0 errores.
4. Volvé a MetaTrader, arrastrá `GaboRiskMT5` desde el Navegador al gráfico del activo, con el botón **Algo Trading** activado y "Permitir trading algorítmico" tildado en las propiedades del EA.

Un EA por gráfico; usa el símbolo del gráfico donde lo ponés. Si recompilás, sacá el EA del gráfico y volvelo a arrastrar: MetaTrader no lo recarga solo.

Detalle completo en el manual (PDF).

## Aviso

Herramienta de gestión personal, con fines educativos. No da señales ni dice cuándo entrar. No constituye asesoramiento financiero ni de inversión y se ofrece "tal cual", sin garantías. Operar CFDs y Forex implica riesgo de pérdida. Probado en cuentas demo de Exness, Windsor y Axi (tipo HEDGING); no probado en cuentas NETTING o EXCHANGE. Probalo siempre en demo antes de usarlo con plata real: esto manda órdenes de verdad.

## Licencia

Código fuente abierto, de uso libre. Sin garantías (ver aviso arriba).
