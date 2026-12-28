import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';
import '../../auth/domain/entities/user.dart';
import '../../courses/data/datasources/course_remote_datasource.dart';
import '../../courses/data/repositories/course_repository_impl.dart';
import '../../courses/presentation/controllers/course_controller.dart';
import '../../courses/presentation/screens/teacher_showcase_screen.dart';

/// Opens a teacher's page for [viewer]. [cohortId] is the cohort that led there, shown first.
Future<void> openTeacherPage(
  NavigatorState navigator, {
  required String teacherId,
  required User viewer,
  int? cohortId,
  bool? isOwner,
}) =>
    navigator.push(MaterialPageRoute<void>(
      builder: (_) => TeacherShowcaseScreen(
        teacherId: teacherId,
        viewer: viewer,
        firstCohortId: cohortId,
        isOwner: isOwner ?? viewer.isTeacher && viewer.teacherId == teacherId,
        controller: CourseController(
          courseRepository: CourseRepositoryImpl(
            remoteDataSource: CourseRemoteDataSourceImpl(apiClient: ApiClient()),
            authLocalDataSource: AuthLocalDataSourceImpl(),
          ),
        ),
      ),
    ));

/// A teacher's page asked for by the address (`/app/?teacher=TCH_…&cohort=7`, from the website). It waits for
/// the person to sign in, then opens above their dashboard once.
class TeacherLink {
  TeacherLink._();

  static const String queryParameter = 'teacher';
  static const String cohortParameter = 'cohort';
  static String? pending;
  static int? pendingCohort;

  static void read(Uri address) {
    final id = address.queryParameters[queryParameter]?.trim() ?? '';
    pending = RegExp(r'^[A-Za-z0-9_-]{2,40}$').hasMatch(id) ? id : null;
    pendingCohort = int.tryParse(address.queryParameters[cohortParameter] ?? '');
  }
}

/// Opens [TeacherLink.pending] above the dashboard.
class TeacherLinkLauncher extends StatefulWidget {
  final User user;
  final Widget child;

  const TeacherLinkLauncher({super.key, required this.user, required this.child});

  @override
  State<TeacherLinkLauncher> createState() => _TeacherLinkLauncherState();
}

class _TeacherLinkLauncherState extends State<TeacherLinkLauncher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final teacherId = TeacherLink.pending;
      if (teacherId == null || !mounted) return;
      TeacherLink.pending = null;
      openTeacherPage(Navigator.of(context), teacherId: teacherId, viewer: widget.user, cohortId: TeacherLink.pendingCohort);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
