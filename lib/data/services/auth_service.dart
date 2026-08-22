import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as fba;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:get/get.dart';
import '../models/user_profile.dart';

abstract class AuthService {
  Stream<UserProfile?> get onAuthStateChanged;
  UserProfile? get currentUser;
  Future<UserProfile> login(String email, String password);
  Future<UserProfile> register(String email, String password, String name, UserRole role);
  Future<UserProfile> updateProfile({String? name, String? photoUrl});
  Future<List<UserProfile>> getAllUsers();
  Future<UserProfile> createUser(UserProfile user, String password);
  Future<UserProfile> updateUser(UserProfile user);
  Future<void> toggleUserActiveStatus(String uid, bool isActive);
  Future<void> deleteUser(String uid);
  Future<void> logout();
}

class FirebaseAuthService implements AuthService {
  final fba.FirebaseAuth _auth = fba.FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  
  final _currentUser = Rxn<UserProfile>();

  FirebaseAuthService() {
    _auth.authStateChanges().listen((fba.User? firebaseUser) async {
      if (firebaseUser == null) {
        _currentUser.value = null;
      } else {
        try {
          final doc = await _db.collection('users').doc(firebaseUser.uid).get();
          final data = doc.data();
          if (doc.exists && data != null) {
            final map = Map<String, dynamic>.from(data);
            if (!map.containsKey('uid') || map['uid'] == null || map['uid'].toString().isEmpty) {
              map['uid'] = firebaseUser.uid;
            }
            _currentUser.value = UserProfile.fromMap(map);
          } else {
            // Fallback profile if Firestore is desynced
            _currentUser.value = UserProfile(
              uid: firebaseUser.uid,
              name: firebaseUser.displayName ?? 'Medical Staff',
              email: firebaseUser.email ?? '',
              role: UserRole.nurse,
              photoUrl: firebaseUser.photoURL,
            );
          }
        } catch (e) {
          debugPrint("Error loading user profile: $e");
          _currentUser.value = UserProfile(
            uid: firebaseUser.uid,
            name: firebaseUser.displayName ?? 'Medical Staff',
            email: firebaseUser.email ?? '',
            role: UserRole.nurse,
            photoUrl: firebaseUser.photoURL,
          );
        }
      }
    });
  }

  @override
  Stream<UserProfile?> get onAuthStateChanged => _currentUser.stream;

  @override
  UserProfile? get currentUser => _currentUser.value;

