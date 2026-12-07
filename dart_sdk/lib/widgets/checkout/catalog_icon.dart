import 'dart:typed_data';

import 'package:flutter/material.dart';

/// The catalog icon of an asset or network: a URL from the API, or a `data:`
/// URI (the sandbox fallback catalog). Shows [fallback] (nothing by default)
/// when there is no icon or it fails to load.
class CatalogIcon extends StatelessWidget {
  const CatalogIcon(
    this.source, {
    super.key,
    this.size = 24,
    this.fallback,
  });

  final String? source;
  final double size;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final source = this.source;
    final fallback = this.fallback ?? const SizedBox.shrink();
    if (source == null || source.isEmpty) return fallback;

    Widget onError(BuildContext context, Object error, StackTrace? stack) =>
        fallback;

    final Widget image;
    if (source.startsWith('data:')) {
      final Uint8List bytes;
      try {
        bytes = UriData.parse(source).contentAsBytes();
      } catch (_) {
        return fallback;
      }
      image = Image.memory(
        bytes,
        width: size,
        height: size,
        filterQuality: FilterQuality.high,
        errorBuilder: onError,
      );
    } else {
      image = Image.network(
        source,
        width: size,
        height: size,
        filterQuality: FilterQuality.high,
        errorBuilder: onError,
      );
    }
    return ClipOval(child: image);
  }
}
