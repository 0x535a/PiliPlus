import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:PiliPlus/utils/device_utils.dart';

abstract final class IosNavigation {
  static const channel = MethodChannel('com.example.piliplus/navigation');

  static bool isAvailable = false;

  static Future<void> init() async {
    if (DeviceUtils.isTablet) {
      isAvailable = false;
      return;
    }
    try {
      isAvailable =
          await channel
                  .invokeMethod<bool>('isSupported')
                  .timeout(const Duration(seconds: 1)) ??
              false;
    } on MissingPluginException {
      isAvailable = false;
    } on PlatformException catch (error) {
      debugPrint('iOS navigation unavailable: $error');
    } on TimeoutException {
      isAvailable = false;
    }
  }

  static void send(String method, [Object? value]) {
    unawaited(channel.invokeMethod<void>(method, value));
  }
}

/// A single activation of the system search field.
class IosSearchSession {
  IosSearchSession(this.hintText);

  final String? hintText;
  String _text = '';
  bool _submitWhenAttached = false;
  ValueChanged<String>? _onChanged;
  VoidCallback? _onSubmit;

  void attach(ValueChanged<String> onChanged, VoidCallback onSubmit) {
    _onChanged = onChanged;
    _onSubmit = onSubmit;
    if (_text.isNotEmpty) onChanged(_text);
    if (_submitWhenAttached) {
      _submitWhenAttached = false;
      onSubmit();
    }
  }

  void detach() {
    _onChanged = null;
    _onSubmit = null;
  }

  void receiveText(String value, {bool submit = false}) {
    if (_text != value) {
      _text = value;
      _onChanged?.call(value);
    }
    if (submit) {
      final onSubmit = _onSubmit;
      if (onSubmit == null) {
        _submitWhenAttached = true;
      } else {
        onSubmit();
      }
    }
  }

  void updateText(String value) {
    if (_text == value) return;
    _text = value;
    IosNavigation.send('searchText', value);
  }
}
