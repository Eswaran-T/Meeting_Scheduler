import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../providers/auth_provider.dart';
import '../providers/meeting_provider.dart';
import 'login_screen.dart';
import 'notification_settings_screen.dart';
import 'sessions_screen.dart';

/// User profile screen with account metadata, preferences links, and sign-out action.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 800;
    final isExtraSmall = size.width < 320;
    final isSmall = size.width < 360;

    final horizontalPadding = isDesktop
        ? 32.0
        : (isExtraSmall ? 10.0 : (isSmall ? 12.0 : 16.0));
    final verticalPadding = isExtraSmall ? 12.0 : 16.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Profile',
          style: TextStyle(fontSize: isExtraSmall ? 18 : 20),
        ),
      ),
      body: Consumer2<AuthProvider, MeetingProvider>(
        builder: (context, auth, meetings, _) {
          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: verticalPadding,
            ),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  children: [
                    // Profile Header
                    _buildProfileHeader(
                      context,
                      auth,
                      isDesktop,
                      isSmall,
                      isExtraSmall,
                    ),
                    SizedBox(height: isSmall ? 20 : 32),

                    // Profile Info Card
                    _buildProfileInfoCard(context, auth, isSmall, isExtraSmall),
                    SizedBox(height: isSmall ? 16 : 24),

                    // Settings Card
                    _buildSettingsCard(context, isSmall, isExtraSmall),
                    SizedBox(height: isSmall ? 16 : 24),

                    // Sign Out Button
                    _buildSignOutButton(context, auth, isSmall, isExtraSmall),
                    // Extra bottom padding
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildProfileHeader(
    BuildContext context,
    AuthProvider auth,
    bool isDesktop,
    bool isSmall,
    bool isExtraSmall,
  ) {
    final containerPadding = isExtraSmall ? 16.0 : (isSmall ? 20.0 : 24.0);
    final avatarRadius = isDesktop
        ? 60.0
        : (isExtraSmall ? 40.0 : (isSmall ? 45.0 : 50.0));
    final nameFontSize = isDesktop
        ? 28.0
        : (isExtraSmall ? 18.0 : (isSmall ? 20.0 : 24.0));

    return Container(
      padding: EdgeInsets.all(containerPadding),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.secondary,
          ],
        ),
        borderRadius: BorderRadius.circular(isSmall ? 16 : 20),
      ),
      child: Column(
        children: [
          Stack(
            children: [
              CircleAvatar(
                radius: avatarRadius,
                backgroundColor: Colors.white.withValues(alpha: 0.2),
                backgroundImage: auth.appUser?.photoUrl != null
                    ? NetworkImage(auth.appUser!.photoUrl!)
                    : null,
                child: auth.appUser?.photoUrl == null
                    ? Icon(
                        Icons.person,
                        size: avatarRadius,
                        color: Colors.white,
                      )
                    : null,
              ),
              if (auth.appUser?.isAdmin == true)
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    padding: EdgeInsets.all(isExtraSmall ? 3 : 4),
                    decoration: BoxDecoration(
                      color: Colors.amber,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: Icon(
                      Icons.star,
                      size: isExtraSmall ? 12 : 16,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: isSmall ? 12 : 16),
          Text(
            auth.appUser?.displayName ?? 'User',
            style: TextStyle(
              color: Colors.white,
              fontSize: nameFontSize,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            auth.appUser?.email ?? '',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: isExtraSmall ? 12 : 14,
              fontWeight: FontWeight.w400,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildProfileInfoCard(
    BuildContext context,
    AuthProvider auth,
    bool isSmall,
    bool isExtraSmall,
  ) {
    final cardPadding = isExtraSmall ? 14.0 : (isSmall ? 16.0 : 20.0);

    return Card(
      child: Padding(
        padding: EdgeInsets.all(cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.person_outline,
                  color: Theme.of(context).colorScheme.primary,
                  size: isExtraSmall ? 20 : 24,
                ),
                SizedBox(width: isExtraSmall ? 8 : 12),
                Flexible(
                  child: Text(
                    'Profile Information',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: isExtraSmall ? 14 : 16,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: isSmall ? 16 : 20),
            _buildInfoTile(
              context,
              'Name',
              auth.appUser?.displayName ?? 'Not set',
              Icons.badge_outlined,
              isSmall,
              isExtraSmall,
            ),
            const Divider(),
            _buildInfoTile(
              context,
              'Email',
              auth.appUser?.email ?? 'Not set',
              Icons.email_outlined,
              isSmall,
              isExtraSmall,
            ),
            const Divider(),
            _buildInfoTile(
              context,
              'Role',
              auth.appUser?.role.name.toUpperCase() ?? 'USER',
              Icons.security_outlined,
              isSmall,
              isExtraSmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoTile(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    bool isSmall,
    bool isExtraSmall,
  ) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: isExtraSmall ? 6 : 8),
      child: Row(
        children: [
          Icon(
            icon,
            size: isExtraSmall ? 18 : 20,
            color: Theme.of(
              context,
            ).textTheme.bodyMedium?.color?.withValues(alpha: 0.5),
          ),
          SizedBox(width: isExtraSmall ? 12 : 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(
                      context,
                    ).textTheme.bodySmall?.color?.withValues(alpha: 0.7),
                    fontSize: isExtraSmall ? 11 : 12,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontSize: isExtraSmall ? 13 : (isSmall ? 14 : 16),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard(
    BuildContext context,
    bool isSmall,
    bool isExtraSmall,
  ) {
    final titleFontSize = isExtraSmall ? 13.0 : (isSmall ? 14.0 : 16.0);
    final iconSize = isExtraSmall ? 20.0 : 24.0;

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: Icon(Icons.notifications_outlined, size: iconSize),
            title: Text(
              'Notifications',
              style: TextStyle(fontSize: titleFontSize),
            ),
            trailing: Icon(Icons.chevron_right, size: iconSize),
            visualDensity: isExtraSmall
                ? VisualDensity.compact
                : VisualDensity.standard,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const NotificationSettingsScreen(),
                ),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.devices_outlined, size: iconSize),
            title: Text('Sessions', style: TextStyle(fontSize: titleFontSize)),
            trailing: Icon(Icons.chevron_right, size: iconSize),
            visualDensity: isExtraSmall
                ? VisualDensity.compact
                : VisualDensity.standard,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SessionsScreen()),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.help_outline, size: iconSize),
            title: Text(
              'Help & Support',
              style: TextStyle(fontSize: titleFontSize),
            ),
            trailing: Icon(Icons.chevron_right, size: iconSize),
            visualDensity: isExtraSmall
                ? VisualDensity.compact
                : VisualDensity.standard,
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Coming soon'),
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 4),
                ),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.info_outline, size: iconSize),
            title: Text('About', style: TextStyle(fontSize: titleFontSize)),
            trailing: Icon(Icons.chevron_right, size: iconSize),
            visualDensity: isExtraSmall
                ? VisualDensity.compact
                : VisualDensity.standard,
            onTap: () {
              showAboutDialog(
                context: context,
                applicationName: AppConfig.appName,
                applicationVersion: '1.0.0',
                applicationIcon: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.event_available, color: Colors.white),
                ),
                children: [
                  const Text('A meeting scheduling app for your organization.'),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSignOutButton(
    BuildContext context,
    AuthProvider auth,
    bool isSmall,
    bool isExtraSmall,
  ) {
    final buttonHeight = isExtraSmall ? 44.0 : (isSmall ? 48.0 : 52.0);
    final fontSize = isExtraSmall ? 14.0 : 16.0;

    return SizedBox(
      width: double.infinity,
      height: buttonHeight,
      child: OutlinedButton.icon(
        onPressed: () => _showSignOutDialog(context, auth),
        icon: Icon(Icons.logout, size: isExtraSmall ? 18 : 20),
        label: Text('Sign Out', style: TextStyle(fontSize: fontSize)),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.red,
          side: const BorderSide(color: Colors.red),
        ),
      ),
    );
  }

  void _showSignOutDialog(BuildContext parentContext, AuthProvider auth) {
    showDialog(
      context: parentContext,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Sign Out'),
          content: const Text('Are you sure you want to sign out?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await auth.signOut();
                if (parentContext.mounted) {
                  Navigator.of(parentContext).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                    (route) => false,
                  );
                }
              },
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Sign Out'),
            ),
          ],
        );
      },
    );
  }
}
