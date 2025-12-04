#!/bin/bash
#
# App Feedback Host - Update Caddy Configuration
# Regenerates Caddyfile based on deployed apps
#

set -e

# Load configuration
INSTALL_DIR="/opt/app-feedback-host"
if [ -f "$INSTALL_DIR/config.env" ]; then
    source "$INSTALL_DIR/config.env"
fi

APPS_DIR="${APPS_DIR:-$INSTALL_DIR/apps}"
CADDY_FILE="$INSTALL_DIR/caddy/Caddyfile"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
DOMAIN="${DOMAIN:-example.com}"

# Start building Caddyfile
cat > "$CADDY_FILE" << EOF
# Caddy Configuration for App Feedback Host
# Auto-generated: $(date -Iseconds)
# Do not edit directly - run update-caddy.sh to regenerate

{
    admin off
    email $ADMIN_EMAIL
}

EOF

# Find all deployed apps (non-local mode)
for app_dir in "$APPS_DIR"/*/; do
    [ -d "$app_dir" ] || continue

    app_name=$(basename "$app_dir")
    config_file="$app_dir/config.json"

    # Skip if no config
    [ -f "$config_file" ] || continue

    # Check if local mode
    is_local=$(grep -o '"localMode": *true' "$config_file" 2>/dev/null || echo "")
    if [ -n "$is_local" ]; then
        echo "# Skipping $app_name (local mode)" >> "$CADDY_FILE"
        continue
    fi

    # Get domain from config or use default
    app_domain=$(grep -o '"domain": *"[^"]*"' "$config_file" | cut -d'"' -f4 || echo "${app_name}.${DOMAIN}")

    cat >> "$CADDY_FILE" << EOF

# App: $app_name
$app_domain {
    # Serve wrapper at root
    handle / {
        root * $INSTALL_DIR/templates
        rewrite * /wrapper.html
        templates {
            between "{{" "}}"
        }
        file_server
    }

    # Serve templates (CSS, JS, assets)
    handle /templates/* {
        root * $INSTALL_DIR
        file_server
    }

    # Serve Flutter app
    handle /$app_name/app/* {
        root * $APPS_DIR/$app_name/web
        uri strip_prefix /$app_name/app
        try_files {path} /index.html
        file_server
    }

    # Feedback API
    handle /api/* {
        reverse_proxy localhost:3000
    }

    # Catch-all for Flutter app assets
    handle /* {
        root * $APPS_DIR/$app_name/web
        try_files {path} /index.html
        file_server
    }
}
EOF

    echo "Added configuration for: $app_domain"
done

# Link to system Caddy config
ln -sf "$CADDY_FILE" /etc/caddy/Caddyfile 2>/dev/null || true

echo "Caddyfile updated: $CADDY_FILE"
