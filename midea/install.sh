#!/bin/sh
#
# Midea Firmware Installer
# Author: Sören Beye [valetudo_midea at hypfer.de] + many screaming GPU fans executing inference
# Copyright 2025 by Sören Beye
#

cd "$(dirname "$0")"

DEVICEMODEL="CHANGEDEVICEMODELCHANGE"
MIN_FIRMWARE_VERSION="CHANGEMINVERSIONCHANGE"

PERSIST_DIR="/userdata/dust_update"
OTA_DEST_DIR="/userdata/ota_firmwares"
VERSION_LOG_DIR="/userdata/logs/version"
MAIN_OTA_FILENAME="midea_rk_update_ota.img"
MAIN_OTA_TARGET="/userdata/${MAIN_OTA_FILENAME}"
MD5_FILENAME="updatepackage.md5sum"
AIMODEL_FILENAME="aimodel.zip"

echo "---------------------------------------------------------------------------"
echo " Midea Firmware Installer"
echo " Intended for use with: ${DEVICEMODEL}"
echo "---------------------------------------------------------------------------"

if [ ! -f /oem/product/product_model ]; then
    echo "(!!!) Error: Cannot check model compatibility."
    exit 1
fi

CURRENT_MODEL=$(head -n 1 /oem/product/product_model | sed 's/[[:space:]]//g')

VALID_MODEL=0
ALLOWED_MODELS=$(echo "$DEVICEMODEL" | sed 's/|/ /g')

for m in $ALLOWED_MODELS; do
    if [ "$m" = "$CURRENT_MODEL" ]; then
        VALID_MODEL=1
        break
    fi
done

if [ $VALID_MODEL -eq 0 ]; then
	echo "(!!!) It seems you are trying to run the installer on a ${CURRENT_MODEL} instead of ${ALLOWED_MODELS}."
	echo "(!!!) Aborting installation. DO NOT TRY to modify the installer to install the firmware anyway. You will likely brick your device!"
	exit 1
fi


if [ -n "$MIN_FIRMWARE_VERSION" ]; then
    NAV_VER_FILE="/userdata/logs/version/current_navi_version"

    if [ ! -f "$NAV_VER_FILE" ]; then
        echo "(!!!) Cannot verify if system meets minimum firmware version requirements."
        exit 1
    fi

    RAW_VER_STR=$(head -n 1 "$NAV_VER_FILE" | sed 's/[[:space:]]//g')

    if [ -z "$RAW_VER_STR" ]; then 
        echo "(!!!) Cannot verify if system meets minimum firmware version requirements."
        exit 1
    fi

    CURRENT_VER_NUM=${RAW_VER_STR##*.}

    case "$CURRENT_VER_NUM" in
        ''|*[!0-9]*)
            echo "(!!!) Cannot verify if system meets minimum firmware version requirements."
            exit 1
            ;;
    esac

    if [ "$CURRENT_VER_NUM" -lt "$MIN_FIRMWARE_VERSION" ]; then
        echo "(!!!) SYSTEM VERSION TOO OLD!"
        echo "      This package requires at least build ${MIN_FIRMWARE_VERSION}."
        echo "      Try again with the next older available base firmware in the dustbuilder."
        exit 1
    fi
fi

CURRENT_DIR=$(pwd)

if [ "$CURRENT_DIR" != "$PERSIST_DIR" ]; then
    if [ -d "$PERSIST_DIR" ]; then
        echo "Cleaning up old installation files in $PERSIST_DIR..."
        rm -rf "$PERSIST_DIR"
    fi

    echo "Copying files to $PERSIST_DIR..."
    mkdir -p "$PERSIST_DIR"

    COPY_FAIL=0

    cp install.sh "$PERSIST_DIR/" || COPY_FAIL=1

    if [ -f "$MD5_FILENAME" ]; then
        cp "$MD5_FILENAME" "$PERSIST_DIR/" || COPY_FAIL=1
    fi

    if [ -f "valetudo" ]; then
        cp valetudo "$PERSIST_DIR/" || COPY_FAIL=1
    fi

    if [ -f "$AIMODEL_FILENAME" ]; then
        cp "$AIMODEL_FILENAME" "$PERSIST_DIR/" || COPY_FAIL=1
    fi

    if [ -f "$MAIN_OTA_FILENAME" ]; then
        cp "$MAIN_OTA_FILENAME" "$PERSIST_DIR/" || COPY_FAIL=1
    fi

    if [ -d "submodules" ]; then
        cp -r submodules "$PERSIST_DIR/" || COPY_FAIL=1
    fi

    if [ $COPY_FAIL -ne 0 ]; then
        echo "(!!!) Failed to copy installer to $PERSIST_DIR"
        echo "(!!!) Aborting installation."
        exit 1
    fi

    sync
    chmod +x "$PERSIST_DIR/install.sh"

    echo "Relaunching installer from persistent storage..."

    cd "$PERSIST_DIR"
    exec ./install.sh
fi


if [ -f ".update_done" ]; then
    echo "Finalizing installation..."
    NEED_REBOOT=0

    if [ -f "./valetudo" ]; then
        echo "Installing Valetudo..."

        killall valetudo 2> /dev/null
        sleep 2

        mv ./valetudo /userdata/valetudo
        chmod +x /userdata/valetudo
        NEED_REBOOT=1

        if [ ! -x /oem/_root_postboot.sh ]; then
            echo "Setting up Valetudo launch script..."

            cat > /oem/_root_postboot.sh <<EOF
if [[ -f /userdata/valetudo ]]; then
        VALETUDO_CONFIG_PATH=/userdata/valetudo_config.json /userdata/valetudo > /dev/null 2>&1 &
