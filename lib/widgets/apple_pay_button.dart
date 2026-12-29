import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Apple's official Apple Pay button (PKPaymentButton, drawn by iOS). App Review 4.9: the Apple Pay
/// mark alone must not be used as a button. iPhone/iPad only; native side in ios/Runner/AppDelegate.swift.
class ApplePayButton extends StatefulWidget {
  final VoidCallback onPressed;
  const ApplePayButton({super.key, required this.onPressed});

  @override
  State<ApplePayButton> createState() => _ApplePayButtonState();
}

class _ApplePayButtonState extends State<ApplePayButton> {
  MethodChannel? _channel;

  void _created(int id) {
    _channel = MethodChannel('omraway/apple_pay_button_$id')
      ..setMethodCallHandler((call) async {
        if (call.method == 'pressed' && mounted) widget.onPressed();
      });
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 48,
        child: UiKitView(
          viewType: 'omraway/apple_pay_button',
          onPlatformViewCreated: _created,
          gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
            Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
          },
        ),
      );
}
