#!/bin/sh
sync
exec /bin/busybox poweroff -f "$@"