fi
EOF
            chmod +x /oem/_root_postboot.sh
        fi
    fi

    if [ -f "./$AIMODEL_FILENAME" ]; then
        echo "Installing AI obstacle detection model..."

        if [ ! -d "/userdata/ai_models" ]; then
            echo "(!!!) Error: /userdata/ai_models directory does not exist."
            echo "(!!!) Cannot install AI obstacle detection model. Aborting."
            exit 1
        fi

        unzip -o "./$AIMODEL_FILENAME" -d /userdata/ai_models

        if [ $? -ne 0 ]; then
             echo "(!!!) Error: Failed to extract AI obstacle detection model."
             exit 1
        fi
    fi

    echo "Cleaning up installation files..."
    cd /userdata
    rm -rf "$PERSIST_DIR"

    echo "---------------------------------------------------------------------------"
    echo " SUCCESS! Installation finished."

    if [ $NEED_REBOOT -eq 1 ]; then
        echo " Rebooting..."
        reboot
        exit 0
    else
        exit 0
    fi
fi

echo "Checking update package integrity..."

if [ -f "$MD5_FILENAME" ]; then
    md5sum -c "$MD5_FILENAME"
    if [ $? -ne 0 ]; then
        echo "(!!!) Integrity check failed! Files are corrupted."
        echo "(!!!) Please re-download the update package."
        exit 1
    fi
else
    echo "(!!!) $MD5_FILENAME not found. Cannot verify integrity."
    exit 1
fi
echo "Integrity check passed."

check_and_update() {
    local firmware_filename="$1"
    local version_log_filename="$2"
    local friendly_name="$3"

    # Paths
    local source_firmware_file="${PERSIST_DIR}/submodules/${firmware_filename}"
    local source_meta_file="${source_firmware_file}.meta"
    local current_version_file="${VERSION_LOG_DIR}/${version_log_filename}"
    local ota_destination_file="${OTA_DEST_DIR}/${firmware_filename}"

    if [ ! -f "$source_firmware_file" ]; then
        return
    fi

    echo "Checking component: ${friendly_name} (${firmware_filename})..."

    local retries=0
    while [ ! -f "$current_version_file" ]; do
        echo "  Version file '${current_version_file}' not found. Waiting 5 seconds..."
        sleep 5
        retries=$((retries+1))
        if [ $retries -gt 6 ]; then
             echo "  (!!!) Error: Timed out waiting for version file ${current_version_file}."
             echo "               Is the robot docked and also connected to the dock via BLE?"
             echo "  (!!!) Aborting installation."
             exit 1
        fi
    done

    if [ ! -f "$source_meta_file" ]; then
        echo "  (!!!) ERROR: Update package is invalid. Aborting."
        exit 1
    fi

    local current_version_raw=$(head -n 1 "$current_version_file")
    local current_version=$(echo $current_version_raw)

    local new_version_raw=$(head -n 1 "$source_meta_file")
    local new_version=$(echo $new_version_raw)

    echo "  - Current Version: [${current_version}]"
    echo "  - New Version:     [${new_version}]"

    if [ "$current_version" != "$new_version" ]; then
        echo "  (!) Staging update for ${friendly_name}..."

        mkdir -p "$OTA_DEST_DIR"

        cp "$source_firmware_file" "$ota_destination_file"

        if [ $? -eq 0 ]; then
            echo "  Successfully staged ${friendly_name}."
            echo "---------------------------------------------------------------------------"
            echo " SYSTEM REBOOT REQUIRED"
            echo " The robot will now process this submodule update and reboot."
            echo " IMPORTANT: Once the robot is back online, RUN THIS SCRIPT AGAIN."
            echo " WAIT FOR THE REBOOT TO HAPPEN. DO NOT RUN THIS AGAIN BEFORE THE REBOOT HAPPENED."
            echo "---------------------------------------------------------------------------"

            echo "If impatient, check progress using: tail -f /userdata/logs/ota/midea_ota.log"
            exit 0
        else
            echo "  ERROR: Failed to copy firmware to OTA directory."
            exit 1
        fi
    fi
}

check_and_update "station_x9.bin"      "current_X9_station_version" "Dock"
check_and_update "ble_module_x9.bin"   "current_ble_module_version" "BLE Module"
check_and_update "image.bin"           "current_mcu_version"        "MCU"
check_and_update "image_imu.bin"       "current_imu_version"        "IMU"


echo "All submodules are up to date."

if [ -f "$MAIN_OTA_FILENAME" ]; then
    echo "Staging main System Update..."
    mv "$MAIN_OTA_FILENAME" "$MAIN_OTA_TARGET"

    if [ $? -ne 0 ]; then
        echo "(!!!) ERROR: Failed to stage main System Update. Aborting."
        exit 1
    fi


    touch ".update_done"

    echo "Triggering System Update..."
    echo "---------------------------------------------------------------------------"
    echo " The robot will now install the main firmware and REBOOT."
    echo " This process may take a few minutes."
    echo " IMPORTANT: After the reboot, RUN THIS SCRIPT ONE LAST TIME to finalize the install."
    echo "---------------------------------------------------------------------------"

    update ota "$MAIN_OTA_TARGET" > /dev/null 2>&1
    OTA_EXIT_CODE=$?

    if [ $OTA_EXIT_CODE -ne 0 ]; then
        echo "(!!!) Error: Update triggering failed. Aborting."
        rm -f ".update_done"
        exit 1
    fi

    exit 0
else
    echo "(!!!) ERROR: System Update image missing. Aborting."
    exit 1
fi
