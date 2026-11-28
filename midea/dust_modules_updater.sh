#!/bin/sh

FIRMWARE_SRC_DIR="/firmwares"
OTA_DEST_DIR="/userdata/ota_firmwares"
VERSION_LOG_DIR="/userdata/logs/version"


check_and_update() {
    local firmware_filename="$1"
    local version_log_filename="$2"

    local source_firmware_file="${FIRMWARE_SRC_DIR}/${firmware_filename}"
    local source_meta_file="${source_firmware_file}.meta"
    local current_version_file="${VERSION_LOG_DIR}/${version_log_filename}"
    local ota_destination_file="${OTA_DEST_DIR}/${firmware_filename}"

    # 1. Check if the new firmware file exists.
    if [ ! -f "$source_firmware_file" ]; then
        return
    fi

    echo "Found potential update: ${firmware_filename}"

    # 2. Wait for the current version file to exist, retrying every 5s.
    while [ ! -f "$current_version_file" ]; do
        echo "Version file '${current_version_file}' not found for ${firmware_filename}. Waiting 5 seconds..."
        sleep 5
    done
    
    # 3. Check if the .meta file exists.
    if [ ! -f "$source_meta_file" ]; then
        echo "ERROR: Meta file '${source_meta_file}' not found for update. Skipping."
        return
    fi

    # 4. Read the FIRST LINE of each file, then use 'echo' to trim whitespace.
    local current_version_raw=$(head -n 1 "$current_version_file")
    local current_version=$(echo $current_version_raw)
    
    local new_version_raw=$(head -n 1 "$source_meta_file")
    local new_version=$(echo $new_version_raw)

    echo "  - Current Version: [${current_version}]"
    echo "  - New Version:     [${new_version}]"

    # 5. Compare versions. If they don't match, copy and exit.
    if [ "$current_version" != "$new_version" ]; then
        echo "Version mismatch. Staging for OTA update..."
        
        mkdir -p "$OTA_DEST_DIR"
        
        cp "$source_firmware_file" "$ota_destination_file"
        
        if [ $? -eq 0 ]; then
            echo "Successfully copied '${source_firmware_file}' to '${ota_destination_file}'."
            echo "Exiting script to allow OTA process to take over."
            exit 0
        else
            echo "ERROR: Failed to copy firmware. Please check permissions and disk space."
            exit 1
        fi
    else
        echo "Versions match. No update needed for this component."
    fi
    
    echo "----------------------------------------"
}

# --- Main Execution ---

echo "Starting firmware update check..."
echo "========================================"

# Check for updates in the specific priority order. The script exits after the first one.
# The script gracefully skips checks for components not present on a given model.

check_and_update "station_x9.bin"      "current_X9_station_version"
check_and_update "ble_module_x9.bin"   "current_ble_module_version"
check_and_update "image.bin"           "current_mcu_version"
check_and_update "image_imu.bin"       "current_imu_version"


echo "========================================"
echo "Firmware check complete. No new updates staged."

exit 0
