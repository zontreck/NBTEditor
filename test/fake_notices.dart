import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nbteditor/astara/api.dart';
import 'package:nbteditor/astara/config.dart' as config;
import 'package:nbteditor/astara/notices.dart';

/// Atlantis' feed of notices.
class FakeFeed {
  final notices = <Json>[];
  bool isDown = false;
  bool authorized = false;
  int asked = 0;

  void add(int id, {String? product, String title = 'Hello', String? link}) =>
      notices.insert(0, {
        'id': id,
        'product': product,
        'kind': 'news',
        'title': '$title $id',
        'body': 'More about it.',
        'link': link,
        'sent_at': '2026-12-27T10:00:00.000Z',
      });

  late final api = AstaraApi(
    Uri.parse('http://atlantis.test'),
    client: MockClient((request) async {
      asked++;
      if (isDown) throw http.ClientException('down');
      authorized |= request.headers.containsKey('authorization');
      final query = request.url.queryParameters;
      final product = query['product'];
      const known = {config.desktopProduct, config.mobileProduct, 'forkcraft'};
      if (request.url.path != '/notices' ||
          product != null && !known.contains(product)) {
        return http.Response(
          jsonEncode({
            'error': {'code': 'not_found', 'message': 'No such product.'},
          }),
          404,
        );
      }
      final after = int.parse(query['after'] ?? '0');
      return http.Response(
        jsonEncode({
          'notices': [
            for (final notice in notices)
              if ((notice['product'] == null || notice['product'] == product) &&
                  (notice['id'] as int) > after)
                notice,
          ],
        }),
        200,
      );
    }),
  );
}

class FakeNotifier implements Notifier {
  final shown = <int>[];
  bool allowed = true;

  /// What people say when the system asks.
  bool answer = true;
  bool watches = false;
  VoidCallback? tap;

  @override
  Future<void> start(VoidCallback onTap) async => tap = onTap;
  @override
  Future<bool> isAllowed() async => allowed;
  @override
  Future<bool> ask() async => allowed = answer;
  @override
  Future<void> show(Notice notice) async => shown.add(notice.id);
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> watchInBackground(bool watch) async => watches = watch;
}
