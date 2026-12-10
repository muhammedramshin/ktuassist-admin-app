import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ktu_assist_admin_app/core/api.dart';
import 'package:ktu_assist_admin_app/features/partners/partners_pages.dart';

http.Response response(Object value) => http.Response(
  jsonEncode(value),
  200,
  headers: {'content-type': 'application/json'},
);
void main() {
  tearDown(() {
    api = Api.instance;
  });
  testWidgets('partner configuration is saved only after a change', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final services = {'events': true, 'jobs': false, 'tuition': false};
    api = Api(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'PUT')
          services.addAll(Map<String, bool>.from(jsonDecode(request.body)));
        if (request.url.path.endsWith('/listings/events'))
          return response({'data': [], 'current_page': 1, 'last_page': 1});
        return response({
          'data': {
            'id': 2,
            'user_id': 7,
            'user': {'name': 'Tutor', 'status': 'active'},
            'approval_status': 'approved',
            'listing_services': services,
            'registration_methods': {
              'events': ['none'],
              'jobs': ['email'],
              'tuition': ['none'],
            },
          },
          'service_requests': [],
          'listing_counts': {},
        });
      }),
    );
    await tester.pumpWidget(const MaterialApp(home: PartnerManagePage(id: 2)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Listing configuration'));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Save configuration');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Tuition'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final saved = requests.singleWhere((r) => r.method == 'PUT');
    expect(saved.url.path, '/api/admin/partners/2/listing-services');
    expect(jsonDecode(saved.body), {
      'events': true,
      'jobs': false,
      'tuition': true,
    });
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
  });
}
