/// Receives the silent push that says a new patch is ready.
abstract interface class IPatchPushService {
  /// Fires when the push arrives while the app is open.
  Stream<void> get onPatchPush;

  /// Starts listening. Never throws: without Firebase the app still works and
  /// finds patches when it opens.
  Future<void> initialize();
}
