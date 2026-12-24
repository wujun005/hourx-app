import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

FirebaseOptions? customerPushOptions() {
  if (kIsWeb) return null;
  const projectId = String.fromEnvironment('HOURX_FCM_PROJECT_ID');
  const senderId = String.fromEnvironment('HOURX_FCM_SENDER_ID');
  final (appId, apiKey) = switch (defaultTargetPlatform) {
    TargetPlatform.iOS => (
      const String.fromEnvironment('HOURX_FCM_IOS_APP_ID'),
      const String.fromEnvironment('HOURX_FCM_IOS_API_KEY'),
    ),
    TargetPlatform.android => (
      const String.fromEnvironment('HOURX_FCM_ANDROID_APP_ID'),
      const String.fromEnvironment('HOURX_FCM_ANDROID_API_KEY'),
    ),
    _ => ('', ''),
  };
  if ([appId, apiKey, projectId, senderId].any((value) => value.isEmpty)) {
    return null;
  }
  return FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: senderId,
    projectId: projectId,
    iosBundleId: defaultTargetPlatform == TargetPlatform.iOS
        ? 'com.hourxhome.customer'
        : null,
  );
}
