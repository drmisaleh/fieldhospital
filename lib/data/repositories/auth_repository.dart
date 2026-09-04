import '../models/audit_event.dart';
import '../models/role_definition.dart';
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

  Future<UserProfile> register(String email, String password, String name, String role) {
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

  Future<List<AuditEvent>> getAuditEvents({
    String? entityType,
    String? entityId,
    int limit = 200,
  }) {
    return _authService.getAuditEvents(
      entityType: entityType,
      entityId: entityId,
      limit: limit,
    );
  }

  // Dynamic Role Management
  Future<List<RoleDefinition>> getRoles() {
    return _authService.getRoles();
  }

  Future<RoleDefinition> createRole(RoleDefinition role) {
    return _authService.createRole(role);
  }

  Future<RoleDefinition> updateRole(RoleDefinition role) {
    return _authService.updateRole(role);
  }

  Future<void> deleteRole(String roleId) {
    return _authService.deleteRole(roleId);
  }
}