  @override
  Future<UserProfile> login(String email, String password) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    
    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      throw Exception('Authentication failed: User account not found.');
    }

    final uid = firebaseUser.uid;
    final doc = await _db.collection('users').doc(uid).get();
    final data = doc.data();
    
    if (doc.exists && data != null) {
      final map = Map<String, dynamic>.from(data);
      if (!map.containsKey('uid') || map['uid'] == null || map['uid'].toString().isEmpty) {
        map['uid'] = uid;
      }
      final profile = UserProfile.fromMap(map);
      _currentUser.value = profile;
      return profile;
    } else {
      final fallbackProfile = UserProfile(
        uid: uid,
        name: firebaseUser.displayName ?? (email.contains('@') ? email.split('@').first : 'Staff Member'),
        email: email,
        role: UserRole.nurse,
        photoUrl: firebaseUser.photoURL,
      );
      await _db.collection('users').doc(uid).set(fallbackProfile.toMap(), SetOptions(merge: true));
      _currentUser.value = fallbackProfile;
      return fallbackProfile;
    }
  }

  @override
  Future<UserProfile> register(String email, String password, String name, UserRole role) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    
    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      throw Exception('Registration failed: User account not created.');
    }

    final uid = firebaseUser.uid;
    if (name.isNotEmpty) {
      await firebaseUser.updateDisplayName(name);
    }
    
    final profile = UserProfile(
      uid: uid,
      name: name,
      email: email,
      role: role,
    );
    
    await _db.collection('users').doc(uid).set(profile.toMap());
    _currentUser.value = profile;
    return profile;
  }

  @override
  Future<UserProfile> updateProfile({String? name, String? photoUrl}) async {
    final user = _auth.currentUser;
    if (user != null && name != null && name.isNotEmpty) {
      await user.updateDisplayName(name);
    }
    if (user != null && photoUrl != null) {
      await user.updatePhotoURL(photoUrl);
    }
    final current = _currentUser.value;
    if (current != null) {
      final updated = current.copyWith(
        name: (name != null && name.isNotEmpty) ? name : current.name,
        photoUrl: photoUrl ?? current.photoUrl,
      );
      await _db.collection('users').doc(current.uid).set(updated.toMap(), SetOptions(merge: true));
      _currentUser.value = updated;
      return updated;
    }
    throw Exception('No active user logged in');
  }

  @override
  Future<List<UserProfile>> getAllUsers() async {
    final snapshot = await _db.collection('users').get();
    return snapshot.docs.map((doc) {
      final data = doc.data();
      final map = Map<String, dynamic>.from(data);
      if (!map.containsKey('uid') || map['uid'] == null || map['uid'].toString().isEmpty) {
        map['uid'] = doc.id;
      }
      return UserProfile.fromMap(map);
    }).toList();
  }

  @override
  Future<UserProfile> createUser(UserProfile user, String password) async {
    try {
      final callable = FirebaseFunctions.instance.httpsCallable('createUserAccount');
      final result = await callable.call({
        'email': user.email,
        'password': password,
        'name': user.name,
        'role': user.role.name,
        'isActive': user.isActive,
      });

      if (result.data != null) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(result.data as Map);
        if (data['success'] == true && data['user'] != null) {
          final profileMap = Map<String, dynamic>.from(data['user'] as Map);
          return UserProfile.fromMap(profileMap);
        }
      }
    } catch (e) {
      debugPrint("Cloud function createUserAccount failed/unavailable, falling back to direct creation: $e");
    }

    final uid = 'user_${DateTime.now().millisecondsSinceEpoch}';
    final newUser = user.copyWith(uid: uid, createdAt: DateTime.now());
    await _db.collection('users').doc(uid).set(newUser.toMap());
    return newUser;
  }

  @override
  Future<UserProfile> updateUser(UserProfile user) async {
    await _db.collection('users').doc(user.uid).set(user.toMap(), SetOptions(merge: true));
    if (_currentUser.value?.uid == user.uid) {
      _currentUser.value = user;
    }
    return user;
  }

  @override
  Future<void> toggleUserActiveStatus(String uid, bool isActive) async {
    await _db.collection('users').doc(uid).update({'isActive': isActive});
    if (_currentUser.value?.uid == uid) {
      _currentUser.value = _currentUser.value!.copyWith(isActive: isActive);
    }
  }

  @override
  Future<void> deleteUser(String uid) async {
    await _db.collection('users').doc(uid).delete();
  }

  @override
  Future<void> logout() async {
    await _auth.signOut();
    _currentUser.value = null;
  }
}

class MockAuthService implements AuthService {
  final _currentUser = Rxn<UserProfile>();
  final _authController = StreamController<UserProfile?>.broadcast();

  // Prepopulated staff roles for testing
  static final List<UserProfile> mockStaff = [
    UserProfile(uid: 'admin1', name: 'Dr. Sarah Carter (Admin)', email: 'admin@icrc-hospital.org', role: UserRole.admin, isActive: true),
    UserProfile(uid: 'doctor1', name: 'Dr. James Smith', email: 'doctor@icrc-hospital.org', role: UserRole.doctor, isActive: true),
    UserProfile(uid: 'doctor2', name: 'Dr. Emily Watson', email: 'surgeon@icrc-hospital.org', role: UserRole.doctor, isActive: true),
    UserProfile(uid: 'nurse1', name: 'Nurse Clara Barton', email: 'nurse@icrc-hospital.org', role: UserRole.nurse, isActive: true),
    UserProfile(uid: 'tech1', name: 'Alex Rivera (X-Ray)', email: 'xray@icrc-hospital.org', role: UserRole.xrayTech, isActive: true),
    UserProfile(uid: 'tech2', name: 'Dana Vance (Lab)', email: 'lab@icrc-hospital.org', role: UserRole.labTech, isActive: false),
  ];

