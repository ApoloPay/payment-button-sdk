# Flujo común de cobro con QR (SDK SmartPay y Nexora POS)

El modal de pago del SDK (Dart y JS) y la pantalla de cobro de Nexora POS (`nexora_app`) son el
mismo flujo para quien paga: elegir moneda y red, ver un QR, enviar los fondos y ver el
resultado. Este documento define ese flujo una sola vez. Las tres implementaciones (POS, SDK
Dart, SDK JS) lo siguen por separado, cada una con su backend; cuando una cambia algo del flujo,
se cambia acá primero.

Decisiones del 2026-12-07 que lo definen:

1. El modelo es el del POS: directo al QR con un método por defecto, y la moneda y la red se
   cambian desde la misma pantalla del QR.
2. Los avisos bloqueantes son solo del SDK. El POS no los muestra.
3. Cerrar el modal del SDK con un pago en curso pide confirmación, sin PIN (lo usa el comprador).
   El POS sigue cancelando con el PIN del comercio.
4. Cada implementación es independiente (no se comparte código entre el POS y el SDK); este
   documento es lo que las mantiene iguales.

## Lo que no cambia

- **El contrato de SmartPay** (decisión del 2026-11-23): `GET /payment-button/assets`,
  `POST /payment-button/process/confirm` y los eventos `process:*` siguen exactamente igual,
  porque hay integraciones instaladas. El SDK adapta sus eventos a los estados de este flujo
  (tabla de la sección 5); los estados que su backend no envía no aparecen en el SDK.
- **El contrato del POS**: los endpoints de cobro (`/charges/*`) y los eventos `charge:*`
  (issues 06 a 12 de `nexora_web`).

## 1. Entrada (distinta en cada uno)

| | SDK | POS |
|---|---|---|
| Monto | Viene de la preorden que crea el servidor del comercio (`processId`) | El comercio lo escribe |
| Datos del comprador | No se piden | Documento, nombre y teléfono, antes de crear el cobro |
| Qué abre el flujo | Tocar el botón de pago | Crear el cobro (`POST /terminals/{id}/charges`) |

Desde acá en adelante el flujo es el mismo.

## 2. Método por defecto y aviso previo

- Al abrir, se elige solo **USDT por Ethereum**. Si el catálogo no tiene USDT, la primera moneda
  con redes; si la moneda no tiene Ethereum, su primera red (`PaymentMethods.defaultFrom` /
  `networkFor` del POS). No hay pantallas de elegir moneda ni red antes del QR.
- **Solo SDK — aviso bloqueante, antes de pedir la dirección.** Junta los términos actuales
  (diálogo "Términos y Condiciones") y la confirmación de la red en un solo diálogo, que nombra la
  moneda y la red elegidas. Se acepta una vez por apertura del modal. Cancelarlo cierra el modal
  (evento `dismissed`, como hoy). Los términos dejan de mostrarse en el botón: viven en este
  aviso, dentro del modal.
