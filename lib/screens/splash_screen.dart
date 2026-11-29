import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../providers/auth_provider.dart';
import 'login_screen.dart';
import 'home_screen.dart';
import 'setup_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeIn));

    _scaleAnimation = Tween<double>(
      begin: 0.5,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.elasticOut));

    _controller.forward();

    // Wait for auth initialization before navigating
    _waitForAuthAndNavigate();
  }

  Future<void> _waitForAuthAndNavigate() async {
    final authProvider = context.read<AuthProvider>();

    // Wait for auth initialization to complete
    while (authProvider.isLoading) {
      await Future.delayed(const Duration(milliseconds: 100));
    }

    // Add minimum splash screen display time
    await Future.delayed(const Duration(seconds: 2));

    if (mounted) {
      await _navigateToNextScreen();
    }
  }

  Future<void> _navigateToNextScreen() async {
    final authProvider = context.read<AuthProvider>();

    // Check if initial setup is needed
    final needsSetup = await authProvider.checkNeedsSetup();

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) {
          // If setup is needed, show setup screen
          if (needsSetup) {
            return const SetupScreen();
          }
          // Otherwise, show home if authenticated, or login if not
          return authProvider.isAuthenticated
              ? const HomeScreen()
              : const LoginScreen();
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
        transitionDuration: const Duration(milliseconds: 500),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isExtraSmall = size.width < 320;
    final isSmall = size.width < 360;

    // Responsive sizing
    final logoSize = isExtraSmall ? 80.0 : (isSmall ? 100.0 : 120.0);
    final logoRadius = isExtraSmall ? 20.0 : (isSmall ? 25.0 : 30.0);
    final iconSize = isExtraSmall ? 40.0 : (isSmall ? 50.0 : 60.0);
    final titleFontSize = isExtraSmall ? 28.0 : (isSmall ? 32.0 : 36.0);
    final subtitleFontSize = isExtraSmall ? 14.0 : (isSmall ? 16.0 : 18.0);
    final loaderSize = isExtraSmall ? 32.0 : 40.0;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Theme.of(context).colorScheme.primary,
              Theme.of(context).colorScheme.secondary,
            ],
          ),
        ),
        child: Center(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return FadeTransition(
                opacity: _fadeAnimation,
                child: ScaleTransition(
                  scale: _scaleAnimation,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isSmall ? 24 : 32,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: logoSize,
                          height: logoSize,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(logoRadius),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.2),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.event_available,
                            size: iconSize,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        SizedBox(height: isSmall ? 24 : 30),
                        Text(
                          AppConfig.appName,
                          style: TextStyle(
                            fontSize: titleFontSize,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            letterSpacing: isSmall ? 1.5 : 2.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          AppConfig.organizationName,
                          style: TextStyle(
                            fontSize: subtitleFontSize,
                            color: Colors.white.withValues(alpha: 0.9),
                            letterSpacing: isSmall ? 1 : 2,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        SizedBox(height: isSmall ? 40 : 50),
                        SizedBox(
                          width: loaderSize,
                          height: loaderSize,
                          child: const CircularProgressIndicator(
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                            strokeWidth: 3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
