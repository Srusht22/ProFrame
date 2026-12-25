import 'device_room_other.dart'
    if (dart.library.js_interop) 'device_room_web.dart'
    as platform;
import 'kept_preferences.dart';

/// Makes the device's storage ready, before anything is read from it.
///
/// **On the web that is the browser's own database.** The records used to be
/// in the browser's small storage (`localStorage`), which holds about five
/// megabytes — some seventy full designs — and then refuses everything after.
/// The database holds as much as the device can spare, which is hundreds of
/// megabytes at the least. What was in the small storage is moved over the
/// first time, whole, before the application reads anything; the stores are
/// the same and know nothing of it.
///
/// Every write the device refuses is then remembered and said
/// ([KeptPreferences]).
Future<void> openDeviceRoom() async {
  await platform.open();
  KeptPreferences.install();
}
