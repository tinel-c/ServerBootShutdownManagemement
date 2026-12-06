#!/bin/bash
#
# Update script for Dell & HP Server Management System
# This script updates the system while preserving all configuration files
#

set -e  # Exit on error

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/install/common.sh
source "$SCRIPT_DIR/scripts/install/common.sh"

echo ""
echo "========================================"
echo "  Server Management System - UPDATE"
echo "========================================"
echo ""

require_root "$0"
require_install_dir

print_info "This script will update the system while preserving your configuration."
print_warn "Press Ctrl+C to cancel, or Enter to continue..."
read

# Step 1: Stop services
print_step "Step 1: Stopping services..."
systemctl stop mqtt-boot-listener.service \
               mqtt-shutdown-listener.service \
               status-publisher.service \
               health-monitor.service \
               camera-ping-watchdog.service \
               victron-mqtt-publisher.service \
               victron-solar-forecast-publisher.service \
               huawei-mqtt-publisher.service \
               grundfos-scala1-mqtt-publisher.service \
               whatsapp-cloud-bridge.service || true
sleep 1
print_info "Services stopped."

# Step 2: Backup configuration files
print_step "Step 2: Backing up configuration files..."
BACKUP_DIR="/tmp/server_management_config_backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP_DIR"

if [ -f "$INSTALL_DIR/config/.env" ]; then
    cp "$INSTALL_DIR/config/.env" "$BACKUP_DIR/.env"
    print_info "✓ Backed up .env"
else
    print_warn "No existing .env file found"
fi

if [ -f "$INSTALL_DIR/config/mqtt_config.yaml" ]; then
    cp "$INSTALL_DIR/config/mqtt_config.yaml" "$BACKUP_DIR/mqtt_config.yaml"
    print_info "✓ Backed up mqtt_config.yaml"
fi

if [ -f "$INSTALL_DIR/config/server_config.yaml" ]; then
    cp "$INSTALL_DIR/config/server_config.yaml" "$BACKUP_DIR/server_config.yaml"
    print_info "✓ Backed up server_config.yaml"
fi

if [ -f "$INSTALL_DIR/device/victron-multiplus-ii/config/.env" ]; then
    mkdir -p "$BACKUP_DIR/victron"
    cp "$INSTALL_DIR/device/victron-multiplus-ii/config/.env" "$BACKUP_DIR/victron/.env"
    print_info "✓ Backed up Victron .env"
fi

if [ -f "$INSTALL_DIR/device/huawei-inverter/config/.env" ]; then
    mkdir -p "$BACKUP_DIR/huawei"
    cp "$INSTALL_DIR/device/huawei-inverter/config/.env" "$BACKUP_DIR/huawei/.env"
    print_info "✓ Backed up Huawei .env"
fi

if [ -f "$INSTALL_DIR/device/grundfos-scala1/config/.env" ]; then
    mkdir -p "$BACKUP_DIR/grundfos"
    cp "$INSTALL_DIR/device/grundfos-scala1/config/.env" "$BACKUP_DIR/grundfos/.env"
    print_info "✓ Backed up Grundfos SCALA1 .env"
fi

if [ -f "$INSTALL_DIR/config/tuya_devices.json" ]; then
    cp "$INSTALL_DIR/config/tuya_devices.json" "$BACKUP_DIR/tuya_devices.json"
    chmod 600 "$BACKUP_DIR/tuya_devices.json"
    print_info "✓ Backed up config/tuya_devices.json"
fi

print_info "Configuration backed up to: $BACKUP_DIR"

# Step 3: Update Python scripts
print_step "Step 3: Updating Python scripts..."
cp -r "$SCRIPT_DIR/scripts/"* "$INSTALL_DIR/scripts/"
print_info "✓ Python scripts updated"
if [ -d "$SCRIPT_DIR/docs" ]; then
    mkdir -p "$INSTALL_DIR/docs"
    cp -r "$SCRIPT_DIR/docs/"* "$INSTALL_DIR/docs/"
    print_info "✓ Docs updated"
