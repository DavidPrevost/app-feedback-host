# App Feedback Host - Complete Deployment Guide

This guide walks you through every step: from setting up your Raspberry Pi to deploying your first Flutter app for testing.

---

## Part 1: Preparing the Raspberry Pi

### Step 1.1: Initial Pi Setup

**On your Raspberry Pi:**

1. **Install Raspberry Pi OS** (if not already done)
   - Use Raspberry Pi Imager on another computer
   - Choose "Raspberry Pi OS Lite (64-bit)" for best performance
   - Enable SSH in the imager settings
   - Set your username/password

2. **Boot the Pi and connect via SSH**
   ```bash
   ssh your-username@raspberrypi.local
   # or use the IP address: ssh your-username@192.168.x.x
   ```

3. **Update the system**
   ```bash
   sudo apt update && sudo apt upgrade -y
   ```

4. **Install Git**
   ```bash
   sudo apt install git -y
   ```

### Step 1.2: Clone and Install App Feedback Host

1. **Clone the repository to your Pi**
   ```bash
   cd ~
   git clone https://github.com/YOUR_USERNAME/app-feedback-host.git
   cd app-feedback-host
   ```

2. **Run the setup script**
   ```bash
   sudo ./scripts/setup.sh your-email@example.com yourdomain.com
   ```

   Replace:
   - `your-email@example.com` with your email (for SSL certificates)
   - `yourdomain.com` with your actual domain

3. **The script will:**
   - Install Caddy (reverse proxy)
   - Install Go (for the feedback service)
   - Create directory structure at `/opt/app-feedback-host/`
   - Build the feedback service
   - Configure systemd services
   - Set up firewall rules

4. **Verify installation**
   ```bash
   # Check services are running
   sudo systemctl status feedback-host
   sudo systemctl status caddy

   # Test admin dashboard (from Pi)
   curl http://localhost:8080
   ```

### Step 1.3: Network Configuration

1. **Find your Pi's local IP**
   ```bash
   hostname -I
   # Example output: 192.168.1.100
   ```

