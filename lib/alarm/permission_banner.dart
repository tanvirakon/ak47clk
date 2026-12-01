// lib/alarm/permission_banner.dart
// Tappable banner for one missing permission (no popups on launch; see MainActivity.missingPermissions).
import 'package:flutter/material.dart';
import '../platform/native_api.dart';

/// Permission key from native -> (icon, title, subtitle). Unknown keys are not shown.
const permissionInfo = <String, (IconData, String, String)>{
  'notifications': (Icons.notifications_none_rounded, 'Allow notifications', 'Needed to show the alarm and timer.'),
  'exactAlarm': (Icons.alarm_on_outlined, 'Allow alarms & reminders', 'So alarms ring at the exact time.'),
  'fullScreen': (Icons.fullscreen_rounded, 'Allow full-screen alarms', 'Shows the ring screen when the phone is locked.'),
  'overlay': (Icons.layers_outlined, 'Display over other apps', 'Lets the alarm open on top of other apps.'),
  'battery': (Icons.battery_alert_outlined, 'Remove battery restriction',
      'Stops the phone from delaying or killing alarms.'),
  'miuiLockScreen': (Icons.lock_outline, 'Show on lock screen',
      'Allow "Show on Lock screen" and "Display pop-up windows while running in the background".'),
};

class PermissionBanner extends StatelessWidget {
  final String permission;

  /// Called right after the settings screen / system dialog was opened, so the page can watch for the change
  /// (dialogs like the battery one don't always trigger an app resume).
  final VoidCallback onOpened;

  const PermissionBanner({super.key, required this.permission, required this.onOpened});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amber = isDark ? const Color(0xFFFFCC80) : const Color(0xFF9A5B00);
    final (icon, title, sub) = permissionInfo[permission]!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: amber.withValues(alpha: isDark ? 0.12 : 0.10),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () async {
            await NativeApi.openPermission(permission);
            onOpened();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Icon(icon, color: amber),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: TextStyle(color: amber, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(sub, style: TextStyle(color: amber.withValues(alpha: 0.85), fontSize: 13)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: amber),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
