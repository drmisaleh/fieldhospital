import '../models/user_profile.dart';
import '../services/auth_service.dart';

class AuthRepository {
  final AuthService _authService;

  AuthRepository(this._authService);

  Stream<UserProfile?> get onAuthStateChanged => _authService.onAuthStateChanged;

  UserProfile? get currentUser => _authService.currentUser;

  Future<UserProfile> login(String email, String password) {
    return _authService.login(email, password);
  }

  Future<UserProfile> register(String email, String password, String name, UserRole role) {
    return _authService.register(email, password, name, role);
  }

  Future<UserProfile> updateProfile({String? name, String? photoUrl}) {
    return _authService.updateProfile(name: name, photoUrl: photoUrl);
  }

  Future<List<UserProfile>> getAllUsers() {
    return _authService.getAllUsers();
  }

  Future<UserProfile> createUser(UserProfile user, String password) {
    return _authService.createUser(user, password);
  }

  Future<UserProfile> updateUser(UserProfile user) {
    return _authService.updateUser(user);
  }

  Future<void> toggleUserActiveStatus(String uid, bool isActive) {
    return _authService.toggleUserActiveStatus(uid, isActive);
  }

  Future<void> deleteUser(String uid) {
    return _authService.deleteUser(uid);
  }

  Future<void> logout() {
    return _authService.logout();
  }
}
