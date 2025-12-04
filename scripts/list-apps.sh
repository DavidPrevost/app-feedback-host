#!/bin/bash
#
# App Feedback Host - List Apps Script
# Shows all deployed apps and their status
#

# Colors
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

echo -e "${GREEN}================================${NC}"
echo -e "${GREEN}Deployed Apps${NC}"
echo -e "${GREEN}================================${NC}"
echo

# Check if any apps exist
if [ ! -d "$APPS_DIR" ] || [ -z "$(ls -A "$APPS_DIR" 2>/dev/null)" ]; then
    echo "No apps deployed yet."
    echo
    echo "Deploy an app with:"
    echo "  deploy-app myapp https://github.com/user/repo"
    exit 0
fi

# List all apps
for app_dir in "$APPS_DIR"/*/; do
    [ -d "$app_dir" ] || continue

    app_name=$(basename "$app_dir")
    config_file="$app_dir/config.json"
    feedback_file="$app_dir/feedback.json"

    echo -e "${BLUE}$app_name${NC}"

    # Show mode
    if [ -f "$config_file" ]; then
        is_local=$(grep -o '"localMode": *true' "$config_file" 2>/dev/null || echo "")
        domain=$(grep -o '"domain": *"[^"]*"' "$config_file" 2>/dev/null | cut -d'"' -f4 || echo "unknown")
        created=$(grep -o '"created": *"[^"]*"' "$config_file" 2>/dev/null | cut -d'"' -f4 || echo "unknown")

        if [ -n "$is_local" ]; then
            echo -e "  Mode:     ${YELLOW}Local (HTTP only)${NC}"
            echo "  URL:      http://$(hostname -I | awk '{print $1}'):3000/$app_name/"
        else
            echo -e "  Mode:     ${GREEN}Production (HTTPS)${NC}"
            echo "  Domain:   https://$domain"
        fi
        echo "  Created:  $created"
    fi

    # Show feedback count
    if [ -f "$feedback_file" ]; then
        # Count feedback entries (count opening braces that start feedback objects)
        count=$(grep -o '"id"' "$feedback_file" 2>/dev/null | wc -l || echo "0")
        echo "  Feedback: $count items"
    else
        echo "  Feedback: 0 items"
    fi

    echo
done

echo -e "${GREEN}================================${NC}"
echo
echo "Commands:"
echo "  deploy-app <name> <url>     Deploy a new app"
echo "  remove-app <name>           Remove an app"
echo "  Admin dashboard:            http://$(hostname -I | awk '{print $1}'):8080"
