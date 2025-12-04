#!/bin/bash
#
# App Feedback Host - Deploy App Script
# Usage: deploy-app <app-name> <github-url|local-path> [--local]
#

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Load configuration
INSTALL_DIR="/opt/app-feedback-host"
if [ -f "$INSTALL_DIR/config.env" ]; then
    source "$INSTALL_DIR/config.env"
fi

APPS_DIR="${APPS_DIR:-$INSTALL_DIR/apps}"

# Parse arguments
APP_NAME=""
SOURCE=""
LOCAL_MODE=false

while [[ $# -gt 0 ]]; do
    case $1 in
        --local)
            LOCAL_MODE=true
            shift
            ;;
        *)
            if [ -z "$APP_NAME" ]; then
                APP_NAME="$1"
            elif [ -z "$SOURCE" ]; then
                SOURCE="$1"
            fi
            shift
            ;;
    esac
done

# Validate arguments
if [ -z "$APP_NAME" ] || [ -z "$SOURCE" ]; then
    echo -e "${RED}Usage: deploy-app <app-name> <github-url|local-path> [--local]${NC}"
    echo
    echo "Examples:"
    echo "  deploy-app myapp https://github.com/user/myapp-repo"
    echo "  deploy-app myapp /path/to/flutter/build/web --local"
    echo
    echo "Options:"
    echo "  --local    Deploy for local/LAN testing only (HTTP, no Caddy)"
    exit 1
fi

# Validate app name (alphanumeric and hyphens only)
if ! [[ "$APP_NAME" =~ ^[a-z0-9-]+$ ]]; then
    echo -e "${RED}Error: App name must be lowercase alphanumeric with hyphens only${NC}"
    exit 1
fi

echo -e "${GREEN}================================${NC}"
echo -e "${GREEN}Deploying: $APP_NAME${NC}"
echo -e "${GREEN}================================${NC}"
echo

APP_DIR="$APPS_DIR/$APP_NAME"
TEMP_DIR="/tmp/deploy-$APP_NAME-$$"

# Create app directory
mkdir -p "$APP_DIR"

# Determine source type and fetch
if [[ "$SOURCE" == http* ]] || [[ "$SOURCE" == git@* ]]; then
    # GitHub URL
    echo -e "${BLUE}Fetching from GitHub...${NC}"

    # Clone or update
    if [ -d "$TEMP_DIR" ]; then
        rm -rf "$TEMP_DIR"
    fi

    git clone --depth 1 "$SOURCE" "$TEMP_DIR"

    # Look for Flutter web build
    if [ -d "$TEMP_DIR/build/web" ]; then
        echo -e "${GREEN}Found Flutter web build at build/web${NC}"
        cp -r "$TEMP_DIR/build/web/"* "$APP_DIR/web/" 2>/dev/null || mkdir -p "$APP_DIR/web" && cp -r "$TEMP_DIR/build/web/"* "$APP_DIR/web/"
    elif [ -d "$TEMP_DIR/web" ]; then
        echo -e "${GREEN}Found web directory${NC}"
        cp -r "$TEMP_DIR/web/"* "$APP_DIR/web/" 2>/dev/null || mkdir -p "$APP_DIR/web" && cp -r "$TEMP_DIR/web/"* "$APP_DIR/web/"
    else
        echo -e "${RED}Error: No web build found in repository${NC}"
        echo "Expected: build/web/ or web/ directory"
        rm -rf "$TEMP_DIR"
        exit 1
    fi

    rm -rf "$TEMP_DIR"

elif [ -d "$SOURCE" ]; then
    # Local directory
    echo -e "${BLUE}Copying from local path...${NC}"
    mkdir -p "$APP_DIR/web"
    cp -r "$SOURCE/"* "$APP_DIR/web/"
else
    echo -e "${RED}Error: Source not found: $SOURCE${NC}"
    exit 1
fi

# Create app config
echo -e "${BLUE}Creating app configuration...${NC}"
cat > "$APP_DIR/config.json" << EOF
{
    "name": "$APP_NAME",
    "domain": "${APP_NAME}.${DOMAIN:-example.com}",
    "created": "$(date -Iseconds)",
    "localMode": $LOCAL_MODE
}
EOF

# Initialize empty feedback file if it doesn't exist
if [ ! -f "$APP_DIR/feedback.json" ]; then
    echo "[]" > "$APP_DIR/feedback.json"
fi

# Set permissions
chown -R feedback-host:feedback-host "$APP_DIR" 2>/dev/null || true

if [ "$LOCAL_MODE" = true ]; then
    echo -e "\n${GREEN}================================${NC}"
    echo -e "${GREEN}Local Deployment Complete!${NC}"
    echo -e "${GREEN}================================${NC}"
    echo
    echo -e "Access your app at:"
    echo -e "  ${BLUE}http://$(hostname -I | awk '{print $1}'):3000/$APP_NAME/${NC}"
    echo
    echo -e "Admin dashboard:"
    echo -e "  ${BLUE}http://$(hostname -I | awk '{print $1}'):8080${NC}"
    echo
else
    # Update Caddy configuration
    echo -e "${BLUE}Updating Caddy configuration...${NC}"
    "$INSTALL_DIR/scripts/update-caddy.sh"

    # Reload Caddy
    systemctl reload caddy

    echo -e "\n${GREEN}================================${NC}"
    echo -e "${GREEN}Production Deployment Complete!${NC}"
    echo -e "${GREEN}================================${NC}"
    echo
    echo -e "Your app will be available at:"
    echo -e "  ${BLUE}https://${APP_NAME}.${DOMAIN:-example.com}${NC}"
    echo
    echo -e "Note: Make sure DNS is pointing to this server"
    echo
fi
