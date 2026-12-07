import 'package:nexora_smartpay_sdk/i18n/types.dart';
import 'package:nexora_smartpay_sdk/utils/variables.dart';

const es = Dictionary(
  trigger: DictionaryTrigger(
    loading: 'Cargando...',
  ),
  modal: DictionaryModal(
    titles: DictionaryModalTitles(
      selectAsset: 'Selecciona el <span class="highlight">stablecoin</span>',
      selectNetwork: 'Selecciona la <span class="highlight">red</span>',
      scanQr: 'Depósito <span class="highlight">{symbol}</span>',
      success: '¡Gracias por <span class="highlight">tu compra!</span>',
      error: 'Error en el Pago',
      idle: 'Estado inesperado',
      processing: '¡Procesando <span class="highlight">tu pago!</span>',
    ),
    subTitles: DictionaryModalSubTitles(
      selectAsset: 'Selecciona la stablecoin con la que deseas pagar',
      selectNetwork: 'Selecciona la red de tu preferencia',
      idle: 'Ocurrio un error inesperado',
    ),
    actions: DictionaryModalActions(
      back: 'Volver',
      close: 'Cerrar',
      support: 'Soporte',
      scanApp:
          'Escanea con tu celular y continua desde la app de <span class="highlight">Apolo Pay</span>',
      copy: 'Copiar',
      copied: '¡Copiado!',
      payFromDevice: 'Pagar desde este dispositivo',
      understood: 'Entendido',
      retry: 'Reintentar',
    ),
    labels: DictionaryModalLabels(
      network: 'Red',
      address: 'Dirección de depósito',
      amount: 'Monto',
      product: 'Producto o Servicio',
      minutes: 'min',
      seconds: 'seg',
      amountSent: 'Monto Enviado',
      paid: 'Pagado',
      remainingToPay: 'Restante por pagar',
    ),
    info: DictionaryModalInfo(
      noReloadPageTitle:
          '¡Por favor no <span class="highlight">recargues la página!</span>',
      noReloadPageSubTitle:
          'La pantalla se actualizara cuando confirmes tu pago',
      selectNetworkLater: 'Luego podrás seleccionar la red de tu preferencia',
      disclaimerTitle: 'Términos y Condiciones',
      disclaimerSubtitle:
          'Al utilizar Nexora para procesar tu pago con criptomonedas, aceptas las siguientes condiciones operativas:',
      disclaimerBody:
          "<strong>1. Rol de Nexora:</strong> Somos exclusivamente una pasarela tecnológica de pagos. "
          "No vendemos los productos ni servicios que estás adquiriendo. Cualquier reclamo, garantía o "
          "solicitud de reembolso relacionada con tu compra debe gestionarse <strong>directamente con el comercio.</strong><br><br>"
          "<strong>2. Moneda y Red Estricta:</strong> Este pago solo acepta <strong>USDT</strong>. Es tu "
          "responsabilidad exclusiva seleccionar la red correcta (ej. Ethereum, Binance Smart Chain, Arbitrum, Near Protocol) "
          "y enviar los fondos a la dirección generada. <strong>Si envías fondos a través de una red incorrecta o "
          "envías una criptomoneda distinta, tus fondos se perderán de forma permanente e irrecuperable.</strong><br><br>"
          "<strong>3. Montos Exactos (Cuidado con los Exchanges):</strong> Debes enviar el <strong>monto exacto</strong> "
          "que se muestra en pantalla. Si envías los fondos desde un Exchange centralizado (como Binance, KuCoin, etc.), "
          "asegúrate de agregar la comisión de retiro (withdrawal fee) al total. <strong>Los pagos parciales no completarán "
          "tu orden</strong> y deberás contactar al comercio para resolverlo.<br><br>"
          "<strong>4. Tiempo Límite:</strong> Tienes <strong>un plazo de tiempo</strong> para realizar la transferencia. "
          "Si envías el pago después de que el tiempo haya expirado, la transacción no se procesará automáticamente y "
          "deberás contactar al soporte del comercio.<br><br>"
          "<strong>5. Comisiones de Red (Gas Fees):</strong> Tú eres responsable de pagar las comisiones de red "
          "(gas) necesarias para enviar la transacción desde tu billetera personal hacia la dirección de pago.",
      disclaimerConfirmation:
          'He leído y acepto los <a href="$termsURL" target="_blank"><strong>Términos y Condiciones</strong></a> de Nexora.\n\nEntiendo que enviar fondos por la red incorrecta y o enviar un monto incompleto resultará en la falla de la orden o la pérdida irreversible de mis fondos.',
    ),
    warnings: DictionaryModalWarnings(
      networkMatch:
          'Asegúrate de que la <strong>red de tu wallet coincida</strong> con la red de destino.',
      noNFT: 'No envíes NFTs a esta wallet.',
      onlyToken:
          'Solo se aceptan <strong>depósitos en {symbol}</strong>. El envío de otro tipo de token podría resultar en su pérdida.',
      timer:
          'Realiza el pago dentro del tiempo indicado. <strong>{time}</strong> De lo contrario, el código QR se vencerá.',
    ),
    success: DictionaryModalSuccess(
      message: 'Tu pago fue exitoso y en breve recibirás un correo',
      message2: 'con los detalles.',
      details: 'Detalles de la compra',
      support: 'Cualquier duda o inquietud puedes comunicarte con soporte',
    ),
    sandbox: DictionaryModalSandbox(
      badge: '🧪 Modo prueba',
      title: 'Simular resultado de pago',
      actions: DictionaryModalSandboxActions(
        success: 'Simular pago exitoso',
        partial: 'Simular pago parcial',
        error: 'Simular error de pago',
        expired: 'Simular expiración del QR',
      ),
      partialMessage:
          'Pago parcial detectado (modo prueba). Aún queda un monto por pagar.',
      qrInfo:
          'Estás usando <strong>datos de prueba</strong>. Para simular el resultado del pago, presiona el botón <strong>Simular pago</strong> de abajo.',
      qrPlaceholder:
          'QR de prueba (modo sandbox) - Solo para mostrar, no contiene datos de pago reales.',
      simulateButton: 'Simular pago',
    ),
    checkout: DictionaryModalCheckout(
      networkConfirmTitle: 'Confirma la red',
      networkConfirmBody:
          'Vas a pagar con <strong>{symbol}</strong> por la red <strong>{network}</strong>. Envía desde una wallet en esa misma red: si envías por otra, los fondos se pierden.',
      preparing: 'Preparando el código de pago',
      expiresIn: 'Expira en {time}',
      qrAnyWallet: 'Cualquier wallet',
      qrBinance: 'Binance',
      binanceHint:
          'Escanéalo desde la app de Binance y revisa que la red y el monto coincidan antes de enviar.',
      qrCaption: '{amount} por {network}',
      assetLabel: 'Moneda',
      selectAssetSheet: '¿Con qué moneda vas a pagar?',
      selectNetworkSheet: 'Elige la red de {symbol}',
      networkHint:
          'Usa la misma red desde la que vas a enviar. Si envías por otra red, los fondos se pierden.',
      sendExactly: 'Envía exactamente',
      partialNotice:
          'Recibimos un pago parcial. Envía el resto a la misma dirección.',
      onlyNetworkWarning:
          'Envía solo <strong>{symbol}</strong> por la red <strong>{network}</strong>. Cualquier otro activo o red se pierde.',
      checkingExpiry:
          'El tiempo terminó. Estamos verificando si llegó tu pago…',
      expiredPartial:
          'Recibimos {paid} de {due}. Contacta al soporte de Nexora con este código del pago para resolver el pago incompleto:',
      leaveTitle: '¿Salir del pago?',
      leaveBody:
          'Si ya enviaste los fondos, espera a que se confirme antes de salir.',
      leavePartialBody:
          'Ya recibimos parte del pago. Si sales, dejarás de ver su estado aquí. Guarda el código del pago:',
      leaveConfirm: 'Salir',
      leaveStay: 'Seguir pagando',
      changeMethodError:
          'No pudimos cambiar el método de pago. Sigues pagando con el anterior.',
      paidLabel: "Recibido",
      remainingLabel: "Falta por pagar",
      expiredTitle: "El tiempo para pagar terminó",
    ),
  ),
  successes: DictionarySuccesses(
    success: 'Éxito',
  ),
  errors: DictionaryErrors(
    generic: 'Ocurrió un error inesperado.',
    publicKeyMissing: 'Falta la Public Key',
    config: 'Error de Configuración',
    timeout:
        'El tiempo para realizar el pago ha expirado. Por favor genera una nueva orden.',
    paymentFailed: 'El pago ha fallado. Por favor genera una nueva orden.',
    connectError: 'Error de conexión.',
    socketConnectionError: 'Error de conexión en el socket.',
    dataLoadError: 'No se pudo cargar los datos de pago.',
    qrFetchError:
        'No pudimos preparar el pago. Revisa tu conexión e intenta de nuevo, o elige otra red.',
    paymentProcessNotAvailable: 'El proceso de pago no está disponible.',
    getAssetsError: 'Error al obtener los activos.',
    unknownError: 'Ocurrió un error inesperado.',
    sandboxSimulatedError:
        'Error simulado (modo prueba). Este resultado no proviene de un pago real.',
  ),
);