  MockAuthService() {
    // Default logged in user is Admin to allow user management
    _currentUser.value = mockStaff[0];
    _authController.add(_currentUser.value);
  }

  @override
  Stream<UserProfile?> get onAuthStateChanged => _authController.stream;

  @override
  UserProfile? get currentUser => _currentUser.value;

  @override
  Future<UserProfile> login(String email, String password) async {
    await Future.delayed(const Duration(milliseconds: 600)); // Simulate delay
    
    final found = mockStaff.firstWhere(
      (u) => u.email.toLowerCase() == email.toLowerCase().trim(),
      orElse: () => throw Exception('User not found. Use a valid mock email (doctor@icrc-hospital.org, nurse@icrc-hospital.org, etc.)'),
    );

    _currentUser.value = found;
    _authController.add(found);
    return found;
  }

  @override
  Future<UserProfile> register(String email, String password, String name, UserRole role) async {
    await Future.delayed(const Duration(milliseconds: 800));
    
    final newUser = UserProfile(
      uid: 'user_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      email: email,
      role: role,
      isActive: true,
      createdAt: DateTime.now(),
    );
    
    mockStaff.add(newUser);
    _currentUser.value = newUser;
    _authController.add(newUser);
    return newUser;
  }

  @override
  Future<UserProfile> updateProfile({String? name, String? photoUrl}) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final current = _currentUser.value;
    if (current != null) {
      final updated = current.copyWith(
        name: (name != null && name.isNotEmpty) ? name : current.name,
        photoUrl: photoUrl ?? current.photoUrl,
      );
      _currentUser.value = updated;
      _authController.add(updated);

      // Update in mockStaff array too
      final idx = mockStaff.indexWhere((u) => u.uid == updated.uid);
      if (idx != -1) {
        mockStaff[idx] = updated;
      }
      return updated;
    }
    throw Exception('No active user logged in');
  }

  @override
  Future<List<UserProfile>> getAllUsers() async {
    await Future.delayed(const Duration(milliseconds: 200));
    return List<UserProfile>.from(mockStaff);
  }

  @override
  Future<UserProfile> createUser(UserProfile user, String password) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final uid = 'user_${DateTime.now().millisecondsSinceEpoch}';
    final newUser = user.copyWith(uid: uid, createdAt: DateTime.now());
    mockStaff.add(newUser);
    return newUser;
  }

  @override
  Future<UserProfile> updateUser(UserProfile user) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = mockStaff.indexWhere((u) => u.uid == user.uid);
    if (idx != -1) {
      mockStaff[idx] = user;
    } else {
      mockStaff.add(user);
    }
    if (_currentUser.value?.uid == user.uid) {
      _currentUser.value = user;
      _authController.add(user);
    }
    return user;
  }

  @override
  Future<void> toggleUserActiveStatus(String uid, bool isActive) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = mockStaff.indexWhere((u) => u.uid == uid);
    if (idx != -1) {
      final updated = mockStaff[idx].copyWith(isActive: isActive);
      mockStaff[idx] = updated;
      if (_currentUser.value?.uid == uid) {
        _currentUser.value = updated;
        _authController.add(updated);
      }
    }
  }

  @override
  Future<void> deleteUser(String uid) async {
    await Future.delayed(const Duration(milliseconds: 200));
    mockStaff.removeWhere((u) => u.uid == uid);
  }

  @override
  Future<void> logout() async {
    await Future.delayed(const Duration(milliseconds: 300));
    _currentUser.value = null;
    _authController.add(null);
  }

  void switchRole(UserRole role) {
    final staffWithRole = mockStaff.firstWhere((element) => element.role == role);
    _currentUser.value = staffWithRole;
    _authController.add(staffWithRole);
  }
}
