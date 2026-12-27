import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

import 'api.dart';
import 'config.dart' as config;
import 'notices.dart';
import 'vault.dart';

/// Also in ios/Runner/Info.plist.
const _task = 'com.zontreck.nbtedit.notices';

/// What Android and iOS start now and then while the app is closed.
@pragma('vm:entry-point')
void lookForNotices() => Workmanager().executeTask((_, _) async {
  DartPluginRegistrant.ensureInitialized();
  final notices = Notices(
    api: AstaraApi(config.atlantisUrl),
    store: Preferences(),
    notifier: SystemNotifier(),
  );
  try {
    await notices.checkInBackground();
  } catch (_) {
    // There is a next time.
  }
  return true;
});

class SystemNotifier implements Notifier {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
  MacOSFlutterLocalNotificationsPlugin? get _mac => _plugin
      .resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin
      >();

  /// Whether it works at all, which it doesn't on a Linux without a desktop.
  bool _works = false;

  @override
  Future<void> start(VoidCallback onTap) async {
    // People are asked later, and not by surprise.
    const apple = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          iOS: apple,
          macOS: apple,
          linux: LinuxInitializationSettings(defaultActionName: 'Open'),
          windows: WindowsInitializationSettings(
            appName: 'NBT Editor',
            appUserModelId: 'com.zontreck.nbtedit',
            guid: '7c0e5f0b-3a0c-4b53-9d0e-5b1c7c2f8e64',
          ),
        ),
        onDidReceiveNotificationResponse: (_) => onTap(),
      );
      _works = true;
      if (Platform.isLinux) return;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) onTap();
    } catch (e) {
      debugPrint('Notifications: $e');
    }
  }

  @override
  Future<bool> isAllowed() async {
    if (!_works) return false;
    try {
      if (Platform.isAndroid) {
        return await _android?.areNotificationsEnabled() ?? false;
      }
      if (Platform.isIOS) {
        return (await _ios?.checkPermissions())?.isEnabled ?? false;
      }
      if (Platform.isMacOS) {
        return (await _mac?.checkPermissions())?.isEnabled ?? false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> ask() async {
    try {
      await _android?.requestNotificationsPermission();
      await _ios?.requestPermissions(alert: true, sound: true);
      await _mac?.requestPermissions(alert: true, sound: true);
    } catch (e) {
      debugPrint('Notifications: $e');
    }
    return isAllowed();
  }

  @override
  Future<void> show(Notice notice) async {
    try {
      await _plugin.show(
        id: notice.id & 0x7fffffff,
        title: notice.title,
        body: notice.body.isEmpty ? null : notice.body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'announcements',
            'Announcements',
            channelDescription: 'News, updates and maintenance',
            styleInformation: BigTextStyleInformation(notice.body),
          ),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
          linux: const LinuxNotificationDetails(),
          windows: const WindowsNotificationDetails(),
        ),
      );
    } catch (e) {
      debugPrint('Notifications: $e');
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _plugin.openAppNotificationSettings();
    } catch (_) {}
  }

  @override
  Future<void> watchInBackground(bool watch) async {
    // Computers have nothing for this that ends with the app.
    if (!config.isMobile) return;
    try {
      if (!watch) return await Workmanager().cancelByUniqueName(_task);
      await Workmanager().initialize(lookForNotices);
      await Workmanager().registerPeriodicTask(
        _task,
        _task,
        // At the earliest. Both systems wait for a good moment, and iOS goes by
        // how often the app is used.
        frequency: const Duration(hours: 3),
        initialDelay: const Duration(hours: 1),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (e) {
      debugPrint('Notices in the background: $e');
    }
  }
}
