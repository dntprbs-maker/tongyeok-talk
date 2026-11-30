enum StartupDestination { welcome, phone, chats, changedAccount }

Future<StartupDestination> resolveStartupSession({
  required String uid,
  required String? Function() currentUid,
  required Future<bool> Function() profileExistsOnServer,
  required Future<void> Function() signOut,
  required Future<bool> Function() isQaSession,
  required Future<bool> Function() hasPhoneOnServer,
}) async {
  if (currentUid() != uid) return StartupDestination.changedAccount;

  final bool profileExists = await profileExistsOnServer();
  if (currentUid() != uid) return StartupDestination.changedAccount;

  if (!profileExists) {
    await signOut();
    return currentUid() == null
        ? StartupDestination.welcome
        : StartupDestination.changedAccount;
  }

  final bool qaSession = await isQaSession();
  if (currentUid() != uid) return StartupDestination.changedAccount;
  if (qaSession) return StartupDestination.chats;

  final bool hasPhone = await hasPhoneOnServer();
  if (currentUid() != uid) return StartupDestination.changedAccount;

  return hasPhone ? StartupDestination.chats : StartupDestination.phone;
}
