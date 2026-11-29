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