- **Solo SDK — al cambiar de red** desde el QR, una confirmación corta de la red nueva ("Vas a
  pagar con {moneda} por la red {red}…") antes de pedir la nueva dirección. Cambiar solo la moneda
  sin cambiar de red no la pide.
- **El POS** no muestra avisos bloqueantes: pide la dirección apenas se abre el cobro.

**Regla del tiempo:** todo aviso bloqueante va **antes** de pedir la dirección. El vencimiento lo
fija el backend cuando entrega la dirección (`process/confirm` en el SDK, `POST /charges/{id}/deposit`
en el POS), así que si el aviso viniera después, el comprador perdería minutos leyendo.

## 3. Pantalla del QR

Mismo contenido y orden en los tres (el POS es la referencia visual: `payment_step.dart`):

1. **Tiempo restante**: "Expira en mm:ss", en color de alerta los últimos 2 minutos.
2. **Formato del QR**: "Cualquier wallet" (la dirección) o "Binance" (EIP-681
   `ethereum:{dirección}@{chainId}` en redes EVM, la dirección sola en las demás; ver
   `binance_qr.dart` del POS). La elección es local de la pantalla.
3. **QR** y debajo "{monto} por {red}" con el **monto restante**.
4. **Selectores de moneda y red** (barra de método). Habilitados solo mientras **no llegó ningún
   pago** y el cobro no terminó; el de red, solo si la moneda tiene más de una. Cambiar pide una
   dirección nueva, con su propio vencimiento.
5. **"Envía exactamente"** con el monto restante, copiable.
6. **Pago parcial** (cuando lo pagado es mayor que 0): aviso "Recibimos un pago parcial. Envía el
   resto a la misma dirección.", barra de progreso y "Recibido" / "Falta por pagar". El tiempo
   **no** se reinicia.
7. **Dirección**, copiable.
8. **Aviso de red, fijo**: "Envía solo {moneda} por la red {red}. Cualquier otro activo o red se
   pierde." (en el SDK se mantienen además sus avisos de NFT y "no recargues la página").
9. **Modo prueba**: aviso de datos simulados y botón "Simular pago" (completo, parcial,
   rechazado/error, vencido).

Montos: lo que se muestra como pendiente es siempre lo que falta por pagar, nunca el monto total
(en el SDK, el significado exacto de `amount`/`amountPaid` está pendiente: sección 9).

## 4. Tiempo y vencimiento

- **Inicio**: cuando el backend entrega la dirección. Nunca al abrir la pantalla.
- **Fecha límite**: la del backend. El POS corrige la diferencia de reloj con `serverTime`; el SDK
  no la recibe y usa `expiresAt` tal cual (con su respaldo actual de 10 minutos si falta).
- **Al llegar a cero** no se declara vencido de inmediato: el pago pudo entrar en el último
  segundo.
  - POS: consulta el estado (`GET /charges/{id}/status`) cada 3 s, hasta ~30 s, y si sigue sin
    resolverse lo da por vencido.
  - SDK: no tiene endpoint de estado, así que sigue escuchando el socket durante 30 s ("Verificando
    si llegó tu pago…") y después lo da por vencido.
  - Durante esa espera el QR se oculta: nadie debe pagar a una dirección vencida.
- **Sin pausa.** El tiempo sigue con la app en segundo plano o la pestaña oculta (se recalcula
  contra el reloj al volver).

## 5. Estados y resultados

| Estado común | POS (`charge:status`) | SDK (`process:message`) | Qué se muestra |
|---|---|---|---|
| Esperando pago | `pending` | (antes de cualquier evento) | Pantalla del QR |
| Pago parcial | `partiallyPaid` | `event: partial_payment` | QR con el bloque de pago parcial |
| Verificando | `verifying` | — (no existe en SmartPay) | "Pago recibido", verificando fondos |
| Completado | `completed` | `event: funds_received`, `success: true` | "¡Pago completado!" con el detalle |
| Rechazado | `rejected` | — | "Pago no aceptado" |
| Error | — | `success: false` o falla del socket | "Error en el pago" con el mensaje |
| Vencido | `expired` | (tiempo agotado, sección 4) | "El tiempo para pagar terminó"; con pago parcial, el mensaje de contactar a soporte |
| Cancelado | `cancelled` | — | "Cobro cancelado" |

- El SDK deja de mostrar el "Procesando" de 2 segundos que hoy simula: con `funds_received` va
  directo a completado.
- Lo pagado solo puede crecer: un evento con un monto menor no lo baja.
- Después de un estado final, los eventos siguientes se ignoran.

## 6. Salir o cerrar

| | SDK (comprador) | POS (comercio) |
|---|---|---|
| Antes de pedir la dirección | Cierra sin preguntar | — |
| Con el QR visible, sin pagos | Confirmación: "¿Salir del pago? Si ya enviaste los fondos, espera a que se confirme." | Cancelar con PIN |
| Con un pago parcial o verificando | Confirmación más fuerte: "Ya recibimos parte del pago. Si cierras, perderás el seguimiento; guarda el código del cobro." | Bloqueado: no se puede cancelar |
| Con resultado final | Cierra sin preguntar | Cierra |

En el SDK la confirmación aplica a la X, Esc, el fondo (si `barrierDismissible`) y el botón atrás
del sistema. No hay PIN. El código del pago (el `processId`) se muestra en un recuadro con botón
"Copiar", tanto en la confirmación con pago parcial como en el resultado "vencido" con pago
parcial, porque es lo que el comprador le da a soporte.

## 7. Diferencias propias de cada plataforma (se mantienen)

- POS: idioma del cliente por cobro, cancelación con PIN, reintento "Cobrar de nuevo" al vencer,
  comprobante, historial.
- SDK: callbacks/eventos de salida al integrador (`success`, `partialPayment`, `expired`,
  `error`, `dismissed`), `productTitle`, enlace a los términos.

## 8. Plan de trabajo

### Fase 1 — Arreglos del SDK que no esperan al rediseño
Bajo riesgo, en Dart y JS (el cálculo del pago parcial espera la sección 9):
- Dart: volver atrás desde el QR no corta el socket ni el temporizador (puede saltar a "vencido"
  estando en la lista de redes).
- Si `process/confirm` falla, no se muestra ningún error (los dos SDK).
- Paridad Dart/JS: id con el que se une al socket (`processId` vs `result.id`), códigos y
  mensajes de error del socket, título EN del diálogo de términos.

### Fase 2 — SDK Dart al flujo común
- Directo al QR con el método por defecto (sección 2) y barra de moneda/red en el QR.
- Aviso bloqueante único antes de `confirm`, y confirmación corta al cambiar de red.
- Pantalla del QR de la sección 3, con el formato Binance. **Falta el `chainId`**: el catálogo de
  SmartPay no lo trae y el contrato no cambia, así que el SDK lo deduce del nombre de la red
  (`ethereum` → 1, `bsc` → 56, `polygon` → 137…); una red EVM sin `chainId` conocido muestra solo
  la dirección.
- Vencimiento con espera de 30 s (sección 4), resultados de la sección 5, confirmación al cerrar
  (sección 6).
- Tests de widget del flujo y del modo prueba.

### Fase 3 — SDK JS igual a Dart
La misma fase 2 en `javascript-sdk/packages/ui` (y lo que haga falta en `core`), con sus tests,
y los playgrounds (Vanilla, Angular) probados a mano.

### Fase 4 — Ajustes en el POS
- Al llegar a cero, ocultar el QR durante la verificación (hoy queda visible).
- Revisar que textos y orden coincidan con las secciones 3 a 5; el resto ya sigue este flujo.

### Fase 5 — Registro de cambios
Cada fase deja sus entradas en el `CHANGELOG.md` de Dart y en un changeset de JS. La publicación
(versiones, aviso a los comercios integrados, capturas del README) la hace el responsable del SDK
por su cuenta, fuera de este plan.

## 9. Pendientes de confirmar con el backend

- **Qué significa cada monto en SmartPay.** El backend dijo (2026-12-07) que en
  `partial_payment` `amount` es el total y `amountPaid` lo que falta por pagar, pero el SDK hoy
  lee los campos de tres formas distintas ("Pagado" = `amountPaid`, "Restante" = `amount`, monto
  del QR = `amount - amountPaid`) y nadie reportó la tarjeta de pago parcial en QR nuevos, lo que
  sugiere que `amountPaid` llega en 0 al abrir (o sea, lo pagado). Hasta tener ejemplos reales no
  se toca ese cálculo: la respuesta de `process/confirm` de un proceso nuevo (¿`amountPaid` en 0 o
  con el total?) y un `partial_payment` con números conocidos (proceso de 100 en el que entraron
  40). Cuando se confirme, el SDK traduce los campos apenas llegan a "pagado" y "falta", y la
  pantalla usa solo esos dos.
- **Estados.** El backend no planea agregar `verifying` ni `rejected` a `process:*`: en el SDK
  esos estados no existen (sección 5).
