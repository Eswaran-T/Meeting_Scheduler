import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'config/app_config.dart';
import 'firebase_options.dart';
import 'providers/auth_provider.dart';
import 'providers/meeting_provider.dart';
import 'providers/room_provider.dart';
import 'providers/connectivity_provider.dart';
import 'providers/admin_provider.dart';
import 'providers/notification_provider.dart';
import 'providers/calendar_provider.dart';
import 'services/notification_service.dart';
import 'services/api_service.dart';
import 'screens/splash_screen.dart';
import 'screens/setup_screen.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

// Global navigator key for Microsoft authentication
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load optional environment configuration (--dart-define values still take precedence)
  await AppConfig.loadEnvironment();

  // Initialize Firebase when enabled and configured for this platform
  if (AppConfig.firebaseEnabled) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } catch (e) {
      debugPrint('Firebase initialization skipped: $e');
    }
  }

  // Initialize API service (local backend)
  await ApiService().initialize();

  // Initialize notification service (local notifications + FCM)
  await NotificationService().initialize();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => ConnectivityProvider()),
        ChangeNotifierProxyProvider<AuthProvider, NotificationProvider>(
          create: (_) => NotificationProvider(),
          update: (context, auth, notificationProvider) {
            notificationProvider!;
            // Initialize when user logs in
            if (auth.isAuthenticated && !notificationProvider.isInitialized) {
              notificationProvider.initialize(auth.currentUser?.uid);
            }
            return notificationProvider;
          },
        ),
        ChangeNotifierProvider(create: (_) => CalendarProvider()),
        ChangeNotifierProxyProvider<AuthProvider, MeetingProvider>(
          create: (_) => MeetingProvider(),
          update: (context, auth, meetings) {
            meetings!.updateAuth(auth);
            // Connect calendar provider to meeting provider
            final calendarProvider = context.read<CalendarProvider>();
            meetings.setCalendarProvider(calendarProvider);
            return meetings;
          },
        ),
        ChangeNotifierProvider(create: (_) => RoomProvider()),
        ChangeNotifierProvider(create: (_) => AdminProvider()),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.system,
        home: const SplashScreen(),
        routes: {
          '/setup': (context) => const SetupScreen(),
          '/login': (context) => const LoginScreen(),
          '/home': (context) => const HomeScreen(),
        },
      ),
    );
  }
}
