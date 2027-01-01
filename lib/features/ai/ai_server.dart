import 'dart:convert';

import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import 'ai_answers.dart';

/// One earlier turn sent with a question, so follow-ups make sense.
typedef AiTurn = ({bool mine, String text});

/// What the server said: an answer, or a message why not.
class AiReply {
  final AiAnswer? answer;
  final String? problem;

  /// The server could not be reached or had trouble: an answer from this
  /// device is better than nothing.
  final bool canAnswerHere;

  const AiReply.answer(AiAnswer this.answer)
      : problem = null,
        canAnswerHere = false;

  const AiReply.problem(String this.problem, {this.canAnswerHere = false})
      : answer = null;

  /// No plan: the message with a link to the plans.
  AiReply.noPlan()
      : answer = AiAnswer(
          text: tr('Trezora AI needs an active plan. See the plans to keep '
              'using it.'),
          moreLabel: tr('See plans'),
          moreRoute: '/subscription',
        ),
        problem = null,
        canAnswerHere = false;
}

/// Asks Trezora AI on the server (Gemini, with read-only access to this
/// shop's synced numbers). Needs the online account.
abstract final class AiServer {
  /// Earlier turns sent with a question.
  static const maxTurns = 6;

  static bool get available => SyncService.isConnected;

  /// Pages the app opens from an answer; anything else is dropped.
  static final _route = RegExp(
      r'^/(customers|products/view|invoices)/[A-Za-z0-9_.:%-]{1,120}$|'
      r'^/(customers|inventory/alerts|dashboard|profit-loss|invoices|expenses|scan|products|subscription)$');

  static Future<AiReply> ask(String question, List<AiTurn> history,
      {required bool onComputer}) async {
    try {
      final response = await SyncService.postSignedIn(
        '/api/ai/chat',
        {
          'question': question,
          'history': [
            for (final t in history.reversed.take(maxTurns).toList().reversed)
              {
                'role': t.mine ? 'user' : 'assistant',
                'text': t.text.length > 2000 ? t.text.substring(0, 2000) : t.text,
              },
          ],
          'language': L10n.isSwahili ? 'sw' : 'en',
          'device': onComputer ? 'computer' : 'phone',
        },
        timeout: const Duration(seconds: 70),
      );
      final body = _json(response.body);
      if (response.statusCode == 200 && body != null) {
        final answer = parse(body);
        if (answer != null) return AiReply.answer(answer);
      }
      return switch ((response.statusCode, body?['reason'])) {
        (_, 'plan') => AiReply.noPlan(),
        (_, 'daily_limit') => AiReply.problem(tr(
            'You have asked all the questions for today. Try again tomorrow.')),
        (_, 'bad_answer') => AiReply.problem(
            tr('Trezora AI could not answer that. Try asking in another way.')),
        (429, _) => AiReply.problem(
            tr('Too many questions at once. Wait a minute and try again.')),
        (401, _) => AiReply.problem(tr(
            'Sign in to your online account again to use Trezora AI.')),
        (422, _) => AiReply.problem(
            tr('That question is too long. Ask it in fewer words.')),
        _ => AiReply.problem(
            tr('Trezora AI is not available right now. Try again in a '
                'moment.'),
            canAnswerHere: true),
      };
    } catch (_) {
      return AiReply.problem(
          tr('No internet connection. Check it and try again.'),
          canAnswerHere: true);
    }
  }

  /// [v] when it is a page the app may open from an answer, else null.
  static String? safeRoute(Object? v) {
    var r = v is String ? v.trim() : '';
    if (r.length > 200) r = r.substring(0, 200);
    return _route.hasMatch(r) && !r.contains('..') ? r : null;
  }

  static Map? _json(String body) {
    try {
      final v = jsonDecode(body);
      return v is Map ? v : null;
    } catch (_) {
      return null;
    }
  }

  /// The server's answer, checked again here.
  static AiAnswer? parse(Map body) {
    String str(Object? v, [int max = 1500]) {
      final s = v is String ? v.trim() : '';
      return s.length > max ? s.substring(0, max) : s;
    }

    final text = str(body['text']);
    if (text.isEmpty) return null;
    final more = body['more'];
    return AiAnswer(
      text: text,
      rows: [
        for (final r in (body['rows'] is List ? body['rows'] as List : const []))
          if (r is Map && str(r['title'], 300).isNotEmpty)
            AiRow(
              str(r['title'], 300),
              subtitle: str(r['subtitle'], 120),
              value: str(r['value'], 40),
              warn: r['warn'] == true,
              route: safeRoute(r['route']),
            ),
      ].take(10).toList(),
      steps: body['steps'] == true,
      moreLabel: more is Map && safeRoute(more['route']) != null
          ? str(more['label'], 40)
          : null,
      moreRoute: more is Map ? safeRoute(more['route']) : null,
      suggestions: [
        for (final q in (body['follow_ups'] is List
            ? body['follow_ups'] as List
            : const []))
          if (str(q, 100).isNotEmpty) str(q, 100),
      ].take(3).toList(),
    );
  }
}
