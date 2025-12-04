/// Feedback Bridge for Flutter Web Apps
///
/// This file enables communication between your Flutter app and the
/// App Feedback Host wrapper. Add this to your Flutter project to
/// automatically report screen changes and optionally track clicks.
///
/// ## Quick Setup:
///
/// 1. Copy this file to your Flutter project's lib/ directory
/// 2. Initialize the bridge in your main.dart:
///
/// ```dart
/// import 'feedback_bridge.dart';
///
/// void main() {
///   FeedbackBridge.init();
///   runApp(MyApp());
/// }
/// ```
///
/// 3. Report screen changes in your navigation:
///
/// ```dart
/// // Option A: Manual reporting (works with any navigation)
/// FeedbackBridge.reportScreen('HomeScreen');
///
/// // Option B: Use the observer with Navigator
/// MaterialApp(
///   navigatorObservers: [FeedbackBridge.observer],
///   // ...
/// );
///
/// // Option C: Use the observer with GoRouter
/// GoRouter(
///   observers: [FeedbackBridge.observer],
///   // ...
/// );
/// ```

// ignore_for_file: avoid_web_libraries_in_flutter

import 'dart:convert';
import 'dart:html' as html;
import 'package:flutter/widgets.dart';

/// Main bridge class for communication with the feedback wrapper
class FeedbackBridge {
  static bool _initialized = false;
  static bool _clickTrackingEnabled = false;

  /// Initialize the feedback bridge
  ///
  /// Call this in your main() before runApp()
  /// Set [enableClickTracking] to true to track button clicks
  static void init({bool enableClickTracking = false}) {
    if (_initialized) return;
    _initialized = true;
    _clickTrackingEnabled = enableClickTracking;

    // Notify wrapper that app is ready
    _postMessage({
      'type': 'ready',
      'initialScreen': 'App Starting...',
    });
  }

  /// Report current screen/route name to the feedback wrapper
  ///
  /// Call this whenever the user navigates to a new screen
  static void reportScreen(String screenName) {
    if (!_initialized) {
      init();
    }

    _postMessage({
      'type': 'routeChange',
      'screen': screenName,
    });
  }

  /// Report a click event (optional)
  ///
  /// Use this to track significant user interactions
  /// Example: FeedbackBridge.reportClick('Save Button');
  static void reportClick(String elementDescription) {
    if (!_initialized || !_clickTrackingEnabled) return;

    _postMessage({
      'type': 'click',
      'element': elementDescription,
    });
  }

  /// Navigator observer for automatic route tracking
  ///
  /// Add this to your MaterialApp or GoRouter:
  /// ```dart
  /// MaterialApp(navigatorObservers: [FeedbackBridge.observer])
  /// ```
  static NavigatorObserver get observer => _FeedbackNavigatorObserver();

  /// Internal: Send message to parent frame
  static void _postMessage(Map<String, dynamic> data) {
    try {
      // Check if we're in an iframe
      if (html.window.parent != html.window) {
        html.window.parent?.postMessage(
          jsonEncode(data),
          '*', // Accept any origin (wrapper is same-origin anyway)
        );
      }
    } catch (e) {
      // Silently fail if not in iframe or messaging fails
      // This allows the app to work normally outside the wrapper
    }
  }

  /// Check if running inside the feedback wrapper
  static bool get isInWrapper {
    try {
      return html.window.parent != html.window;
    } catch (e) {
      return false;
    }
  }
}

/// Navigator observer for automatic route reporting
class _FeedbackNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _reportRoute(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (previousRoute != null) {
      _reportRoute(previousRoute);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (newRoute != null) {
      _reportRoute(newRoute);
    }
  }

  void _reportRoute(Route<dynamic> route) {
    // Extract route name from settings
    String? screenName = route.settings.name;

    // If no name, try to get class name of the route
    if (screenName == null || screenName.isEmpty || screenName == '/') {
      // Try to extract a meaningful name from the route
      final routeStr = route.toString();
      if (routeStr.contains('MaterialPageRoute') ||
          routeStr.contains('PageRoute')) {
        // Extract builder type if available
        screenName = _extractScreenName(routeStr);
      } else {
        screenName = route.runtimeType.toString();
      }
    }

    // Clean up the screen name
    screenName = _cleanScreenName(screenName);

    FeedbackBridge.reportScreen(screenName);
  }

  String _extractScreenName(String routeString) {
    // Try to find screen/page name patterns
    final patterns = [
      RegExp(r'(\w+Screen)'),
      RegExp(r'(\w+Page)'),
      RegExp(r'(\w+View)'),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(routeString);
      if (match != null) {
        return match.group(1)!;
      }
    }

    return 'Unknown Screen';
  }

  String _cleanScreenName(String name) {
    // Remove leading slash
    if (name.startsWith('/')) {
      name = name.substring(1);
    }

    // Convert kebab-case or snake_case to readable
    name = name.replaceAll('-', ' ').replaceAll('_', ' ');

    // Capitalize first letter of each word
    if (name.isNotEmpty) {
      name = name.split(' ').map((word) {
        if (word.isEmpty) return word;
        return word[0].toUpperCase() + word.substring(1);
      }).join(' ');
    }

    return name.isEmpty ? 'Home' : name;
  }
}

/// Widget wrapper for tracking clicks on buttons
///
/// Usage:
/// ```dart
/// TrackedButton(
///   label: 'Submit Form',
///   child: ElevatedButton(
///     onPressed: () => submitForm(),
///     child: Text('Submit'),
///   ),
/// )
/// ```
class TrackedButton extends StatelessWidget {
  final Widget child;
  final String label;

  const TrackedButton({
    super.key,
    required this.child,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        FeedbackBridge.reportClick(label);
      },
      child: child,
    );
  }
}

/// Extension for easy click tracking on any widget
///
/// Usage:
/// ```dart
/// ElevatedButton(
///   onPressed: handleSubmit,
///   child: Text('Submit'),
/// ).trackClicks('Submit Button')
/// ```
extension TrackableWidget on Widget {
  Widget trackClicks(String label) {
    return TrackedButton(
      label: label,
      child: this,
    );
  }
}
