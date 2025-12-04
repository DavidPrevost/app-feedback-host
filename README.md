# App Feedback Host

A self-hosted system for collecting user feedback on Flutter web apps. Features an iPhone-style device simulator with an integrated feedback form, designed to run on a Raspberry Pi.

## Features

- **iPhone Device Simulator**: Realistic phone frame with Dynamic Island notch and status bar
- **Integrated Feedback Form**: Collects feedback with automatic screen tracking
- **Click Trail Recording**: Optional recording of the last 5 user interactions
- **Multi-App Support**: Host multiple apps simultaneously on different subdomains
- **Admin Dashboard**: View, export (CSV/JSON), and manage feedback (local network only)
- **Lightweight**: Runs comfortably on a Raspberry Pi 4B with 4GB RAM

## Quick Start

### 1. Initial Setup (on Raspberry Pi)

```bash
# Clone this repository
git clone https://github.com/yourusername/app-feedback-host.git
cd app-feedback-host

# Run setup (as root)
sudo ./scripts/setup.sh your-email@example.com yourdomain.com
```

### 2. Prepare Your Flutter App

Add the feedback bridge to your Flutter project:

```bash
# Copy the bridge file
cp flutter-bridge/feedback_bridge.dart /path/to/your/flutter/project/lib/
```

In your Flutter app's `main.dart`:

```dart
import 'feedback_bridge.dart';

void main() {
  FeedbackBridge.init();
  runApp(MyApp());
}
```

Add route tracking (choose one method):

```dart
// Option A: With Navigator
MaterialApp(
  navigatorObservers: [FeedbackBridge.observer],
  // ...
);

// Option B: With GoRouter
GoRouter(
  observers: [FeedbackBridge.observer],
  // ...
);

// Option C: Manual reporting
FeedbackBridge.reportScreen('HomeScreen');
```

### 3. Build and Deploy

```bash
# On your development machine
cd your-flutter-app
flutter build web

# Commit and push to GitHub (public repo)
git add .
git commit -m "Add web build"
git push

# On your Raspberry Pi
deploy-app myapp https://github.com/yourusername/myapp
```

## Deployment Modes

### Local Testing (HTTP, no DNS required)

Perfect for testing the wrapper and feedback system before going public:

```bash
# Deploy for local testing
deploy-app myapp /path/to/flutter/build/web --local

# Access at:
# http://<pi-ip>:3000/myapp/
```

### Production (HTTPS, public)

For sharing with testers via subdomain:

```bash
# 1. Update DNS: myapp.yourdomain.com → Pi's public IP
# 2. Deploy:
deploy-app myapp https://github.com/yourusername/myapp

# Access at:
# https://myapp.yourdomain.com
```

## Commands

| Command | Description |
|---------|-------------|
| `deploy-app <name> <source>` | Deploy a new app |
| `deploy-app <name> <path> --local` | Deploy for local testing |
| `remove-app <name>` | Remove an app |
| `remove-app <name> --keep-feedback` | Remove app but archive feedback |
| `list-apps` | Show all deployed apps |

## Admin Dashboard

Access the admin dashboard from any device on your local network:

```
http://<pi-ip>:8080
```

Features:
- View all feedback organized by app
- Filter by screen name
- Sort by date or screen
- Export to CSV or JSON
- Reset (delete) feedback per app

## Directory Structure

```
/opt/app-feedback-host/
├── apps/                    # Deployed apps
│   └── myapp/
│       ├── config.json      # App metadata
│       ├── feedback.json    # Collected feedback
│       └── web/             # Flutter web build
├── templates/               # Wrapper UI
│   ├── wrapper.html
│   ├── wrapper.css
│   └── wrapper.js
├── service/                 # Go backend
│   ├── main.go
│   └── admin/               # Admin dashboard
├── caddy/                   # Caddy configuration
├── scripts/                 # Deployment scripts
└── flutter-bridge/          # Flutter integration
```

## Flutter Bridge API

### Basic Usage

```dart
import 'feedback_bridge.dart';

// Initialize in main()
FeedbackBridge.init();

// Report screen changes
FeedbackBridge.reportScreen('SettingsScreen');
```

### Click Tracking (Optional)

```dart
// Enable click tracking
FeedbackBridge.init(enableClickTracking: true);

// Report clicks manually
FeedbackBridge.reportClick('Save Button');

// Or use the TrackedButton widget
TrackedButton(
  label: 'Submit Form',
  child: ElevatedButton(
    onPressed: handleSubmit,
    child: Text('Submit'),
  ),
)

// Or use the extension
ElevatedButton(...).trackClicks('Submit Button')
```

### Automatic Route Tracking

Works with Navigator 2.0 and GoRouter:

```dart
MaterialApp(
  navigatorObservers: [FeedbackBridge.observer],
  routes: {
    '/': (context) => HomeScreen(),
    '/settings': (context) => SettingsScreen(),
  },
);
```

## Feedback Data Format

```json
{
  "id": "uuid-here",
  "timestamp": "2025-01-15T10:30:00Z",
  "screen": "SettingsScreen",
  "feedback": "The save button is hard to find",
  "clicks": [
    {"element": "Menu Button", "timestamp": "10:29:45"},
    {"element": "Settings Tab", "timestamp": "10:29:50"}
  ],
  "userAgent": "Mozilla/5.0..."
}
```

## Resource Usage

| Component | RAM Usage |
|-----------|-----------|
| Raspberry Pi OS | ~400 MB |
| Caddy | ~30-50 MB |
| Feedback Service | ~15-20 MB |
| **Total** | **~500-600 MB** |

The 4GB Raspberry Pi can easily handle 20+ concurrent testers across multiple apps.

## Troubleshooting

### App not loading in iframe

Make sure your Flutter app's `web/index.html` doesn't have `X-Frame-Options` headers that block embedding.

### Screen not being detected

Verify the feedback bridge is initialized and your routes have names:

```dart
MaterialPageRoute(
  settings: RouteSettings(name: 'MyScreen'),
  builder: (context) => MyScreen(),
)
```

### HTTPS certificate not provisioning

- Ensure ports 80 and 443 are forwarded to the Pi
- Verify DNS is pointing to the Pi's public IP
- Check Caddy logs: `journalctl -u caddy -f`

### Feedback not saving

Check the service is running:
```bash
systemctl status feedback-host
journalctl -u feedback-host -f
```

## Logs

```bash
# Feedback service logs
journalctl -u feedback-host -f

# Caddy logs
journalctl -u caddy -f
```

## License

MIT License - feel free to use and modify for your projects.
