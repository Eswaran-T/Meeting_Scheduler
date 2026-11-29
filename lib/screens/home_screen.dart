import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../providers/auth_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/meeting_provider.dart';
import '../providers/room_provider.dart';
import '../services/websocket_service.dart';
import '../widgets/responsive_layout.dart';
import '../widgets/connectivity_banner.dart';
import 'dashboard_screen.dart';
import 'calendar_screen.dart';
import 'meetings_screen.dart';
import 'rooms_screen.dart';
import 'profile_screen.dart';
import 'admin/admin_panel_screen.dart';
import 'login_screen.dart';

/// Top-level authenticated shell hosting navigation rails/bars and main tabs.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  bool _hasLoadedInitialData = false; // Track if initial data has been loaded

  Future<void> _handleSessionRevoked(dynamic data) async {
    if (!mounted) return;

    final message = (data is Map && data['message'] != null)
        ? data['message'].toString()
        : 'Another login was detected. You have been logged out.';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );

    final auth = context.read<AuthProvider>();
    await auth.signOut();
    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  List<NavigationItem> _getNavigationItems(bool isAdmin) {
    final items = [
      NavigationItem(
        icon: Icons.dashboard_outlined,
        selectedIcon: Icons.dashboard,
        label: 'Dashboard',
      ),
      NavigationItem(
        icon: Icons.calendar_today_outlined,
        selectedIcon: Icons.calendar_today,
        label: 'Calendar',
      ),
      NavigationItem(
        icon: Icons.event_outlined,
        selectedIcon: Icons.event,
        label: 'Meetings',
      ),
      NavigationItem(
        icon: Icons.meeting_room_outlined,
        selectedIcon: Icons.meeting_room,
        label: 'Rooms',
      ),
      NavigationItem(
        icon: Icons.person_outline,
        selectedIcon: Icons.person,
        label: 'Profile',
      ),
    ];

    if (isAdmin) {
      items.add(
        NavigationItem(
          icon: Icons.admin_panel_settings_outlined,
          selectedIcon: Icons.admin_panel_settings,
          label: 'Admin',
        ),
      );
    }

    return items;
  }

  List<Widget> _getScreens(bool isAdmin) {
    final screens = <Widget>[
      const DashboardScreen(),
      const CalendarScreen(),
      const MeetingsScreen(),
      const RoomsScreen(),
      const ProfileScreen(),
    ];

    if (isAdmin) {
      screens.add(const AdminPanelScreen());
    }

    return screens;
  }

  @override
  void initState() {
    super.initState();
    WebSocketService().on('session:revoked', _handleSessionRevoked);

    // Load initial data when app starts
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final connectivity = context.read<ConnectivityProvider>();
      if (connectivity.isOnline && !_hasLoadedInitialData) {
        _hasLoadedInitialData = true;
        // Sync pending meetings
        context.read<MeetingProvider>().syncPendingMeetings();
        // Load rooms
        context.read<RoomProvider>().loadRooms();
      }
    });
  }

  @override
  void dispose() {
    WebSocketService().off('session:revoked', _handleSessionRevoked);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<ConnectivityProvider, AuthProvider>(
      builder: (context, connectivity, auth, _) {
        // Only sync when connectivity changes from offline to online, not every build
        // This is handled by ConnectivityProvider listeners instead

        final isAdmin = auth.appUser?.isAdmin ?? false;
        final navigationItems = _getNavigationItems(isAdmin);
        final screens = _getScreens(isAdmin);

        // Ensure selected index is valid
        if (_selectedIndex >= screens.length) {
          _selectedIndex = 0;
        }

        return ResponsiveLayout(
          mobileLayout: _buildMobileLayout(
            connectivity.isOnline,
            navigationItems,
            screens,
          ),
          tabletLayout: _buildTabletLayout(
            connectivity.isOnline,
            navigationItems,
            screens,
          ),
          desktopLayout: _buildDesktopLayout(
            connectivity.isOnline,
            navigationItems,
            screens,
          ),
        );
      },
    );
  }

  Widget _buildMobileLayout(
    bool isOnline,
    List<NavigationItem> navigationItems,
    List<Widget> screens,
  ) {
    final screenWidth = MediaQuery.of(context).size.width;
    final itemCount = navigationItems.length;

    // More aggressive size adjustments based on item count and screen width
    final isExtraSmall = screenWidth < 320;
    final isSmall = screenWidth < 360;
    final isMedium = screenWidth < 400;
    final isLarge = screenWidth < 500;

    // Calculate available width per item
    final availableWidth = screenWidth / itemCount;
    final isCrowded = availableWidth < 70; // Less than 70px per item is crowded

    // Calculate responsive sizes based on both screen width and item count
    double iconSize;
    double navBarHeight;
    NavigationDestinationLabelBehavior labelBehavior;

    if (isCrowded || isExtraSmall) {
      // Very crowded or tiny screens - icon only, compact
      iconSize = 20.0;
      navBarHeight = 56.0;
      labelBehavior = NavigationDestinationLabelBehavior.alwaysHide;
    } else if (isSmall) {
      // Small screens - show selected label only
      iconSize = 22.0;
      navBarHeight = 60.0;
      labelBehavior = NavigationDestinationLabelBehavior.onlyShowSelected;
    } else if (isMedium) {
      // Medium screens
      iconSize = 24.0;
      navBarHeight = 65.0;
      labelBehavior = itemCount > 5
          ? NavigationDestinationLabelBehavior.onlyShowSelected
          : NavigationDestinationLabelBehavior.alwaysShow;
    } else if (isLarge) {
      // Large phones
      iconSize = 26.0;
      navBarHeight = 68.0;
      labelBehavior = NavigationDestinationLabelBehavior.alwaysShow;
    } else {
      // Very large phones/phablets
      iconSize = 28.0;
      navBarHeight = 70.0;
      labelBehavior = NavigationDestinationLabelBehavior.alwaysShow;
    }

    return Scaffold(
      body: Column(
        children: [
          if (!isOnline) const ConnectivityBanner(),
          Expanded(child: screens[_selectedIndex]),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        height: navBarHeight,
        labelBehavior: labelBehavior,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: navigationItems
            .map(
              (item) => NavigationDestination(
                icon: Icon(item.icon, size: iconSize),
                selectedIcon: Icon(item.selectedIcon, size: iconSize),
                label: item.label,
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildTabletLayout(
    bool isOnline,
    List<NavigationItem> navigationItems,
    List<Widget> screens,
  ) {
    final screenWidth = MediaQuery.of(context).size.width;

    // Calculate responsive rail width for tablet
    final railWidth = screenWidth < 700 ? 72.0 : 80.0;
    final iconSize = screenWidth < 700 ? 22.0 : 24.0;
    final labelType = screenWidth < 700
        ? NavigationRailLabelType.selected
        : NavigationRailLabelType.all;

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            minWidth: railWidth,
            onDestinationSelected: (index) {
              setState(() {
                _selectedIndex = index;
              });
            },
            labelType: labelType,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.event_available,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ],
              ),
            ),
            destinations: navigationItems
                .map(
                  (item) => NavigationRailDestination(
                    icon: Icon(item.icon, size: iconSize),
                    selectedIcon: Icon(item.selectedIcon, size: iconSize),
                    label: Text(
                      item.label,
                      style: TextStyle(fontSize: screenWidth < 700 ? 11 : 12),
                    ),
                  ),
                )
                .toList(),
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(
            child: Column(
              children: [
                if (!isOnline) const ConnectivityBanner(),
                Expanded(child: screens[_selectedIndex]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout(
    bool isOnline,
    List<NavigationItem> navigationItems,
    List<Widget> screens,
  ) {
    final screenWidth = MediaQuery.of(context).size.width;

    // Responsive sidebar width
    final sidebarWidth = screenWidth < 1200 ? 220.0 : 250.0;
    final iconSize = screenWidth < 1200 ? 22.0 : 24.0;
    final headerFontSize = screenWidth < 1200 ? 16.0 : 18.0;
    final labelFontSize = screenWidth < 1200 ? 13.0 : 14.0;

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: sidebarWidth,
            color: Theme.of(context).colorScheme.surface,
            child: Column(
              children: [
                Container(
                  padding: EdgeInsets.all(screenWidth < 1200 ? 16 : 24),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.event_available,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppConfig.appName,
                              style: TextStyle(
                                fontSize: headerFontSize,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            Text(
                              AppConfig.organizationName,
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(
                                  context,
                                ).textTheme.bodySmall?.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: navigationItems.length,
                    itemBuilder: (context, index) {
                      final item = navigationItems[index];
                      final isSelected = _selectedIndex == index;

                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Material(
                          color: isSelected
                              ? Theme.of(
                                  context,
                                ).colorScheme.primary.withValues(alpha: 0.1)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: () {
                              setState(() {
                                _selectedIndex = index;
                              });
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: screenWidth < 1200 ? 12 : 16,
                                vertical: screenWidth < 1200 ? 10 : 12,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isSelected ? item.selectedIcon : item.icon,
                                    size: iconSize,
                                    color: isSelected
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(
                                            context,
                                          ).textTheme.bodyMedium?.color,
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      style: TextStyle(
                                        fontSize: labelFontSize,
                                        fontWeight: isSelected
                                            ? FontWeight.w600
                                            : FontWeight.normal,
                                        color: isSelected
                                            ? Theme.of(
                                                context,
                                              ).colorScheme.primary
                                            : Theme.of(
                                                context,
                                              ).textTheme.bodyMedium?.color,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 1),
                Consumer<AuthProvider>(
                  builder: (context, auth, _) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundImage: auth.appUser?.photoUrl != null
                                ? NetworkImage(auth.appUser!.photoUrl!)
                                : null,
                            child: auth.appUser?.photoUrl == null
                                ? const Icon(Icons.person)
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  auth.appUser?.displayName ?? 'User',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  auth.appUser?.email ?? '',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(
                                      context,
                                    ).textTheme.bodySmall?.color,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(
            child: Column(
              children: [
                if (!isOnline) const ConnectivityBanner(),
                Expanded(child: screens[_selectedIndex]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class NavigationItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  NavigationItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}
