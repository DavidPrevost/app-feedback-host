#!/bin/bash
#
# App Feedback Host - Initial Setup Script
# Run this once on your Raspberry Pi to set up the environment
#

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}================================${NC}"
echo -e "${GREEN}App Feedback Host Setup${NC}"
echo -e "${GREEN}================================${NC}"
echo

# Configuration
INSTALL_DIR="/opt/app-feedback-host"
SERVICE_USER="feedback-host"
ADMIN_EMAIL="${1:-admin@example.com}"
DOMAIN="${2:-example.com}"

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Please run as root (sudo ./setup.sh)${NC}"
    exit 1
fi

echo -e "${YELLOW}Configuration:${NC}"
echo "  Install directory: $INSTALL_DIR"
echo "  Admin email: $ADMIN_EMAIL"
echo "  Domain: $DOMAIN"
echo
read -p "Continue? (y/n) " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    exit 1
fi

# Update system
echo -e "\n${GREEN}Updating system packages...${NC}"
apt-get update
apt-get upgrade -y

# Install dependencies
echo -e "\n${GREEN}Installing dependencies...${NC}"
apt-get install -y \
    curl \
    git \
    wget \
    debian-keyring \
    debian-archive-keyring \
    apt-transport-https

# Install Caddy
echo -e "\n${GREEN}Installing Caddy...${NC}"
if ! command -v caddy &> /dev/null; then
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | tee /etc/apt/sources.list.d/caddy-stable.list
    apt-get update
    apt-get install -y caddy
    echo -e "${GREEN}Caddy installed successfully${NC}"
else
    echo -e "${YELLOW}Caddy already installed${NC}"
fi

# Install Go
echo -e "\n${GREEN}Installing Go...${NC}"
if ! command -v go &> /dev/null; then
    # Download and install Go for ARM
    GO_VERSION="1.21.5"
    wget -q "https://go.dev/dl/go${GO_VERSION}.linux-arm64.tar.gz" -O /tmp/go.tar.gz
    rm -rf /usr/local/go
    tar -C /usr/local -xzf /tmp/go.tar.gz
    rm /tmp/go.tar.gz

    # Add to PATH
    echo 'export PATH=$PATH:/usr/local/go/bin' >> /etc/profile
    export PATH=$PATH:/usr/local/go/bin

    echo -e "${GREEN}Go ${GO_VERSION} installed successfully${NC}"
else
    echo -e "${YELLOW}Go already installed: $(go version)${NC}"
fi

# Create service user
echo -e "\n${GREEN}Creating service user...${NC}"
if ! id "$SERVICE_USER" &>/dev/null; then
    useradd --system --no-create-home --shell /bin/false $SERVICE_USER
    echo -e "${GREEN}User $SERVICE_USER created${NC}"
else
    echo -e "${YELLOW}User $SERVICE_USER already exists${NC}"
fi

# Create directory structure
echo -e "\n${GREEN}Creating directory structure...${NC}"
mkdir -p $INSTALL_DIR/{apps,templates,service/admin,caddy,scripts,flutter-bridge}

# Copy files from current directory
echo -e "\n${GREEN}Copying application files...${NC}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cp -r "$SCRIPT_DIR/service/"* $INSTALL_DIR/service/
cp -r "$SCRIPT_DIR/templates/"* $INSTALL_DIR/templates/
cp -r "$SCRIPT_DIR/caddy/"* $INSTALL_DIR/caddy/
cp -r "$SCRIPT_DIR/scripts/"* $INSTALL_DIR/scripts/
cp -r "$SCRIPT_DIR/flutter-bridge/"* $INSTALL_DIR/flutter-bridge/

# Build Go service
echo -e "\n${GREEN}Building feedback service...${NC}"
cd $INSTALL_DIR/service
export PATH=$PATH:/usr/local/go/bin
go mod download
go build -o feedback-host main.go
echo -e "${GREEN}Service built successfully${NC}"

# Set permissions
echo -e "\n${GREEN}Setting permissions...${NC}"
chown -R $SERVICE_USER:$SERVICE_USER $INSTALL_DIR
chmod +x $INSTALL_DIR/scripts/*.sh
chmod +x $INSTALL_DIR/service/feedback-host

# Create systemd service for feedback-host
echo -e "\n${GREEN}Creating systemd service...${NC}"
cat > /etc/systemd/system/feedback-host.service << EOF
[Unit]
Description=App Feedback Host Service
After=network.target

[Service]
Type=simple
User=$SERVICE_USER
Group=$SERVICE_USER
WorkingDirectory=$INSTALL_DIR
Environment="APPS_DIR=$INSTALL_DIR/apps"
Environment="TEMPLATES_DIR=$INSTALL_DIR/templates"
Environment="ADMIN_DIR=$INSTALL_DIR/service/admin"
ExecStart=$INSTALL_DIR/service/feedback-host
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

# Generate initial Caddyfile
echo -e "\n${GREEN}Generating Caddyfile...${NC}"
cat > $INSTALL_DIR/caddy/Caddyfile << EOF
{
    admin off
    email $ADMIN_EMAIL
}

# No apps deployed yet
# Run deploy-app.sh to add an app
EOF

# Link Caddyfile
ln -sf $INSTALL_DIR/caddy/Caddyfile /etc/caddy/Caddyfile

# Save configuration
cat > $INSTALL_DIR/config.env << EOF
ADMIN_EMAIL=$ADMIN_EMAIL
DOMAIN=$DOMAIN
INSTALL_DIR=$INSTALL_DIR
EOF

# Enable and start services
echo -e "\n${GREEN}Starting services...${NC}"
systemctl daemon-reload
systemctl enable feedback-host
systemctl start feedback-host
systemctl restart caddy

# Configure firewall
echo -e "\n${GREEN}Configuring firewall...${NC}"
if command -v ufw &> /dev/null; then
    ufw allow 80/tcp   # HTTP
    ufw allow 443/tcp  # HTTPS
    ufw allow 3000/tcp # Local app server (LAN only)
    ufw allow 8080/tcp # Admin dashboard (LAN only)
    echo -e "${GREEN}Firewall rules added${NC}"
else
    echo -e "${YELLOW}UFW not found - please configure firewall manually${NC}"
fi

# Create convenience scripts in /usr/local/bin
echo -e "\n${GREEN}Creating command shortcuts...${NC}"
ln -sf $INSTALL_DIR/scripts/deploy-app.sh /usr/local/bin/deploy-app
ln -sf $INSTALL_DIR/scripts/remove-app.sh /usr/local/bin/remove-app
ln -sf $INSTALL_DIR/scripts/list-apps.sh /usr/local/bin/list-apps

echo
echo -e "${GREEN}================================${NC}"
echo -e "${GREEN}Setup Complete!${NC}"
echo -e "${GREEN}================================${NC}"
echo
echo "Next steps:"
echo "  1. Deploy an app: deploy-app myapp https://github.com/user/repo"
echo "  2. View admin dashboard: http://$(hostname -I | awk '{print $1}'):8080"
echo "  3. For local testing: http://$(hostname -I | awk '{print $1}'):3000/appname"
echo
echo "Logs:"
echo "  - Feedback service: journalctl -u feedback-host -f"
echo "  - Caddy: journalctl -u caddy -f"
echo
