import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/l10n_service.dart';
import '../../core/config/environment.dart';
import '../../core/models/admin.dart';
import '../../core/models/app_user.dart';
import '../../core/models/company.dart';
import '../../core/services/app_mode_service.dart';
import '../../core/services/auth_session.dart';
import '../../core/services/secure_session_cache.dart';
import '../../core/services/service_locator.dart';
import '../admin/storefront_lock/storefront_access.dart';
import 'google_sign_in_errors.dart';

enum AuthStatus { unauthenticated, authenticating, authenticated, error }

class AuthState {
  final AuthStatus status;
  final AppUser? user;
  final String? error;

  /// True while the cubit is checking Firebase Auth + encrypted cache.
  final bool restoring;

  const AuthState({
    this.status = AuthStatus.unauthenticated,
    this.user,
    this.error,
    this.restoring = false,
  });

  AuthState copyWith({
    AuthStatus? status,
    AppUser? user,
    String? error,
    bool? restoring,
  }) => AuthState(
    status: status ?? this.status,
    user: user ?? this.user,
    error: error ?? this.error,
    restoring: restoring ?? this.restoring,
  );
}

/// Global authentication controller shared by all three roles.
class AuthCubit extends Cubit<AuthState> {
  AuthCubit() : super(const AuthState(restoring: true)) {
    // Restore a persisted Firebase session on startup, if any.
    _restoreSession();
    _listenToTokenChanges();
  }

  StreamSubscription<fb_auth.User?>? _tokenSub;

  @override
  Future<void> close() {
    _tokenSub?.cancel();
    return super.close();
  }

  void _listenToTokenChanges() {
    if (Firebase.apps.isEmpty) return;
    try {
      _tokenSub = fb_auth.FirebaseAuth.instance.idTokenChanges().listen((fbUser) {
        if (fbUser == null && state.status == AuthStatus.authenticated) {
          _handleSessionRevoked();
        }
      });
    } catch (_) {}
  }

  Future<void> _handleSessionRevoked() async {
    await _cache.clear();
    await AppModeService.instance.setMode(AppMode.shopper);
    AuthSession.clearSession();
    if (!isClosed) {
      emit(const AuthState(status: AuthStatus.unauthenticated, restoring: false));
    }
  }

  /// Creates a cubit that is already signed in as [user].
  ///
  /// Used by widget tests, previews and deep-link entry points that already
  /// know the actor — it skips the (async, platform dependent) session
  /// restore and publishes the user to [AuthSession] straight away.
  AuthCubit.seeded(AppUser user)
    : super(
        AuthState(
          status: AuthStatus.authenticated,
          user: user,
          restoring: false,
        ),
      ) {
    AuthSession.set(user, restoring: false);
  }

  /// Creates a cubit that is unauthenticated (guest).
  AuthCubit.unauthenticated()
    : super(
        const AuthState(
          status: AuthStatus.unauthenticated,
          user: null,
          restoring: false,
        ),
      ) {
    AuthSession.set(null, restoring: false);
  }

  final _repo = repo;
  final _cache = SecureSessionCache.instance;

  AppUser? get currentUser => state.user;
  bool get isLoggedIn => state.user != null;

  /// True while the initial session restore is in progress.
  bool get isRestoring => state.restoring;

  /// Registers the device's FCM token against the signed-in account.
  void _registerPush(AppUser user) {
    ServiceLocator.instance.notificationService?.init(userId: user.id);
    // Every way in (login, restore) also reads the user's own contact
    // details, which an admin / employee record may not carry.
    refreshProfile();
  }