fi
# Step 3b: Update device integrations (Victron, Huawei, …)
print_step "Step 3b: Updating device integrations..."
mkdir -p "$INSTALL_DIR/device"
if [ -d "$SCRIPT_DIR/device/victron-multiplus-ii" ]; then
    cp -r "$SCRIPT_DIR/device/victron-multiplus-ii" "$INSTALL_DIR/device/"
    print_info "✓ Victron MultiPlus-II integration updated"
fi
if [ -d "$SCRIPT_DIR/device/huawei-inverter" ]; then
    cp -r "$SCRIPT_DIR/device/huawei-inverter" "$INSTALL_DIR/device/"
    print_info "✓ Huawei SUN2000 integration updated"
fi
if [ -d "$SCRIPT_DIR/device/grundfos-scala1" ]; then
    cp -r "$SCRIPT_DIR/device/grundfos-scala1" "$INSTALL_DIR/device/"
    print_info "✓ Grundfos SCALA1 integration updated"
fi
if [ -d "$SCRIPT_DIR/device/energy-consumers" ]; then
    if [ -f "$INSTALL_DIR/device/energy-consumers/config/consumers_registry.yaml" ]; then
        cp "$INSTALL_DIR/device/energy-consumers/config/consumers_registry.yaml" \
           "$BACKUP_DIR/energy-consumers-registry.yaml"
    fi
    cp -r "$SCRIPT_DIR/device/energy-consumers" "$INSTALL_DIR/device/"
    if [ -f "$BACKUP_DIR/energy-consumers-registry.yaml" ]; then
        cp "$BACKUP_DIR/energy-consumers-registry.yaml" \
           "$INSTALL_DIR/device/energy-consumers/config/consumers_registry.yaml"
        print_info "✓ Preserved energy consumers registry"
    fi
    print_info "✓ Energy consumers integration updated"
fi
cp "$SCRIPT_DIR/install_victron_service.sh" "$SCRIPT_DIR/install_huawei_service.sh" \
   "$SCRIPT_DIR/install_grundfos_service.sh" "$SCRIPT_DIR/install_energy_consumers_service.sh" \
   "$SCRIPT_DIR/install_whatsapp_bridge_service.sh" \
   "$INSTALL_DIR/" 2>/dev/null || true
cp -r "$SCRIPT_DIR/scripts/install" "$INSTALL_DIR/scripts/" 2>/dev/null || true
if [ -f "$SCRIPT_DIR/config/tuya_roles.yaml" ]; then
    cp "$SCRIPT_DIR/config/tuya_roles.yaml" "$INSTALL_DIR/config/tuya_roles.yaml"
    print_info "✓ Updated config/tuya_roles.yaml"
fi

# Step 4: Update systemd service files
print_step "Step 4: Updating systemd services..."
mkdir -p "$INSTALL_DIR/systemd"
cp "$SCRIPT_DIR/systemd/"*.service "$INSTALL_DIR/systemd/" 2>/dev/null || true
cp "$SCRIPT_DIR/systemd/"*.timer "$INSTALL_DIR/systemd/" 2>/dev/null || true
cp "$SCRIPT_DIR/systemd/"*.service /etc/systemd/system/
cp "$SCRIPT_DIR/systemd/"*.timer /etc/systemd/system/ 2>/dev/null || true
systemctl daemon-reload
print_info "✓ Systemd services updated"

# Step 5: Update dependencies
print_step "Step 5: Updating Python dependencies..."
source "$INSTALL_DIR/venv/bin/activate"
pip install --upgrade pip
pip install -r "$SCRIPT_DIR/requirements.txt" --upgrade
print_info "✓ Dependencies updated"

# Step 6: Restore configuration files
print_step "Step 6: Restoring configuration files..."

if [ -f "$BACKUP_DIR/.env" ]; then
    cp "$BACKUP_DIR/.env" "$INSTALL_DIR/config/.env"
    chmod 600 "$INSTALL_DIR/config/.env"
    print_info "✓ Restored .env"
