
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 4-digit PIN lock with optional fingerprint.
/// The PIN is stored only as a salted hash on this phone.
class AppLock extends ChangeNotifier {
  AppLock._();

  static final AppLock I = AppLock._();

  bool enabled = false;
  bool biometric = false;
  int timeoutSeconds = 0; // 0 = lock every time the app is left
  bool locked = false;
  int failed = 0;
  DateTime? blockedUntil;

  String _hash = '';
  String _salt = '';
  DateTime? _pausedAt;

  bool busy = false;

  final LocalAuthentication _auth = LocalAuthentication();

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();

    enabled = p.getBool('lock_enabled') ?? false;
    biometric = p.getBool('lock_bio') ?? false;
    timeoutSeconds = p.getInt('lock_timeout') ?? 0;

    _hash = p.getString('lock_hash') ?? '';
    _salt = p.getString('lock_salt') ?? '';

    if (_hash.isEmpty) {
      enabled = false;
    }

    locked = enabled;
  }

  String _hashPin(String pin, String salt) {
    return sha256.convert(utf8.encode('$salt:$pin')).toString();
  }

  Future<void> setPin(String pin) async {
    final r = Random.secure();

    _salt = List.generate(
      16,
      (_) => r.nextInt(16).toRadixString(16),
    ).join();

    _hash = _hashPin(pin, _salt);
    enabled = true;

    final p = await SharedPreferences.getInstance();

    await p.setBool('lock_enabled', true);
    await p.setString('lock_hash', _hash);
    await p.setString('lock_salt', _salt);

    notifyListeners();
  }

  bool verify(String pin) {
    return _hash.isNotEmpty && _hashPin(pin, _salt) == _hash;
  }

  Future<void> disable() async {
    enabled = false;
    biometric = false;
    locked = false;

    _hash = '';
    _salt = '';

    final p = await SharedPreferences.getInstance();

    await p.setBool('lock_enabled', false);
    await p.setBool('lock_bio', false);
    await p.remove('lock_hash');
    await p.remove('lock_salt');

    notifyListeners();
  }

  Future<void> setBiometric(bool v) async {
    biometric = v;

    await (await SharedPreferences.getInstance())
        .setBool('lock_bio', v);

    notifyListeners();
  }

  Future<void> setTimeout(int seconds) async {
    timeoutSeconds = seconds;

    await (await SharedPreferences.getInstance())
        .setInt('lock_timeout', seconds);

    notifyListeners();
  }

  Future<bool> biometricAvailable() async {
    try {
      final can = await _auth.canCheckBiometrics;
      final list = await _auth.getAvailableBiometrics();

      return can && list.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometric(String reason) async {
    busy = true;

    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    } finally {
      busy = false;
    }
  }

  int get secondsBlocked {
    final b = blockedUntil;

    if (b == null) return 0;

    final s = b.difference(DateTime.now()).inSeconds + 1;

    return s > 0 ? s : 0;
  }

  /// Checks a PIN typed on the lock screen,
  /// with a short delay after 5 wrong tries.
  bool tryPin(String pin) {
    if (secondsBlocked > 0) return false;

    if (verify(pin)) {
      unlock();
      return true;
    }

    failed++;

    if (failed >= 5) {
      blockedUntil = DateTime.now().add(
        Duration(seconds: 30 * (failed - 4)),
      );
    }

    notifyListeners();

    return false;
  }

  void unlock() {
    locked = false;
    failed = 0;
    blockedUntil = null;

    notifyListeners();
  }

  void onPaused() {
    if (!enabled || busy) return;

    _pausedAt = DateTime.now();
  }

  void onResumed() {
    if (!enabled || busy) return;

    final p = _pausedAt;
    _pausedAt = null;

    if (p != null &&
        DateTime.now().difference(p).inSeconds >= timeoutSeconds) {
      locked = true;
      notifyListeners();
    }
  }
}