  /// Attempt to restore the previous session:
  /// 1. Verify Firebase Auth currentUser and ID token claims FIRST (never trust
  ///    unverified local cache for protected Admin / Employee roles).
  /// 2. Resolve authoritative user profile & reconcile claims.
  /// 3. Use OS secure storage only as an offline fallback when Firebase Auth
  ///    confirms the same authenticated UID.
  Future<void> _restoreSession() async {
    try {
      if (Firebase.apps.isEmpty) {
        await AppModeService.instance.setMode(AppMode.shopper);
        AuthSession.set(null, restoring: false);
        emit(const AuthState(status: AuthStatus.unauthenticated, restoring: false));
        return;
      }

      var fbUser = fb_auth.FirebaseAuth.instance.currentUser;
      if (fbUser == null && kIsWeb) {
        try {
          fbUser = await fb_auth.FirebaseAuth.instance
              .authStateChanges()
              .first
              .timeout(const Duration(milliseconds: 600));
        } catch (_) {}
      }

      if (fbUser == null) {
        // No active Firebase Auth session -> purge any stale cache and deny protected access.
        await _cache.clear();
        await AppModeService.instance.setMode(AppMode.shopper);
        AuthSession.set(null, restoring: false);
        emit(const AuthState(status: AuthStatus.unauthenticated, restoring: false));
        return;
      }

      // Verify ID token & custom claims
      Map<String, dynamic> claims = const {};
      try {
        final tokenResult = await fbUser
            .getIdTokenResult(true)
            .timeout(const Duration(seconds: 3));
        claims = tokenResult.claims ?? const {};
      } catch (_) {
        try {
          final tokenResult = await fbUser.getIdTokenResult(false);
          claims = tokenResult.claims ?? const {};
        } catch (_) {}
      }

      final claimRole = (claims['role'] as String? ?? '').trim();
      final claimCompanyId = (claims['companyId'] as String? ?? '').trim();

      var user = await _repo.resolveCurrentUser();
      if (user == null) {
        // Offline fallback only if cached UID matches verified Firebase Auth UID
        final cached = await _cache.restore();
        if (cached != null && cached.id == fbUser.uid) {
          user = cached;
        }
      }

      if (user != null) {
        // Reconcile role/companyId with verified server custom claims when present
        if (claimRole == 'admin' || claimRole == 'employee') {
          if (claimCompanyId.isNotEmpty &&
              (user.role != claimRole || user.companyId != claimCompanyId)) {
            user = user.copyWith(role: claimRole, companyId: claimCompanyId);
          }
        }
        await _cache.save(user);
        AuthSession.set(user, restoring: false);
        emit(
          AuthState(
            status: AuthStatus.authenticated,
            user: user,
            restoring: false,
          ),
        );
        _registerPush(user);
        debugPrint('Session verified & restored (${user.role}).');
        return;
      }
    } catch (e) {
      debugPrint('_restoreSession error: $e');
    }

    // Fallthrough: no valid session found (never signed in, or it expired), so
    // a saved Admin / Employee side no longer applies.
    await _cache.clear();
    await AppModeService.instance.setMode(AppMode.shopper);
    AuthSession.set(null, restoring: false);
    emit(const AuthState(status: AuthStatus.unauthenticated, restoring: false));
  }

  /// Bumped by every local profile edit, so a read that was started before
  /// one never overwrites it.
  int _profileVersion = 0;

  /// Reads the signed-in user's own account document (`users/{uid}`) and fills
  /// in what the session is missing: the mobile number (and the name or email
  /// when empty). A number is never replaced with an empty one, and nothing
  /// is written: this only reads.
  ///
  /// Admin and employee sessions are built from their admin / employee
  /// record, which does not always hold the number kept on the user document.
  Future<void> refreshProfile() async {
    final start = currentUser;
    if (start == null) return;
    final version = _profileVersion;
    UserProfileFields? fields;
    try {
      fields = await _repo.userProfile(start.id);
    } catch (_) {
      return;
    }
    if (fields == null || isClosed) return;
    final now = currentUser;
    if (now == null || now.id != start.id || version != _profileVersion) return;

    final mobile = fields.mobileNumber.isNotEmpty
        ? fields.mobileNumber
        : now.mobileNumber;
    final name = now.name.trim().isEmpty && fields.name.isNotEmpty
        ? fields.name
        : now.name;
    final email = now.email.trim().isEmpty && fields.email.isNotEmpty
        ? fields.email
        : now.email;
    if (mobile == now.mobileNumber && name == now.name && email == now.email) {
      return;
    }
    final updated = now.copyWith(
      name: name,
      mobileNumber: mobile,
      email: email,
    );
    // Published first, then remembered: waiting on the cache between the two
    // would let a newer edit be overtaken by this older result.
    AuthSession.set(updated);
    emit(AuthState(status: AuthStatus.authenticated, user: updated));
    await _cache.save(currentUser ?? updated);
  }

  /// Bumped by every local address change, so a read that was started before
  /// one never overwrites it with older data.
  int _addressVersion = 0;