fi

if [ -f "$BACKUP_DIR/mqtt_config.yaml" ]; then
    # Check if there are new fields in the template
    if [ -f "$SCRIPT_DIR/config/mqtt_config.yaml" ]; then
        print_warn "New mqtt_config.yaml template available. Your existing config has been preserved."
        print_warn "Compare with: $SCRIPT_DIR/config/mqtt_config.yaml"
    fi
    cp "$BACKUP_DIR/mqtt_config.yaml" "$INSTALL_DIR/config/mqtt_config.yaml"
    print_info "✓ Restored mqtt_config.yaml"
fi

if [ -f "$BACKUP_DIR/server_config.yaml" ]; then
    # Check if there are new fields in the template
    if [ -f "$SCRIPT_DIR/config/server_config.yaml" ]; then
        print_warn "New server_config.yaml template available. Your existing config has been preserved."
        print_warn "Compare with: $SCRIPT_DIR/config/server_config.yaml"
        if grep -q 'media_server' "$SCRIPT_DIR/config/server_config.yaml" 2>/dev/null && \
           ! grep -q 'media_server' "$BACKUP_DIR/server_config.yaml" 2>/dev/null; then
            print_warn "Template adds media_server — merge into $INSTALL_DIR/config/server_config.yaml if using media server"
        fi
    fi
    cp "$BACKUP_DIR/server_config.yaml" "$INSTALL_DIR/config/server_config.yaml"
    print_info "✓ Restored server_config.yaml"
fi

if [ -f "$BACKUP_DIR/tuya_devices.json" ]; then
    cp "$BACKUP_DIR/tuya_devices.json" "$INSTALL_DIR/config/tuya_devices.json"
    chmod 600 "$INSTALL_DIR/config/tuya_devices.json"
    print_info "✓ Restored config/tuya_devices.json"
fi

if [ -f "$BACKUP_DIR/victron/.env" ]; then
    mkdir -p "$INSTALL_DIR/device/victron-multiplus-ii/config"
    cp "$BACKUP_DIR/victron/.env" "$INSTALL_DIR/device/victron-multiplus-ii/config/.env"
    chmod 600 "$INSTALL_DIR/device/victron-multiplus-ii/config/.env"
    print_info "✓ Restored Victron .env"
elif [ ! -f "$INSTALL_DIR/device/victron-multiplus-ii/config/.env" ]; then
    if [ -f "$INSTALL_DIR/device/victron-multiplus-ii/config/.env.example" ]; then
        mkdir -p "$INSTALL_DIR/device/victron-multiplus-ii/config"
        cp "$INSTALL_DIR/device/victron-multiplus-ii/config/.env.example" \
           "$INSTALL_DIR/device/victron-multiplus-ii/config/.env"
        print_warn "Created Victron .env from template — edit Cerbo GX settings before starting service"
    fi
fi

if [ -f "$BACKUP_DIR/huawei/.env" ]; then
    mkdir -p "$INSTALL_DIR/device/huawei-inverter/config"
    cp "$BACKUP_DIR/huawei/.env" "$INSTALL_DIR/device/huawei-inverter/config/.env"
    chmod 600 "$INSTALL_DIR/device/huawei-inverter/config/.env"
    print_info "✓ Restored Huawei .env"
elif [ ! -f "$INSTALL_DIR/device/huawei-inverter/config/.env" ]; then
    if [ -f "$INSTALL_DIR/device/huawei-inverter/config/.env.example" ]; then
        mkdir -p "$INSTALL_DIR/device/huawei-inverter/config"
        cp "$INSTALL_DIR/device/huawei-inverter/config/.env.example" \
           "$INSTALL_DIR/device/huawei-inverter/config/.env"
        print_warn "Created Huawei .env from template — edit inverter/WiFi settings before starting service"
    fi
fi

