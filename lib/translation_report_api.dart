import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

Future<Map<String, dynamic>> translationReportApi(
  Map<String, Object?> payload,
) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) throw StateError('signed_out');
  final token = await user.getIdToken();
  final endpoint =
      kIsWeb
          ? Uri.base.resolve('/translation-report')
          : Uri.https(
            'asia-northeast3-tongyeok-talk-lab-20261024.cloudfunctions.net',
            '/translationReportApi',
          );
  final response = await http
      .post(
        endpoint,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(payload),
      )
      .timeout(const Duration(seconds: 125));
  if (response.statusCode != 200) throw StateError('report_unavailable');
  return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
}
