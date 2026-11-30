bool get referralSmsAvailable => false;

Future<bool> composeReferralSms(String phone, String code) async => false;

bool get guestSmsAvailable => false;
Future<bool> composeGuestSms(String link) async => false;

bool get guestSmsToAvailable => false;
Future<bool> composeGuestSmsTo(String phone, String link) async => false;

Future<bool> composeLocalizedReferralSms(String phone, String code, String language) async => false;
