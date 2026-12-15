import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class RestrictedFolderBanner extends StatelessWidget {
  final VoidCallback onEnableRoot;
  final VoidCallback onEnableShizuku;
  final bool isRootAvailable;

  const RestrictedFolderBanner({
    super.key,
    required this.onEnableRoot,
    required this.onEnableShizuku,
    required this.isRootAvailable,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final bgGradient = isDark
        ? const LinearGradient(colors: [Color(0xFF1E293B), Color(0xFF0F172A)])
        : LinearGradient(colors: [theme.colorScheme.primary.withOpacity(0.15), theme.colorScheme.primary.withOpacity(0.05)]);

    return LayoutBuilder(builder: (context, constraints) {
      // Short screens (the Q25 is 720x720) get tighter spacing, and the card
      // shrinks to fit whatever space is left, so it never runs off screen.
      final compact = constraints.maxHeight < 560 || constraints.maxWidth < 360;
      final margin = compact ? 12.0 : 24.0;
      final card = Container(
            decoration: BoxDecoration(
              gradient: bgGradient,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: theme.colorScheme.primary.withOpacity(0.3), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: theme.colorScheme.primary.withOpacity(0.15),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            padding: EdgeInsets.symmetric(horizontal: compact ? 16.0 : 24.0, vertical: compact ? 16.0 : 32.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: EdgeInsets.all(compact ? 12 : 20),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withOpacity(0.2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.lock_outline, size: compact ? 32 : 48, color: theme.colorScheme.primary),
                ),
                SizedBox(height: compact ? 12 : 24),
                Text(
                  'Restricted System Folder',
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: compact ? 8 : 12),
                Text(
                  'Android 11+ restricts standard access to Android/data and Android/obb folders to protect app data. To view and modify these files, File Manager requires advanced permissions.',
                  style: TextStyle(fontSize: 14, color: theme.colorScheme.onSurface.withOpacity(0.8), height: 1.4),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: compact ? 16 : 32),
                if (isRootAvailable) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      foregroundColor: Colors.white,
                      minimumSize: Size.fromHeight(compact ? 46 : 54),
                      elevation: 6,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    icon: const Icon(Icons.key, size: 24),
                    label: const Text('Use Root Access (Superuser)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    onPressed: onEnableRoot,
                  ),
                  SizedBox(height: compact ? 10 : 16),
                ],
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    minimumSize: Size.fromHeight(compact ? 46 : 54),
                    elevation: 6,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  icon: const Icon(Icons.verified_user_outlined, size: 24),
                  label: const Text('Grant Shizuku Access (No Root)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  onPressed: onEnableShizuku,
                ),
                SizedBox(height: compact ? 4 : 20),
                TextButton.icon(
                  icon: Icon(Icons.info_outline, size: 18, color: theme.colorScheme.primary),
                  label: Text('How to setup Shizuku?', style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600)),
                  onPressed: () async {
                    final url = Uri.parse('https://shizuku.rikka.app/guide/setup/');
                    try {
                      await launchUrl(url, mode: LaunchMode.externalApplication);
                    } catch (e) {
                      debugPrint('Could not launch url: $e');
                    }
                  },
                ),
              ],
            ),
          );
      if (!constraints.hasBoundedHeight || !constraints.hasBoundedWidth) {
        return Center(child: SingleChildScrollView(child: Padding(padding: EdgeInsets.all(margin), child: card)));
      }
      return Center(
        child: Padding(
          padding: EdgeInsets.all(margin),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(width: constraints.maxWidth - margin * 2, child: card),
          ),
        ),
      );
    });
  }
}
