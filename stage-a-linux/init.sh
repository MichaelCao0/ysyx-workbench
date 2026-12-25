#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
export HOME=/root
export PS1='/ # '
echo "========================================"
echo "  ysyx Stage A RV32IMAC + Sv32 Linux"
echo "========================================"
exec /bin/sh
