import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/institutions/data/institution_remote_datasource.dart';
import 'package:pindo_future_mobile/features/institutions/domain/institution_entities.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/widgets/institution_profile_form.dart';
import 'package:pindo_future_mobile/features/institutions/presentation/widgets/specialties_editor.dart';

const _academy = <String, dynamic>{
  'id': 3,
  'slug': 'pipou',
  'type': 'academy',
  'type_label': 'أكاديمية',
  'track': 'academy',
  'name': 'academy pipou',
  'status': 'approved',
  'specialties': ['المحاسبة'],
};

void main() {
  test('the profile reads the specialties and drops blanks', () {
    final p = InstitutionProfile.fromJson({
      ..._academy,
      'specialties': ['AutoCAD', ' ', 'الطبخ'],
    });
    expect(p.specialties, ['AutoCAD', 'الطبخ']);
    expect(InstitutionProfile.fromJson(const {'id': 1}).specialties, isEmpty);
    expect(p.withImages(logoUrl: 'x').specialties, ['AutoCAD', 'الطبخ']);
  });

  testWidgets('the academy types or picks its specialties and saves them', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Map<String, dynamic>? sent;
    InstitutionProfile? saved;
    final api = InstitutionRemoteDataSource(
      apiClient: ApiClient(
        baseUrl: 'http://test/api/v1',
        client: MockClient((req) async {
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          final body = {
            'status': 'success',
            'data': {..._academy, 'specialties': sent!['specialties']},
          };
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      ),
      tokenProvider: () async => 't',
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SpecialtiesEditor(
            api: api,
            profile: InstitutionProfile.fromJson(_academy),
            onSaved: (p) => saved = p,
          ),
        ),
      ),
    ));

    // The saved one shows; a typed one is added; a suggestion is one tap.
    expect(find.byKey(const Key('profile_specialty_0')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('profile_specialty_input')), '  Excel   avancé ');
    await tester.tap(find.byKey(const Key('profile_specialty_add')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('profile_specialty_suggest_AutoCAD والرسم المعماري')));
    await tester.pump();
    // Academies are offered trades, not languages.
    expect(find.byKey(const Key('profile_specialty_suggest_الفرنسية')), findsNothing);
    // Typing one already there adds nothing.
    await tester.enterText(find.byKey(const Key('profile_specialty_input')), 'excel AVANCÉ');
    await tester.tap(find.byKey(const Key('profile_specialty_add')));
    await tester.pump();
    expect(find.text('3/20'), findsOneWidget);

    // Remove the first one.
    await tester.tap(
        find.descendant(of: find.byKey(const Key('profile_specialty_0')), matching: find.byIcon(Icons.close_rounded)));
    await tester.pump();

    await tester.tap(find.byKey(const Key('specialties_save')));
    await tester.pump(const Duration(milliseconds: 300));

    // Only the specialties are sent: the rest of the profile is untouched.
    expect(sent, {
      'specialties': ['Excel avancé', 'AutoCAD والرسم المعماري']
    });
    expect(saved?.specialties, ['Excel avancé', 'AutoCAD والرسم المعماري']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the form at the bottom of «واجهتي» no longer holds the specialties', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: InstitutionProfileForm(
            api: InstitutionRemoteDataSource(
              apiClient:
                  ApiClient(baseUrl: 'http://test/api/v1', client: MockClient((_) async => http.Response('{}', 200))),
              tokenProvider: () async => 't',
            ),
            profile: InstitutionProfile.fromJson(_academy),
            onSaved: (_) {},
          ),
        ),
      ),
    ));
    expect(find.byKey(const Key('profile_specialties')), findsNothing);
    expect(find.byKey(const Key('profile_headline')), findsOneWidget);
  });
}