2. **Configure your router:**
   - Log into your router's admin panel
   - Set up port forwarding:
     - Port 80 (external) → Port 80 (Pi's IP)
     - Port 443 (external) → Port 443 (Pi's IP)
   - Optionally set a static IP for your Pi

3. **Test local access:**
   - Admin dashboard: `http://192.168.1.100:8080`
   - App server: `http://192.168.1.100:3000`

---

## Part 2: Preparing Your Flutter App

### Step 2.1: Add the Feedback Bridge

**On your development computer (in VS Code):**

1. **Copy the bridge file to your Flutter project**
   ```
   From: Alpha Hoster/flutter-bridge/feedback_bridge.dart
   To:   your-flutter-app/lib/feedback_bridge.dart
   ```

2. **Initialize the bridge in `main.dart`**
   ```dart
   import 'feedback_bridge.dart';

   void main() {
     FeedbackBridge.init();  // Add this line
     runApp(MyApp());
   }
   ```

3. **Add route tracking (choose one method):**

   **Option A: Using NavigatorObserver (recommended for basic apps)**
   ```dart
   MaterialApp(
     navigatorObservers: [FeedbackBridge.observer],
     // ... rest of your app
   );
   ```

   **Option B: Using GoRouter**
   ```dart
   final router = GoRouter(
     observers: [FeedbackBridge.observer],
     routes: [...],
   );
   ```

   **Option C: Manual reporting (for custom navigation)**
   ```dart
   // Call this whenever the screen changes
   FeedbackBridge.reportScreen('SettingsScreen');
   ```

4. **Optional: Add click tracking**
   ```dart
   // Enable in init
   FeedbackBridge.init(enableClickTracking: true);

   // Wrap buttons you want to track
   TrackedButton(
     label: 'Save Settings',
     child: ElevatedButton(
       onPressed: saveSettings,
       child: Text('Save'),
     ),
   )
   ```

### Step 2.2: Build for Web

1. **Ensure Flutter web is enabled**
   ```bash
   flutter config --enable-web
   ```

2. **Build the web version**
   ```bash
   cd your-flutter-app
   flutter build web --release
   ```

3. **Verify the build**
   - Check that `build/web/` directory exists
   - It should contain `index.html`, `main.dart.js`, etc.

### Step 2.3: Push to GitHub

1. **Create a new GitHub repository** (if needed)
   - Go to github.com and create a new repo
   - Make it **public** (required for deployment)

2. **Initialize and push**
   ```bash
   cd your-flutter-app
   git init
   git add .
   git commit -m "Initial commit with web build"
   git branch -M main
   git remote add origin https://github.com/YOUR_USERNAME/your-flutter-app.git
   git push -u origin main
   ```

   **Important:** Make sure `build/web/` is NOT in `.gitignore`

---

## Part 3: Deploying Your App

### Option A: Local Testing (No DNS Required)

**Best for:** Testing the wrapper and feedback system before going public.

1. **Transfer the build to your Pi**

   **Method 1: Using SCP**
   ```bash
   # From your development computer
   scp -r your-flutter-app/build/web/ pi@192.168.1.100:/tmp/myapp-web/
   ```

   **Method 2: Using a USB drive**
   - Copy `build/web/` to USB
   - Mount USB on Pi and copy files

2. **SSH to your Pi and deploy**
   ```bash
   ssh pi@192.168.1.100
   sudo deploy-app myapp /tmp/myapp-web --local
   ```

3. **Access your app**
   - From any device on your network: `http://192.168.1.100:3000/myapp/`
   - The app will appear in the phone simulator with the feedback form

### Option B: Production Deployment (Public URL)

**Best for:** Sharing with external testers.

1. **Configure DNS for your domain**
   - Log into your domain registrar (GoDaddy, Namecheap, Cloudflare, etc.)
   - Add an A record:
     - **Name:** `myapp` (or whatever subdomain you want)
     - **Type:** A
     - **Value:** Your public IP address
     - **TTL:** 300 (or lowest available)

   **Finding your public IP:**
   ```bash
   # On your Pi
   curl ifconfig.me
   ```

2. **Wait for DNS propagation** (usually 5-30 minutes)

   Test with:
   ```bash
   ping myapp.yourdomain.com
   # Should resolve to your public IP
   ```

3. **Deploy from GitHub**
   ```bash
   # SSH to your Pi
   ssh pi@192.168.1.100

   # Deploy
   sudo deploy-app myapp https://github.com/YOUR_USERNAME/your-flutter-app
   ```

4. **Caddy will automatically:**
   - Obtain SSL certificate from Let's Encrypt
   - Configure HTTPS
   - Set up routing

5. **Access your app**
   - Public URL: `https://myapp.yourdomain.com`
   - Admin (local only): `http://192.168.1.100:8080`

---

## Part 4: Managing Deployed Apps

### List All Apps
```bash
list-apps
```

### Update an App
```bash
# First, push updated code to GitHub
# Then on Pi:
sudo deploy-app myapp https://github.com/YOUR_USERNAME/your-flutter-app
```

### Remove an App
```bash
# Keep feedback data (archived)
sudo remove-app myapp --keep-feedback

# Delete everything
sudo remove-app myapp
```

### View Logs
```bash
# Feedback service logs
sudo journalctl -u feedback-host -f

# Caddy logs
sudo journalctl -u caddy -f
```

### Restart Services
```bash
sudo systemctl restart feedback-host
sudo systemctl restart caddy
```

---

## Part 5: Reviewing Feedback

### Access Admin Dashboard

From any device on your **local network**:
```
http://192.168.1.100:8080
```

The dashboard allows you to:
- Select an app from the sidebar
- View all feedback with screen names and timestamps
- See click trails for each feedback entry
- Filter by screen name
- Sort by date or screen
- Export to CSV or JSON
- Reset (delete) all feedback for an app

### Export Feedback

**From the dashboard:**
- Click "Export CSV" or "Export JSON"
- File will download automatically

**Via command line:**
```bash
# JSON
curl http://localhost:8080/api/myapp/feedback > feedback.json

# CSV
curl http://localhost:8080/api/myapp/feedback/export/csv > feedback.csv
```

---

## Troubleshooting

### App not loading in iframe
- Check browser console for errors
- Ensure your Flutter app doesn't set restrictive headers
- Verify the app builds correctly: `flutter build web`

### SSL certificate not provisioning
1. Verify DNS is pointing to your Pi's public IP
2. Ensure ports 80 and 443 are forwarded
3. Check Caddy logs: `sudo journalctl -u caddy -f`
4. Try restarting Caddy: `sudo systemctl restart caddy`

### Screen not being detected
- Verify `FeedbackBridge.init()` is called in `main()`
- Check that observer is added to your navigator
- For named routes, ensure routes have names:
  ```dart
  MaterialPageRoute(
    settings: RouteSettings(name: 'SettingsScreen'),
    builder: (context) => SettingsScreen(),
  )
  ```

### Feedback not saving
1. Check service status: `sudo systemctl status feedback-host`
2. Check logs: `sudo journalctl -u feedback-host -f`
3. Verify app directory exists: `ls /opt/app-feedback-host/apps/`

### Can't access admin dashboard
- Must be on same local network as Pi
- Check firewall: `sudo ufw status`
- Verify service is running: `sudo systemctl status feedback-host`

---

## Quick Reference

| Task | Command |
|------|---------|
| Deploy (local) | `sudo deploy-app myapp /path/to/build --local` |
| Deploy (production) | `sudo deploy-app myapp https://github.com/user/repo` |
| Remove app | `sudo remove-app myapp` |
| List apps | `list-apps` |
| View logs | `sudo journalctl -u feedback-host -f` |
| Restart services | `sudo systemctl restart feedback-host caddy` |
| Admin dashboard | `http://<pi-ip>:8080` |
| Local testing URL | `http://<pi-ip>:3000/<appname>/` |

---

## Checklist for New App Deployment

- [ ] Add `feedback_bridge.dart` to Flutter project
- [ ] Initialize bridge in `main.dart`
- [ ] Add navigator observer or manual route reporting
- [ ] Build web: `flutter build web`
- [ ] Push to public GitHub repo
- [ ] Configure DNS (for production) or skip (for local)
- [ ] Run `deploy-app` on Pi
- [ ] Test feedback submission
- [ ] Share URL with testers