  /// Reads the signed-in user's addresses from their account and makes them
  /// the session's, the cache's and the screens' (the device's cached copy
  /// can be older than what was saved on another device or before a restart).
  /// Does nothing when they cannot be read, or when they are the same.
  Future<void> refreshAddresses() async {
    final start = currentUser;
    if (start == null) return;
    final version = _addressVersion;
    final fresh = await _repo.userAddresses(start.id);
    if (fresh == null || isClosed) return;
    final now = currentUser;
    if (now == null || now.id != start.id || version != _addressVersion) {
      return; // signed out / changed meanwhile: the newer state wins
    }
    final same =
        fresh.length == now.addresses.length &&
        [for (final a in fresh) a.toMap().toString()].join('|') ==
            [for (final a in now.addresses) a.toMap().toString()].join('|');
    if (same) return;

    final updated = now.copyWith(addresses: fresh);
    AuthSession.set(updated);
    final selected = AuthSession.activeAddress;
    if (selected != null &&
        selected.id.isNotEmpty &&
        !fresh.any((a) => a.id == selected.id) &&
        !selected.id.startsWith('pin_') &&
        selected.id != 'current_gps') {
      AuthSession.setActiveAddress(null);
    }
    emit(AuthState(status: AuthStatus.authenticated, user: updated));
    await _cache.save(currentUser ?? updated);
  }

  // ---- Admin (two-step) ----
  Future<bool> adminLogin({
    required String companyName,
    required String companyPassword,
    required String email,
    required String password,
  }) async {
    emit(const AuthState(status: AuthStatus.authenticating));
    try {
      final user = await _repo
          .adminLogin(
            companyName: companyName,
            companyPassword: companyPassword,
            email: email,
            password: password,
          )
          .timeout(const Duration(seconds: 15));
      if (user == null) {
        emit(
          AuthState(
            status: AuthStatus.error,
            error: L10n.current.invalidEmailPasswordOrCompanyCredentials,
          ),
        );
        return false;
      }
      AuthSession.set(user);
      emit(AuthState(status: AuthStatus.authenticated, user: user));
      unawaited(_cache.save(user));
      _registerPush(user);
      return true;
    } on fb_auth.FirebaseAuthException catch (e) {
      String msg = L10n.current.authenticationFailed;
      if (e.code == 'invalid-credential' ||
          e.code == 'wrong-password' ||
          e.code == 'user-not-found') {
        msg = L10n.current.invalidAdminEmailOrPassword;
      } else if (e.code == 'user-disabled') {
        msg = L10n.current.thisAdminAccountHasBeenDisabled;
      } else if (e.code == 'too-many-requests') {
        msg = L10n.current.tooManyAttemptsPleaseWaitAMomentAndTryAgain;
      } else if (e.message != null && e.message!.isNotEmpty) {
        msg = e.message!;
      }
      emit(AuthState(status: AuthStatus.error, error: msg));
      return false;
    } on TimeoutException {
      emit(
        const AuthState(
          status: AuthStatus.error,
          error: 'Login timed out. Please check your connection and try again.',
        ),
      );
      return false;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      emit(AuthState(status: AuthStatus.error, error: msg));
      return false;
    }
  }

  // ---- Employee ----
  Future<bool> employeeLogin({
    required String companyName,
    required String email,
    required String password,
  }) async {
    emit(const AuthState(status: AuthStatus.authenticating));
    try {
      final user = await _repo
          .employeeLogin(
            companyName: companyName,
            email: email,
            password: password,
          )
          .timeout(const Duration(seconds: 15));
      if (user == null) {
        emit(
          AuthState(
            status: AuthStatus.error,
            error: L10n.current.invalidEmployeeEmailPasswordOrCompanyName,
          ),
        );
        return false;
      }
      AuthSession.set(user);
      emit(AuthState(status: AuthStatus.authenticated, user: user));
      unawaited(_cache.save(user));
      _registerPush(user);
      return true;
    } on fb_auth.FirebaseAuthException catch (e) {
      String msg = L10n.current.authenticationFailed;
      if (e.code == 'invalid-credential' ||
          e.code == 'wrong-password' ||
          e.code == 'user-not-found') {
        msg = L10n.current.invalidEmployeeEmailOrPassword;
      } else if (e.code == 'user-disabled') {
        msg = L10n.current.thisEmployeeAccountHasBeenDisabled;
      } else if (e.code == 'too-many-requests') {
        msg = L10n.current.tooManyAttemptsPleaseWaitAMomentAndTryAgain;
      } else if (e.message != null && e.message!.isNotEmpty) {
        msg = e.message!;
      }
      emit(AuthState(status: AuthStatus.error, error: msg));
      return false;
    } on TimeoutException {
      emit(
        const AuthState(
          status: AuthStatus.error,
          error: 'Login timed out. Please check your connection and try again.',
        ),
      );
      return false;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      emit(AuthState(status: AuthStatus.error, error: msg));
      return false;
    }
  }