if [ -f "$BACKUP_DIR/grundfos/.env" ]; then
    mkdir -p "$INSTALL_DIR/device/grundfos-scala1/config"
    cp "$BACKUP_DIR/grundfos/.env" "$INSTALL_DIR/device/grundfos-scala1/config/.env"
    chmod 600 "$INSTALL_DIR/device/grundfos-scala1/config/.env"
    print_info "✓ Restored Grundfos SCALA1 .env"
elif [ ! -f "$INSTALL_DIR/device/grundfos-scala1/config/.env" ]; then
    if [ -f "$INSTALL_DIR/device/grundfos-scala1/config/.env.example" ]; then
        mkdir -p "$INSTALL_DIR/device/grundfos-scala1/config"
        cp "$INSTALL_DIR/device/grundfos-scala1/config/.env.example" \
           "$INSTALL_DIR/device/grundfos-scala1/config/.env"
        print_warn "Created Grundfos .env from template — edit SCALA1_BLE_ADDRESS before starting service"
    fi
fi

print_info "Configuration restored successfully!"

# Step 7: Set permissions
print_step "Step 7: Setting permissions..."
chmod_runtime_scripts "$INSTALL_DIR"
chmod 600 "$INSTALL_DIR/config/.env"
if [ -f "$INSTALL_DIR/device/victron-multiplus-ii/config/.env" ]; then
    chmod 600 "$INSTALL_DIR/device/victron-multiplus-ii/config/.env"
fi
if [ -f "$INSTALL_DIR/device/huawei-inverter/config/.env" ]; then
    chmod 600 "$INSTALL_DIR/device/huawei-inverter/config/.env"
fi
if [ -f "$INSTALL_DIR/device/grundfos-scala1/config/.env" ]; then
    chmod 600 "$INSTALL_DIR/device/grundfos-scala1/config/.env"
fi
print_info "✓ Permissions set"

# Step 8: Restart services
print_step "Step 8: Restarting services..."
systemctl restart mqtt-boot-listener.service
systemctl restart mqtt-shutdown-listener.service
systemctl restart status-publisher.service
systemctl restart health-monitor.service || true
systemctl disable --now tapo-monitor.service 2>/dev/null || true
systemctl enable camera-ping-watchdog.service 2>/dev/null || true
systemctl restart camera-ping-watchdog.service || true
if [[ -f "$INSTALL_DIR/systemd/host-metrics-publisher.service" ]]; then
    if [[ -x "$INSTALL_DIR/install_host_metrics_service.sh" ]]; then
        bash "$INSTALL_DIR/install_host_metrics_service.sh" || print_warn "host-metrics-publisher install failed"
    else
        systemctl enable host-metrics-publisher.service 2>/dev/null || true
        systemctl restart host-metrics-publisher.service || true
    fi
fi
# Root-disk cleanup timer (logs live on /data — see docs/developer/SERVER_DISK.md)
if [[ -f /etc/systemd/system/cleanup-root-disk.timer ]]; then
    systemctl enable cleanup-root-disk.timer 2>/dev/null || true
    systemctl start cleanup-root-disk.timer 2>/dev/null || true
fi
if [[ -x "$INSTALL_DIR/scripts/server/setup_data_drive_logs.sh" ]] && mountpoint -q /data 2>/dev/null; then
    bash "$INSTALL_DIR/scripts/server/setup_data_drive_logs.sh" || print_warn "setup_data_drive_logs.sh reported errors"
fi
if [[ -x "$INSTALL_DIR/scripts/server/cleanup_root_disk.sh" ]]; then
    bash "$INSTALL_DIR/scripts/server/cleanup_root_disk.sh" || print_warn "cleanup_root_disk.sh exited non-zero (disk may still be high)"
fi
if [ -f "$INSTALL_DIR/device/victron-multiplus-ii/config/.env" ]; then
    systemctl enable victron-mqtt-publisher.service || true
    systemctl enable victron-solar-forecast-publisher.service || true
    systemctl restart victron-mqtt-publisher.service || true
    systemctl restart victron-solar-forecast-publisher.service || true
else
    print_warn "Victron .env missing — victron services not started"
