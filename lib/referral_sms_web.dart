import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('tongyeokComposeReferralSms')
external JSPromise<JSBoolean> _compose(String phone, String code);

bool get referralSmsAvailable =>
    globalContext.has('tongyeokComposeReferralSms');

Future<bool> composeReferralSms(String phone, String code) async =>
    (await _compose(phone, code).toDart).toDart;

@JS('tongyeokComposeGuestSms')
external JSPromise<JSBoolean> _composeGuest(String link);
bool get guestSmsAvailable => globalContext.has('tongyeokComposeGuestSms');
Future<bool> composeGuestSms(String link) async =>
    (await _composeGuest(link).toDart).toDart;

@JS('tongyeokComposeGuestSmsTo')
external JSPromise<JSBoolean> _composeGuestTo(String phone, String link);

bool get guestSmsToAvailable => globalContext.has('tongyeokComposeGuestSmsTo');
Future<bool> composeGuestSmsTo(String phone, String link) async =>
    (await _composeGuestTo(phone, link).toDart).toDart;

@JS('tongyeokComposeLocalizedReferralSms')
external JSPromise<JSBoolean> _composeLocalized(
  String phone,
  String code,
  String language,
);

Future<bool> composeLocalizedReferralSms(
  String phone,
  String code,
  String language,
) async {
  try {
    if (globalContext.has('tongyeokComposeLocalizedReferralSms')) {
      return (await _composeLocalized(phone, code, language).toDart).toDart;
    }
    return referralSmsAvailable && await composeReferralSms(phone, code);
  } catch (_) {
    return false;
  }
}
