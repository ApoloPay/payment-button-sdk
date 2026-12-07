import 'package:nexora_smartpay_sdk/nexora_smartpay_sdk.dart';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../models/client_response.dart';

enum SocketEvents {
  fundsReceived('funds_received'),
  partialPayment('partial_payment'),
  unknownEvent('unknown_event');

  const SocketEvents(this.value);
  final String value;

  static SocketEvents fromValue(String value) {
    return SocketEvents.values.firstWhere(
      (e) => e.value == value,
      orElse: () => SocketEvents.unknownEvent,
    );
  }
}

class _SocketResponse<T> {
  final bool success;
  final SocketEvents event;
  final String message;
  final T result;

  _SocketResponse({
    required this.success,
    required this.event,
    required this.message,
    required this.result,
  });

  Map<String, dynamic> toJson() => {
        'success': success,
        'event': event,
        'message': message,
        'result': result,
      };

  factory _SocketResponse.fromJson(Map<String, dynamic> json) {
    return _SocketResponse(
      success: json['success'],
      event: SocketEvents.fromValue(json['event']),
      message: json['message'],
      result: json['result'],
    );
  }
}

class SocketService {
  SocketService(this.options);
  final SmartPayOptions options;
  io.Socket? _socket;

  /// Base URL the socket connects to, taken from the options' client.
  String get url => options.client.socketUrl;

  void connect(String processId) {
    if (_socket != null && _socket!.connected) return;

    _socket = io.io(
      url,
      io.OptionBuilder()
          .setTransports([kIsWeb ? 'polling' : 'websocket'])
          .disableAutoConnect()
          .setExtraHeaders({'x-public-key': options.client.getPublicKey()})
          .build(),
    );

    _socket?.onConnect((_) {
      debugPrint('Socket.io Conectado.');
      _socket?.emit('process:connect', {'processId': processId});
    });

    _socket?.on('process:message', (data) {
      final response = _SocketResponse.fromJson(data);

      if (!response.success) {
        return options.onError?.call(ClientError(
          code: ClientCode.paymentFailed,
          message: response.message.isNotEmpty
              ? response.message
              : I18n.t.errors.paymentFailed,
        ));
      }

      if (response.event == SocketEvents.partialPayment) {
        return options.onPartialPayment?.call(ClientResponse(
          code: ClientCode.paymentPartial,
          message: response.message,
          result: PartialPaymentResponseData.fromJson(response.result),
        ));
      }

      if (response.event == SocketEvents.fundsReceived) {
        return options.onSuccess?.call(ClientResponse(
          code: ClientCode.paymentSuccess,
          message: response.message,
          result: QrResponseData.fromJson(response.result),
        ));
      }
    });

    _socket?.onConnectError((error) {
      options.onError?.call(ClientError.fromError(
        error,
        code: ClientCode.connectError,
        message: I18n.t.errors.connectError,
      ));
      disconnect();
    });

    _socket?.onDisconnect((reason) {
      debugPrint('Socket.io Desconectado: $reason');
    });

    _socket?.connect();
  }

  void disconnect() {
    if (_socket != null) {
      _socket?.disconnect();
      _socket = null;
    }
  }
}