fi
if [ -f "$INSTALL_DIR/device/huawei-inverter/config/.env" ]; then
    systemctl enable huawei-mqtt-publisher.service || true
    systemctl restart huawei-mqtt-publisher.service || true
else
    print_warn "Huawei .env missing — huawei-mqtt-publisher.service not started"
fi
if [ -f "$INSTALL_DIR/device/grundfos-scala1/config/.env" ]; then
    systemctl enable grundfos-scala1-mqtt-publisher.service || true
    systemctl restart grundfos-scala1-mqtt-publisher.service || true
else
    print_warn "Grundfos .env missing — grundfos-scala1-mqtt-publisher.service not started"
fi
if [ -f "$INSTALL_DIR/config/tuya_devices.json" ] && \
   [ -f "$INSTALL_DIR/device/energy-consumers/config/consumers_registry.yaml" ]; then
    if [ -x "$INSTALL_DIR/install_energy_consumers_service.sh" ]; then
        bash "$INSTALL_DIR/install_energy_consumers_service.sh" || \
            print_warn "Energy consumers service install failed — see docs/ENERGY_CONSUMER_ADD.md"
    else
        systemctl enable energy-consumers-publisher.service || true
        systemctl restart energy-consumers-publisher.service || true
    fi
else
    print_warn "Tuya registry or consumers_registry.yaml missing — energy-consumers-publisher not started"
fi
# WhatsApp bridge — only if secrets are present (optional)
if [ -f "$INSTALL_DIR/config/.env" ] && \
   grep -q '^WHATSAPP_TOKEN=.\+' "$INSTALL_DIR/config/.env" 2>/dev/null && \
   [ -x "$INSTALL_DIR/install_whatsapp_bridge_service.sh" ]; then
    bash "$INSTALL_DIR/install_whatsapp_bridge_service.sh" || \
        print_warn "WhatsApp bridge install failed — see docs/WHATSAPP_INTERFACE.md"
else
    print_warn "WhatsApp secrets missing — whatsapp-cloud-bridge.service not started (optional)"
fi
print_info "✓ Services restarted"

# Update complete
echo ""
echo "========================================"
print_info "✓ UPDATE COMPLETE!"
echo "========================================"
echo ""
print_info "Configuration backup location: $BACKUP_DIR"
print_info "Your existing configuration has been preserved."
echo ""
print_info "Check service status with:"
echo "  systemctl status mqtt-boot-listener.service"
echo "  systemctl status mqtt-shutdown-listener.service"
echo "  systemctl status status-publisher.service"
echo "  systemctl status health-monitor.service"
echo "  systemctl status camera-ping-watchdog.service"
echo "  systemctl status victron-mqtt-publisher.service"
echo "  systemctl status victron-solar-forecast-publisher.service"
echo "  systemctl status huawei-mqtt-publisher.service"
echo "  systemctl status grundfos-scala1-mqtt-publisher.service"
echo "  systemctl status energy-consumers-publisher.service"
echo "  systemctl status whatsapp-cloud-bridge.service"
echo ""
print_info "View logs with:"
echo "  journalctl -u status-publisher.service -f"
echo "  journalctl -u victron-mqtt-publisher.service -f"
echo "  journalctl -u huawei-mqtt-publisher.service -f"
echo "  journalctl -u grundfos-scala1-mqtt-publisher.service -f"
echo "  journalctl -u whatsapp-cloud-bridge.service -f"
echo ""
print_info "Media server (v3.14.0+, optional):"
echo "  Merge media_server into config/server_config.yaml if missing — compare with repo template"
echo "  Verify MEDIA_SERVER_* and TUYA_ACCESS_* in config/.env"
echo "  bash $INSTALL_DIR/scripts/tuya/tuya_link.sh verify"
echo "  mosquitto_sub -h localhost -t 'media/server/status' -C 1"
echo "  Node-RED flows 30–33: node nodered/live-connection/scripts/deploy-media-ui.mjs (from dev PC)"
echo "  See $INSTALL_DIR/docs/MEDIA_SERVER.md"
echo ""
