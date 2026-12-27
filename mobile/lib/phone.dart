import 'package:flutter/services.dart';

import 'app.dart';

/// What only Android itself can do, see Phone.kt.
const _phone = MethodChannel('musify/phone');

/// Android's list of apps to share a link with. Without one, the link goes to the clipboard.
Future<void> shareLink(String words, String link) async {
  try {
    await _phone.invokeMethod<void>('share', '$words\n$link');
  } on Exception {
    await Clipboard.setData(ClipboardData(text: link));
    toast('Link copied. Anyone with it can listen.', kind: Tone.success);
  }
}

/// Takes the last song off the home screen's widget and out of the notifications.
Future<void> forgetSong() async {
  try {
    await _phone.invokeMethod<void>('forgetSong');
  } on Exception {
    // Android 8 has no widget.
  }
}

/// The bitrate that suits the connection: less with Data Saver on, or on a slow network.
Future<int> fittingBitrate() async {
  try {
    return await _phone.invokeMethod<int>('bitrate') ?? 320;
  } on Exception {
    return 320;
  }
}
