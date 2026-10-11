import 'dart:math';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings that belong to this device rather than to whoever is using it.
///
/// Whether a tablet is shared, and how quickly it locks, depends on where it
/// lives (the ER round tablet, the pharmacy counter), not on who is holding
/// it, so these are stored on the device and not in the database. See
/// `docs/shared-device-auth-design.md` §6.5.
class DeviceSettings extends GetxService {
  static const _kDeviceId = 'shared_device.device_id';
  static const _kShared = 'shared_device.enabled';
  static const _kSoftLock = 'shared_device.soft_lock_minutes';
  static const _kHardSignOut = 'shared_device.hard_sign_out_minutes';
  static const _kFrontCamera = 'shared_device.front_camera';
  static const _kDraftSideWidth = 'draft_panel.side_width';
  static const _kDraftFrame = 'draft_panel.frame';
  static const _kDraftDock = 'draft_panel.dock';
  static const _kDraftLastShown = 'draft_panel.last_shown';
  static const _kDraftSize = 'draft_panel.size';
  static const _kNotesDraftPaneWidth = 'notes_tab.draft_pane_width';
  static const _kSidebarCollapsed = 'dashboard.sidebar_collapsed';
  static const _kSpellCheck = 'composer.spellcheck';
  static const _kWordCompletion = 'composer.word_completion';
  static const _kOrdersCompact = 'orders_tab.compact_list';
  static const _kFacilityName = 'facility.name';

  /// Width of the note composer's side column when none has been saved.
  static const double defaultDraftSideWidth = 460;

  static const int defaultSoftLockMinutes = 3;
  static const int defaultHardSignOutMinutes = 30;

  /// 0 means never lock. Every soft-lock choice is below every hard sign-out
  /// choice, so the lock always comes first.
  static const List<int> softLockChoices = [0, 1, 2, 3, 5, 10];
  static const List<int> hardSignOutChoices = [15, 30, 60, 120, 240];

  /// Names this device in the audit trail, e.g. `device-7f3a2c`.
  final RxString deviceId = ''.obs;

  /// Idle lock and hard sign-out run only on a device marked as shared. On a
  /// personal workstation, locking someone out after three minutes would be
  /// an obstacle, not a safeguard.
  final RxBool sharedDeviceMode = false.obs;

  final RxInt softLockMinutes = defaultSoftLockMinutes.obs;
  final RxInt hardSignOutMinutes = defaultHardSignOutMinutes.obs;

  /// Handheld tablets read a badge more easily with the screen-side camera.
  final RxBool useFrontCamera = false.obs;

  /// How wide the note composer's side column was last left. A device
  /// setting, not a user one: it is about this screen's size.
  final RxDouble draftSideWidth = defaultDraftSideWidth.obs;

  /// Where the note composer's floating panel was last left, in the
  /// encounter view's coordinates. Null until it has been dragged or
  /// resized. Fitted to the screen on use, so a smaller window is fine.
  final Rxn<Rect> draftFrame = Rxn<Rect>();

  /// Where the note composer was last put — the `DraftDock` name: docked in
  /// the Notes tab, floating, beside the chart, or hidden — and where it was
  /// last visible, floating or beside the chart. Null until a choice is
  /// made. Kept as names so this service need not know the UI's enum.
  final RxnString draftDock = RxnString();
  final RxnString draftLastShown = RxnString();

  /// How much of the view the floating composer took — the `DraftPanelSize`
  /// name: normal, maximized, or minimized to a pill.
  final RxnString draftSize = RxnString();

  /// Width of the Notes tab's right pane — the reader, or the docked draft —
  /// as last dragged. Null until it has been, which keeps today's proportional
  /// split.
  final RxnDouble notesDraftPaneWidth = RxnDouble();

  /// Whether the workspace sidebar was collapsed when last left. Null until
  /// it has been toggled on this device, which keeps the default.
  final RxnBool sidebarCollapsed = RxnBool();

  /// Whether the note composer underlines misspelled words. On by default;
  /// a device setting, because whoever turns it off is usually the one at
  /// the keyboard all shift.
  final RxBool spellCheck = true.obs;

  /// Whether the note composer offers clinical words to finish the one
  /// being typed. On by default, for the same reason.
  final RxBool wordCompletion = true.obs;

  /// Whether the Orders & Plan tab lists its orders as compact rows. Off by
  /// default; a device setting, as the sidebar's is: it is about how much
  /// this screen holds.
  final RxBool ordersCompact = false.obs;

  /// The facility's name as last read from the database, so the login
  /// screen names the place before anyone signs in. Null until a user has.
  final RxnString facilityName = RxnString();

  final RxBool loaded = false.obs;

  SharedPreferences? _prefs;

  static String generateDeviceId([Random? random]) {
    final r = random ?? Random.secure();
    final hex = List.generate(6, (_) => r.nextInt(16).toRadixString(16)).join();
    return 'device-$hex';
  }

