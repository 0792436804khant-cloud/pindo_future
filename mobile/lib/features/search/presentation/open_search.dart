import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';
import '../../auth/domain/entities/user.dart';
import '../../courses/data/datasources/course_remote_datasource.dart';
import '../../courses/data/repositories/course_repository_impl.dart';
import '../../courses/presentation/controllers/course_controller.dart';
import '../../courses/presentation/screens/teacher_showcase_screen.dart';
import '../../institutions/data/institution_remote_datasource.dart';
import '../../institutions/presentation/screens/institution_public_screen.dart';
import '../../institutions/presentation/screens/languages_academies_screen.dart';
import '../data/search_api.dart';
import 'search_screen.dart';

/// Opens the search above any screen and takes each result to its page.
/// [onJoinLive] enters a class; without it (a parent) a class opens its teacher's page.
Future<void> openSearch(BuildContext context, {required User user, String? type, ValueChanged<String>? onJoinLive}) {
  final navigator = Navigator.of(context);
  Future<String?> token() => AuthLocalDataSourceImpl().getToken();
  final apiClient = ApiClient();

  void openTeacher(String teacherId) => navigator.push(MaterialPageRoute<void>(
        builder: (_) => TeacherShowcaseScreen(
          teacherId: teacherId,
          controller: CourseController(
            courseRepository: CourseRepositoryImpl(
              remoteDataSource: CourseRemoteDataSourceImpl(apiClient: apiClient),
              authLocalDataSource: AuthLocalDataSourceImpl(),
            ),
          ),
        ),
      ));

  Future<void> openInstitution(SearchResult r) async {
    final showCohorts = await navigator.push<bool>(MaterialPageRoute(
      builder: (_) => InstitutionPublicScreen(
        api: InstitutionRemoteDataSource(apiClient: apiClient, tokenProvider: token),
        slug: r.slug!,
      ),
    ));
    if (showCohorts != true) return;
    navigator.push(MaterialPageRoute<void>(
      builder: (_) => LanguagesAcademiesScreen(
        student: user,
        initialTrack: r.institutionType == 'academy' ? 'academy' : 'languages',
        initialInstitutionSlug: r.slug,
      ),
    ));
  }

  void open(SearchResult r) {
    if (r.kind == SearchKind.live && r.canJoin && r.sessionId != null && onJoinLive != null) {
      onJoinLive(r.sessionId!);
    } else if (r.slug != null) {
      openInstitution(r);
    } else if (r.teacherId != null) {
      openTeacher(r.teacherId!);
    }
  }

  return navigator.push(MaterialPageRoute<void>(
    builder: (_) => SearchScreen(api: SearchApi(apiClient: apiClient, tokenProvider: token), initialType: type, onOpen: open),
  ));
}
