#!/bin/sh
sync
exec /bin/busybox reboot -f "$@"
