import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'app_language.dart';

class MessageBubble extends StatelessWidget {
  final String senderId, currentUserId, originalText, translatedText;
  final DateTime timestamp;
  final String? sourceLang, targetLang;
  final String translationStatus;
  final bool sent, read, showReviewerLanguages;
  final VoidCallback? onRetry, onReportTranslation;
  const MessageBubble({
    super.key,
    required this.senderId,
    required this.currentUserId,
    required this.originalText,
    required this.translatedText,
    required this.timestamp,
    this.sourceLang,
    this.targetLang,
    this.translationStatus = 'pending',
    this.sent = true,
    this.read = false,
    this.showReviewerLanguages = false,
    this.onRetry,
    this.onReportTranslation,
  });

  @override
  Widget build(BuildContext context) {
    final mine = senderId == currentUserId;
    final primary = LanguageScope.of(context).code;
    final source = sourceLang ?? 'ko';
    final values = <String, String>{source: originalText};
    if (translationStatus == 'done' &&
        targetLang != null &&
        translatedText.isNotEmpty) {
      values[targetLang!] = translatedText;
    }
    final color = mine ? Colors.white : const Color(0xFF172635);
    final message =
        values[primary] ??
        tr(context, switch (translationStatus) {
          'failed' => 'translationFailed',
          'no_credit' => 'creditNoBalance',
          'no_day_pass' => 'adPairNeedsPass',
          'unavailable' => 'creditUnavailable',
          _ => 'translationPending',
        });

    final otherLanguage = primary == 'ko' ? 'mn' : 'ko';
    final reviewerText = showReviewerLanguages ? values[otherLanguage] : null;

    final bubble = Container(
      key: const ValueKey('message-surface'),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? const Color(0xFF5268D8) : Colors.white,
        border: mine ? null : Border.all(color: const Color(0xFFC2CFDE)),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(14),
          topRight: const Radius.circular(14),
          bottomLeft: Radius.circular(mine ? 14 : 4),
          bottomRight: Radius.circular(mine ? 4 : 14),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            textWidthBasis: TextWidthBasis.longestLine,
            style: TextStyle(fontSize: 16, height: 1.3, color: color),
          ),
          if (reviewerText != null) ...[
            const SizedBox(height: 5),
            Text(reviewerText, style: TextStyle(fontSize: 14, color: color)),
          ],
          if (translationStatus != 'done' && onRetry != null && primary == 'mn')
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: color),
              child: Text(tr(context, 'retryTranslation')),
            ),
        ],
      ),
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth:
                MediaQuery.sizeOf(context).width < 600
                    ? MediaQuery.sizeOf(context).width * 0.87
                    : 490,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              GestureDetector(onLongPress: onReportTranslation, child: bubble),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: mine ? WrapAlignment.end : WrapAlignment.start,
                children: [
                  if (onReportTranslation != null)
                    IconButton(
                      onPressed: onReportTranslation,
                      tooltip: tr(context, 'reportTranslation'),
                      icon: const Icon(Icons.flag_outlined, size: 18),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2, left: 3, right: 3),
                    child: Text(
                      '${DateFormat('yyyy.MM.dd HH:mm', primary).format(timestamp)}${mine ? ' · ${tr(context, !sent
                              ? 'sending'
                              : read
                              ? 'read'
                              : 'sent')}' : ''}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF465666),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
