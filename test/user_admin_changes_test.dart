import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ktu_assist_admin_app/core/api.dart';
import 'package:ktu_assist_admin_app/features/forms/response_user_dialog.dart';
import 'package:ktu_assist_admin_app/features/users/user_form_responses.dart';
import 'package:ktu_assist_admin_app/features/users/user_manage_page.dart';
import 'package:ktu_assist_admin_app/features/users/user_roles_page.dart';
import 'package:ktu_assist_admin_app/widgets/forms.dart';

import 'admin_parity_test.dart' show host, jsonResponse;

void main() {
  tearDown(() => api = Api.instance);

  testWidgets('optional role award is included in role assignment', (
    tester,
  ) async {
    http.Request? saved;
    api = Api(
      client: MockClient((r) async {
        if (r.method == 'PUT') {
          saved = r;
          return jsonResponse({'points_balance': 500});
        }
        return jsonResponse({
          'roles': [
            {
              'id': 1,
              'name': 'Campus Ambassador',
              'code': 'ca',
              'status': 'active',
            },
          ],
          'data': [],
        });
      }),
    );
    await tester.pumpWidget(host(const UserRolesPage(userId: 7)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, 'Campus Ambassador'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Award points'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(FormSheet),
            matching: find.byType(TextField),
          )
          .first,
      '500',
    );
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save assignments'));
    await tester.pumpAndSettle();
    expect(jsonDecode(saved!.body)['assignments'], [
      {'associative_role_id': 1, 'expires_at': null, 'award_points': 500},
    ]);
  });

  testWidgets('previously awarded points cannot be entered again', (
    tester,
  ) async {
    api = Api(
      client: MockClient(
        (r) async => jsonResponse({
          'roles': [
            {
              'id': 1,
              'name': 'Campus Ambassador',
              'code': 'ca',
              'status': 'active',
              'award_points_credited': 500,
            },
          ],
          'data': [
            {'associative_role_id': 1, 'status': 'active', 'expires_at': null},
          ],
        }),
      ),
    );
    await tester.pumpWidget(host(const UserRolesPage(userId: 7)));
    await tester.pumpAndSettle();
    expect(find.text('500 points already awarded'), findsOneWidget);
    final tile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Award points'),
    );
    expect(tile.onTap, isNull);
  });

  testWidgets('forms tab loads submitted answers and pages', (tester) async {
    api = Api(
      client: MockClient(
        (r) async => jsonResponse({
          'data': [
            {
              'id': 4,
              'created_at': '2026-12-02T12:00:00Z',
              'form': {
                'id': 9,
                'title': 'Ambassador application',
                'fields': [
                  {'key': 'reason', 'label': 'Why join?'},
                ],
              },
              'answers': {'reason': 'Help students'},
            },
          ],
          'meta': {'page': 1, 'last_page': 1, 'total': 1},
        }),
      ),
    );
    await tester.pumpWidget(
      host(
        const Scaffold(
          body: SingleChildScrollView(child: UserFormResponses(userId: 7)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Submitted forms (1)'), findsOneWidget);
    await tester.tap(find.text('Ambassador application'));
    await tester.pumpAndSettle();
    expect(find.text('Why join?'), findsOneWidget);
    expect(find.text('Help students'), findsOneWidget);
    expect(find.text('Open form responses'), findsOneWidget);
  });

  testWidgets('respondent popup loads user details', (tester) async {
    api = Api(
      client: MockClient(
        (r) async => jsonResponse({
          'id': 7,
          'name': 'Anu',
          'email': 'anu@example.com',
          'role': 'student',
          'status': 'active',
        }),
      ),
    );
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showResponseUser(context, 7),
              child: const Text('View respondent'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('View respondent'));
    await tester.pumpAndSettle();
    expect(find.text('User details'), findsOneWidget);
    expect(find.text('anu@example.com'), findsOneWidget);
    expect(find.text('Open full profile'), findsOneWidget);
  });

  testWidgets('account status sends the selected active value', (tester) async {
    http.Request? saved;
    api = Api(
      client: MockClient((r) async {
        if (r.method == 'PUT') {
          saved = r;
          return jsonResponse({
            'user': {'status': 'active'},
          });
        }
        return jsonResponse({
          'id': 7,
          'name': 'Anu',
          'role': 'student',
          'status': 'pending',
        });
      }),
    );
    await tester.pumpWidget(host(const UserManagePage(userId: 7)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Account status'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active').last);
    await tester.pumpAndSettle();
    expect(jsonDecode(saved!.body), {'status': 'active'});
  });
}
