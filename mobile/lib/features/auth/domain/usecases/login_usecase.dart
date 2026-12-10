import '../entities/user.dart';
import '../repositories/auth_repository.dart';

class LoginUseCase {
  final AuthRepository repository;

  LoginUseCase(this.repository);

  Future<User> call({
    required String email,
    required String password,
    String? twoFactorCode,
  }) async {
    return await repository.login(email: email, password: password, twoFactorCode: twoFactorCode);
  }
}
