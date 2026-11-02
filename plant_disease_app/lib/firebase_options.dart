// Firebase client configuration is supplied at build time.
// Copy firebase_config.example.json to firebase_config.json, replace its
// example values with your own Firebase app settings, then use
// --dart-define-from-file=firebase_config.json when running or building.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError('Firebase configuration is provided for Android only.');
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError('Firebase configuration is provided for Android only.');
    }
    return android;
  }

  static FirebaseOptions get android {
    const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
    const appId = String.fromEnvironment('FIREBASE_APP_ID');
    const messagingSenderId =
        String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
    const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
    const databaseURL = String.fromEnvironment('FIREBASE_DATABASE_URL');
    const storageBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');

    if ([apiKey, appId, messagingSenderId, projectId, databaseURL, storageBucket]
        .any((value) => value.isEmpty || value.startsWith('YOUR_'))) {
      throw StateError(
        'Firebase is not configured. Copy firebase_config.example.json to '
        'firebase_config.json, fill in your Firebase app values, and run with '
        '--dart-define-from-file=firebase_config.json.',
      );
    }

    return const FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: messagingSenderId,
      projectId: projectId,
      databaseURL: databaseURL,
      storageBucket: storageBucket,
    );
  }
}
