import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'app.dart';
import 'downloads.dart';
import 'engine.dart';
import 'phone.dart';
import 'player.dart';
import 'router.dart';
import 'store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));

  const secrets = FlutterSecureStorage();
  api = Api(apiAddress, (
    read: () => secrets.read(key: 'login'),
    write: (value) => secrets.write(key: 'login', value: value),
  ));
  final (folder, _) = await (getApplicationSupportDirectory(), api.restore()).wait;
  store = Store(folder);
  downloads = Downloads(api, store, folder, FileDownloader());
  player = Player(api, store, Engine(), saved: downloads.audio, bitrate: fittingBitrate);
  router = makeRouter();
  wire();

  runApp(const MusifyApp());
  // Next to the first frame, not before it. A media button can start the app without any screen, and Android then only
  // waits a few seconds for the notification.
  unawaited(
    AudioService.init(
      builder: () => MediaControls(player, cover: downloads.cover),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'app.vercel.musify_adv.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationIcon: 'drawable/ic_notification',
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    ).then((_) {
      // The login may have ended before Android's side was there to hear of it.
      if (player.current == null) unawaited(forgetSong());
    }),
  );
  unawaited(downloads.resume());
}

class MusifyApp extends StatelessWidget {
  const MusifyApp({super.key});

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      title: 'Musify',
      debugShowCheckedModeBanner: false,
      theme: theme,
      scaffoldMessengerKey: messenger,
      routerConfig: router,
      builder: (_, child) => AnnotatedRegion(value: systemBars, child: child!),
    ),
  );
}
