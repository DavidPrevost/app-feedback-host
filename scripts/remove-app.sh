#!/bin/bash
#
# App Feedback Host - Remove App Script
# Usage: remove-app <app-name> [--keep-feedback]
#

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Load configuration
INSTALL_DIR="/opt/app-feedback-host"
if [ -f "$INSTALL_DIR/config.env" ]; then
    source "$INSTALL_DIR/config.env"
fi

APPS_DIR="${APPS_DIR:-$INSTALL_DIR/apps}"

# Parse arguments
APP_NAME=""
KEEP_FEEDBACK=false

while [[ $# -gt 0 ]]; do
    case $1 in
        --keep-feedback)
            KEEP_FEEDBACK=true
            shift
            ;;
        *)
            APP_NAME="$1"
            shift
            ;;
    esac
done

# Validate arguments
if [ -z "$APP_NAME" ]; then
    echo -e "${RED}Usage: remove-app <app-name> [--keep-feedback]${NC}"
    echo
    echo "Options:"
    echo "  --keep-feedback    Archive feedback before removing"
    exit 1
fi

APP_DIR="$APPS_DIR/$APP_NAME"

# Check if app exists
if [ ! -d "$APP_DIR" ]; then
    echo -e "${RED}Error: App not found: $APP_NAME${NC}"
    exit 1
fi

echo -e "${YELLOW}================================${NC}"
echo -e "${YELLOW}Removing: $APP_NAME${NC}"
echo -e "${YELLOW}================================${NC}"
echo

# Confirm
read -p "Are you sure you want to remove '$APP_NAME'? (y/n) " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Cancelled."
    exit 0
fi

# Archive feedback if requested
if [ "$KEEP_FEEDBACK" = true ] && [ -f "$APP_DIR/feedback.json" ]; then
    ARCHIVE_DIR="$INSTALL_DIR/archive"
    mkdir -p "$ARCHIVE_DIR"
    ARCHIVE_FILE="$ARCHIVE_DIR/${APP_NAME}-feedback-$(date +%Y%m%d-%H%M%S).json"
    cp "$APP_DIR/feedback.json" "$ARCHIVE_FILE"
    echo -e "${GREEN}Feedback archived to: $ARCHIVE_FILE${NC}"
fi

# Remove app directory
echo -e "Removing app directory..."
rm -rf "$APP_DIR"

# Update Caddy configuration
echo -e "Updating Caddy configuration..."
"$INSTALL_DIR/scripts/update-caddy.sh"

# Reload Caddy
systemctl reload caddy 2>/dev/null || true

echo
echo -e "${GREEN}================================${NC}"
echo -e "${GREEN}App removed successfully${NC}"
echo -e "${GREEN}================================${NC}"
