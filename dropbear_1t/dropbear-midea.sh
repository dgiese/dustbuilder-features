#!/bin/sh
mkdir /tmp/.ssh

if [  ! -f /oem/authorized_keys ]; then
    cp /authorized_keys /oem/authorized_keys
fi
cp /oem/authorized_keys /tmp/.ssh/

dropbear -s &