  // ---- User OTP flow ----
  Future<bool> userExists(String mobile) => _repo.userExists(mobile);

  Future<bool> sendOtp(String mobile) async {
    try {
      await _repo.sendOtp(mobile);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> verifyOtp(String mobile, String otp) async {
    emit(const AuthState(status: AuthStatus.authenticating));
    try {
      final user = await _repo.verifyOtp(mobile, otp);
      if (user == null) {
        emit(const AuthState(status: AuthStatus.error, error: 'invalid_otp'));
        return false;
      }
      AuthSession.set(user);
      emit(AuthState(status: AuthStatus.authenticated, user: user));
      unawaited(_cache.save(user));
      _registerPush(user);
      return true;
    } catch (_) {
      emit(const AuthState(status: AuthStatus.error, error: 'invalid_otp'));
      return false;
    }
  }

  Future<void> createUserAccount(
    String name,
    String mobile, {
    String email = '',
    String authProvider = '',
    String googleId = '',
    List<AddressEntry> addresses = const [],
  }) => _repo.createUserAccount(
    name,
    mobile,
    email: email,
    authProvider: authProvider,
    googleId: googleId,
    addresses: addresses,
  );

  /// Updates the currently authenticated user's mobile number in repository,
  /// session, and cache.
  Future<bool> updateUserMobile(String mobileNumber) async {
    final current = currentUser;
    if (current == null) return false;
    try {
      await _repo.updateUserMobile(current.id, mobileNumber);
      final updatedUser = current.copyWith(mobileNumber: mobileNumber);
      AuthSession.set(updatedUser);
      await _cache.save(updatedUser);
      emit(AuthState(status: AuthStatus.authenticated, user: updatedUser));
      return true;
    } catch (e) {
      debugPrint('[AuthCubit] updateUserMobile error: $e');
      return false;
    }
  }

  /// Saves the signed-in user's profile on their account, then makes the
  /// session, the cache and every screen show it, with no sign-out needed.
  /// Only the fields given are changed (a null one stays as it is); the email
  /// cannot be changed here, and addresses and the rest of the account are
  /// not touched. Returns false when it could not be saved.
  Future<bool> updateProfile({String? name, String? mobileNumber}) async {
    final current = currentUser;
    if (current == null) return false;
    try {
      await _repo.updateUserProfile(
        current.id,
        name: name,
        mobileNumber: mobileNumber,
      );
      // Built on the latest user (addresses may have changed meanwhile).
      final base = currentUser ?? current;
      _profileVersion++;
      final updated = base.copyWith(name: name, mobileNumber: mobileNumber);
      AuthSession.set(updated);
      await _cache.save(updated);
      emit(AuthState(status: AuthStatus.authenticated, user: updated));
      return true;
    } catch (e) {
      debugPrint('[AuthCubit] updateProfile error: $e');
      return false;
    }
  }

  /// True when the last [saveUserAddress] was refused because the account
  /// already holds the most addresses it may (so the screen can say so).
  bool lastSaveHitLimit = false;

  /// Saves a structured address for the currently authenticated user (or guest active location).
  Future<bool> saveUserAddress(AddressEntry address) async {
    lastSaveHitLimit = false;
    final current = currentUser;
    if (current == null) {
      AuthSession.setActiveAddress(address);
      return true;
    }
    try {
      final id = address.id.isEmpty
          ? 'addr_${DateTime.now().millisecondsSinceEpoch}'
          : address.id;
      final entry = address.copyWith(id: id);

      // Hard cap: a user keeps at most 3 saved addresses.
      final alreadyExists = current.addresses.any((a) => a.id == id);
      if (!alreadyExists &&
          current.addresses.length >= AddressEntry.maxAddresses) {
        debugPrint('[AuthCubit] saveUserAddress: address limit reached');
        lastSaveHitLimit = true;
        return false;
      }

      await _repo.saveUserAddress(current.id, entry);
      final updatedList = List<AddressEntry>.from(current.addresses);
      if (entry.isDefault || updatedList.isEmpty) {
        for (var i = 0; i < updatedList.length; i++) {
          updatedList[i] = updatedList[i].copyWith(isDefault: false);
        }
      }

      final existingIndex = updatedList.indexWhere((a) => a.id == id);
      if (existingIndex >= 0) {
        updatedList[existingIndex] = entry;
      } else {
        updatedList.add(entry);
      }

      final updatedUser = current.copyWith(addresses: updatedList);
      _addressVersion++;
      AuthSession.set(updatedUser);
      if (entry.isDefault) {
        AuthSession.setActiveAddress(entry);
      }
      await _cache.save(updatedUser);
      emit(AuthState(status: AuthStatus.authenticated, user: updatedUser));
      return true;
    } on AddressLimitException {
      // The account already holds the most it may (another device added some):
      // show what it really holds.
      lastSaveHitLimit = true;
      await refreshAddresses();
      return false;
    } catch (e) {
      debugPrint('[AuthCubit] saveUserAddress error: $e');
      return false;
    }
  }

  /// Deletes a saved address for the current user.
  Future<bool> deleteUserAddress(String addressId) async {
    final current = currentUser;
    if (current == null) return false;
    try {
      await _repo.deleteUserAddress(current.id, addressId);
      final updatedList = List<AddressEntry>.from(current.addresses);
      updatedList.removeWhere((a) => a.id == addressId);
      if (updatedList.isNotEmpty && !updatedList.any((a) => a.isDefault)) {
        updatedList[0] = updatedList[0].copyWith(isDefault: true);
      }
      final updatedUser = current.copyWith(addresses: updatedList);
      _addressVersion++;
      AuthSession.set(updatedUser);
      if (AuthSession.activeAddress?.id == addressId) {
        AuthSession.setActiveAddress(
          updatedList.isNotEmpty ? updatedList.first : null,
        );
      }
      await _cache.save(updatedUser);
      emit(AuthState(status: AuthStatus.authenticated, user: updatedUser));
      return true;
    } catch (e) {
      debugPrint('[AuthCubit] deleteUserAddress error: $e');
      return false;
    }
  }

  /// Sets an address as the default / active delivery address.
  Future<bool> setDefaultAddress(String addressId) async {
    final current = currentUser;
    if (current == null) return false;
    try {
      await _repo.setDefaultAddress(current.id, addressId);
      final updatedList = List<AddressEntry>.from(current.addresses);
      AddressEntry? defaultAddr;
      for (var i = 0; i < updatedList.length; i++) {
        final isDef = updatedList[i].id == addressId;
        updatedList[i] = updatedList[i].copyWith(isDefault: isDef);
        if (isDef) defaultAddr = updatedList[i];
      }
      final updatedUser = current.copyWith(addresses: updatedList);
      _addressVersion++;
      AuthSession.set(updatedUser);
      if (defaultAddr != null) {
        AuthSession.setActiveAddress(defaultAddr);
      }
      await _cache.save(updatedUser);
      emit(AuthState(status: AuthStatus.authenticated, user: updatedUser));
      return true;
    } catch (e) {
      debugPrint('[AuthCubit] setDefaultAddress error: $e');
      return false;
    }
  }

  /// Selects the active delivery address for the current session.
  void selectActiveAddress(AddressEntry address) {
    AuthSession.setActiveAddress(address);
    if (currentUser != null && address.id.isNotEmpty) {
      setDefaultAddress(address.id);
    }
  }

  /// Sign-in using Google directly without blocking prompts.
  /// Once authenticated, resolves or creates the shopper record and sets session.
  /// google_sign_in v7 must be initialised exactly once per process.
  static Future<void>? _googleSignInReady;

  Future<bool> signInWithGoogle([BuildContext? context]) async {
    emit(const AuthState(status: AuthStatus.authenticating));
    try {
      fb_auth.UserCredential cred;
      if (kIsWeb) {
        final provider = fb_auth.GoogleAuthProvider();
        cred = await fb_auth.FirebaseAuth.instance.signInWithPopup(provider);
      } else {
        // Mobile/Desktop flow using google_sign_in (v7: a singleton that must
        // be initialised once, then `authenticate()`; the Firebase credential
        // needs only the ID token).
        final gsi = GoogleSignIn.instance;
        final androidServerClientId =
            defaultTargetPlatform == TargetPlatform.android
            ? EnvironmentConfig.googleServerClientId
            : null;
        try {
          await (_googleSignInReady ??= gsi.initialize(
            serverClientId: androidServerClientId,
          ));
        } catch (_) {
          _googleSignInReady = null;
          rethrow;
        }
        final GoogleSignInAccount account;
        try {
          account = await gsi.authenticate();
        } on GoogleSignInException catch (e) {
          if (e.code == GoogleSignInExceptionCode.canceled) {
            emit(const AuthState(status: AuthStatus.unauthenticated));
            return false;
          }
          rethrow;
        }
        final credential = fb_auth.GoogleAuthProvider.credential(
          idToken: account.authentication.idToken,
        );
        cred = await fb_auth.FirebaseAuth.instance.signInWithCredential(
          credential,
        );
      }

      final fbUser = fb_auth.FirebaseAuth.instance.currentUser ?? cred.user;
      if (fbUser == null) {
        emit(const AuthState(status: AuthStatus.unauthenticated));
        return false;
      }

      var appUser = await _repo.resolveCurrentUser();
      if (appUser == null) {
        final name = fbUser.displayName?.isNotEmpty == true
            ? fbUser.displayName!
            : L10n.current.shopper;
        final mobile = fbUser.phoneNumber ?? '';
        final email = fbUser.email ?? '';
        await _repo.createUserAccount(
          name,
          mobile,
          email: email,
          authProvider: 'google',
          googleId: fbUser.uid,
        );
        appUser = await _repo.resolveCurrentUser();
      }

      if (appUser != null) {
        AuthSession.set(appUser);
        await _cache.save(appUser);
        emit(AuthState(status: AuthStatus.authenticated, user: appUser));
        _registerPush(appUser);
        return true;
      }

      emit(const AuthState(status: AuthStatus.unauthenticated));
      return false;
    } catch (e) {
      debugPrint('[AuthCubit] signInWithGoogle failed: $e');
      final msg = describeGoogleSignInError(e);
      emit(AuthState(status: AuthStatus.error, error: msg));
      return false;
    }
  }

  // ---- Company + accounts ----
  Future<Company> createCompany(Company company) =>
      _repo.createCompany(company);

  Future<Admin> createAdminAccount(
    Admin admin, {
    required String password,
  }) async {
    final created = await _repo.createAdminAccount(admin, password: password);
    final user = AppUser(
      id: created.id,
      companyId: created.companyId,
      name: created.name,
      email: created.email,
      role: 'admin',
    );
    AuthSession.set(user);
    await _cache.save(user);
    emit(AuthState(status: AuthStatus.authenticated, user: user));
    _registerPush(user);
    // Cloud Function `setCustomClaims` may take a short time to run after the
    // `admins/{uid}` doc is created. Refresh the ID token a few times to pick
    // up the new `role` and `companyId` claims so the client can enter admin
    // areas immediately without a manual sign-out/sign-in.
    try {
      final fbUser = fb_auth.FirebaseAuth.instance.currentUser;
      if (fbUser != null) {
        for (var i = 0; i < 6; i++) {
          try {
            final idr = await fbUser.getIdTokenResult(true);
            final claims = idr.claims ?? {};
            if (claims['role'] == 'admin') break;
          } catch (_) {}
          await Future.delayed(const Duration(milliseconds: 800));
        }
      }
    } catch (_) {}

    return created;
  }

  void setAuthenticatedUser(AppUser user) {
    AuthSession.set(user);
    _cache.save(user);
    emit(AuthState(status: AuthStatus.authenticated, user: user));
    _registerPush(user);
  }

  Future<void> signOut() async {
    // Logging out never needs a manual lock: lock the storefront sections first.
    StorefrontAccess.lock();
    try {
      await _repo.signOut();
    } catch (e) {
      debugPrint('signOut repo error: $e');
    }
    await _cache.clear();
    AuthSession.setActiveAddress(null);
    // Signed out: the next start is the Shopper app, not a role without a login.
    await AppModeService.instance.setMode(AppMode.shopper);
    AuthSession.set(null, restoring: false);
    emit(const AuthState(status: AuthStatus.unauthenticated, restoring: false));
  }
}