  Future<DeviceSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      var id = prefs.getString(_kDeviceId);
      if (id == null || id.isEmpty) {
        id = generateDeviceId();
        await prefs.setString(_kDeviceId, id);
      }
      deviceId.value = id;
      sharedDeviceMode.value = prefs.getBool(_kShared) ?? false;
      softLockMinutes.value =
          prefs.getInt(_kSoftLock) ?? defaultSoftLockMinutes;
      hardSignOutMinutes.value =
          prefs.getInt(_kHardSignOut) ?? defaultHardSignOutMinutes;
      useFrontCamera.value = prefs.getBool(_kFrontCamera) ?? false;
      draftSideWidth.value =
          prefs.getDouble(_kDraftSideWidth) ?? defaultDraftSideWidth;
      draftFrame.value = decodeRect(prefs.getString(_kDraftFrame));
      draftDock.value = prefs.getString(_kDraftDock);
      draftLastShown.value = prefs.getString(_kDraftLastShown);
      draftSize.value = prefs.getString(_kDraftSize);
      notesDraftPaneWidth.value = prefs.getDouble(_kNotesDraftPaneWidth);
      sidebarCollapsed.value = prefs.getBool(_kSidebarCollapsed);
      spellCheck.value = prefs.getBool(_kSpellCheck) ?? true;
      wordCompletion.value = prefs.getBool(_kWordCompletion) ?? true;
      ordersCompact.value = prefs.getBool(_kOrdersCompact) ?? false;
      facilityName.value = prefs.getString(_kFacilityName);
    } catch (e) {
      // Storage unavailable (private browsing, a test without mock prefs):
      // run with defaults rather than fail to start.
      debugPrint('Device settings unavailable, using defaults: $e');
    } finally {
      if (deviceId.value.isEmpty) deviceId.value = generateDeviceId();
      loaded.value = true;
    }
    return this;
  }

  Future<void> setSharedDeviceMode(bool value) async {
    sharedDeviceMode.value = value;
    await _prefs?.setBool(_kShared, value);
  }

  Future<void> setSoftLockMinutes(int minutes) async {
    softLockMinutes.value = minutes;
    await _prefs?.setInt(_kSoftLock, minutes);
  }

  Future<void> setHardSignOutMinutes(int minutes) async {
    hardSignOutMinutes.value = minutes;
    await _prefs?.setInt(_kHardSignOut, minutes);
  }

  Future<void> setUseFrontCamera(bool value) async {
    useFrontCamera.value = value;
    await _prefs?.setBool(_kFrontCamera, value);
  }

  Future<void> setDraftSideWidth(double value) async {
    draftSideWidth.value = value;
    await _prefs?.setDouble(_kDraftSideWidth, value);
  }

  Future<void> setDraftFrame(Rect? value) async {
    draftFrame.value = value;
    if (value == null) {
      await _prefs?.remove(_kDraftFrame);
    } else {
      await _prefs?.setString(_kDraftFrame, encodeRect(value));
    }
  }

  Future<void> setDraftDock({
    required String dock,
    required String lastShown,
  }) async {
    draftDock.value = dock;
    draftLastShown.value = lastShown;
    await _prefs?.setString(_kDraftDock, dock);
    await _prefs?.setString(_kDraftLastShown, lastShown);
  }

  Future<void> setDraftSize(String size) async {
    draftSize.value = size;
    await _prefs?.setString(_kDraftSize, size);
  }

  Future<void> setNotesDraftPaneWidth(double value) async {
    notesDraftPaneWidth.value = value;
    await _prefs?.setDouble(_kNotesDraftPaneWidth, value);
  }

  Future<void> setSidebarCollapsed(bool value) async {
    sidebarCollapsed.value = value;
    await _prefs?.setBool(_kSidebarCollapsed, value);
  }

  Future<void> setSpellCheck(bool value) async {
    spellCheck.value = value;
    await _prefs?.setBool(_kSpellCheck, value);
  }

  Future<void> setWordCompletion(bool value) async {
    wordCompletion.value = value;
    await _prefs?.setBool(_kWordCompletion, value);
  }

  Future<void> setOrdersCompact(bool value) async {
    ordersCompact.value = value;
    await _prefs?.setBool(_kOrdersCompact, value);
  }

  Future<void> setFacilityName(String value) async {
    facilityName.value = value;
    await _prefs?.setString(_kFacilityName, value);
  }

  /// `left,top,width,height`. A value that does not parse as four finite
  /// numbers reads as null: a corrupt preference costs the default anchor,
  /// not a crash at boot.
  static String encodeRect(Rect r) =>
      '${r.left},${r.top},${r.width},${r.height}';

  static Rect? decodeRect(String? raw) {
    if (raw == null) return null;
    final parts = raw.split(',');
    if (parts.length != 4) return null;
    final n = parts.map((p) => double.tryParse(p.trim())).toList();
    if (n.any((v) => v == null || !v.isFinite)) return null;
    if (n[2]! < 0 || n[3]! < 0) return null;
    return Rect.fromLTWH(n[0]!, n[1]!, n[2]!, n[3]!);
  }
}
