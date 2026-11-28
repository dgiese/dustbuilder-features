#!/bin/ash
# Author: Dennis Giese [dgiese at dontvacuum.me]
# Copyright 2020 by Dennis Giese
#
# Intended to work on mc1808,p2008,p2009,p2028,p2029,p2041
#
DEVICEMODEL="CHANGEDEVICEMODELCHANGE"

echo "---------------------------------------------------------------------------"
echo " Dreame manual Firmware installer"
echo " Copyright 2020 by Dennis Giese [dgiese at dontvacuum.me]"
echo " Intended to work on mc1808,p2008,p2009,p2028,p2029,p2041"
echo " Version: ${DEVICEMODEL}"
echo " Use at your own risk"
echo "---------------------------------------------------------------------------"
echo " THIS SCRIPT WILL UNROOT YOUR ROBOT AND RETURN TO STOCK! "
read -p "Press any key to continue... Press CTRL+C now if you want to abort " -n1 -s
read -p "You sure? Last chance to press CTRL+C now if you want to abort " -n1 -s

grep "model=${DEVICEMODEL}" /data/config/miio/device.conf
if [ $? -eq 1 ]; then
	echo "(!!!) It seems you are trying to run the installer on a $(sed -rn 's/model=(.*)/\1/p' /data/config/miio/device.conf) instead of ${DEVICEMODEL}."
	echo "(!!!) Aborting installation. DO NOT TRY to modify the installer to install the firmware anyway. You will likely brick your device!"
	exit 1
fi

echo "check image file size"
maximumsize=60000000
minimumsize=20000000
# maxsizeplaceholder
# minsizeplaceholder
actualsize=$(wc -c < ./rootfs.img)
if [ "$actualsize" -ge "$maximumsize" ]; then
	echo "(!!!) rootfs.img looks to big. The size might exceed the available space on the flash. Aborting the installation"
	exit 1
fi
if [ "$actualsize" -le "$minimumsize" ]; then
	echo "(!!!) rootfs.img looks to small. Maybe something went wrong with the image generation. Aborting the installation"
	exit 1
fi

if [[ -f ./boot.img ]]; then
	if [[ -f ./rootfs.img ]]; then
		if [[ -f ./mcu.bin ]]; then
			echo "Checking integrity"
			md5sum -c firmware.md5sum
			if [ $? -ne 0 ]; then
				echo "(!!!) integrity check failed. Firmware files are damaged. Please re-download the firmware. Aborting the installation"
				exit 1
			fi


			mkdir -p /tmp/update
			mv ./boot.img /tmp/update/
			mv ./rootfs.img /tmp/update/
			mv ./mcu.bin /tmp/update/
			if [[ -f ./UI.bin ]]; then
				mv ./UI.bin /tmp/update/
			fi
			if [[ -f ./UIMA.bin ]]; then
				mv ./UI*.bin /tmp/update/
			fi
			if [[ -f ./toc1.img ]]; then
				echo "Installing bootloader"
				ota-burnuboot ./toc1.img
			fi
			
			echo "Removing Valetudo and SSH configs"

			killall valetudo
			rm /data/valetudo
			rm /data/_root_postboot.sh
			rm /mnt/misc/authorized_keys
			fw_setenv boot_normal 'sunxi_flash read 45000000 ${boot_partition};bootm 45000000'

			echo "Valetudo removal complete, continue FW update"


			echo "Start installation ... the robot will automatically reboot after the installation is complete. You should have no SSH access anymore. AFTER it reboots, please power off the robot, wait for a few minutes, and power it on again."
			echo "Your robot should have an OLDER version installed after reboot. You can then update it via the offical app"
			/etc/rc.d/ava.sh "ota"
			sleep 5

			avacmd ota  '{"type": "ota", "cmd": "report_upgrade_status", "status": "AVA_UNPACK_OK", "result": "ok"}'
		else
			echo "(!!!) mcu.bin not found"
		fi
	else
		echo "(!!!) rootfs.img not found"
	fi
else
	echo "(!!!) boot.img not found"
fi

