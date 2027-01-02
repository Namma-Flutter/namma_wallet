/// Downloads Shorebird patches: small fixes that need no store update.
// ignore: one_member_abstracts
abstract interface class IAppUpdateService {
  /// Downloads a newer patch if there is one.
  ///
  /// Returns the number of the patch that is waiting for an app restart, or
  /// `null` if there is none or the check failed.
  Future<int?> checkForReadyPatch();
}
