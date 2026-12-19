#!/usr/bin/env bash
# Zenith Kernel - apply Zenith changes to a GKI workspace.
#
# Usage: scripts/apply.sh <zenith_repo_dir> <gki_common_dir> <kernel_name> <oplus_compat:y|n> <oplus_project> <power_profile:y|n>
set -euo pipefail

RH="$1"
COMMON="$2"
NAME="$3"
OPLUS="${4:-y}"
OPLUS_PROJECT="${5:-0}"
POWER="${6:-y}"

DEFCONFIG="$COMMON/arch/arm64/configs/gki_defconfig"

echo "==> Zenith: copying drivers and headers"
mkdir -p "$COMMON/drivers/zenith" "$COMMON/include/soc/oplus/boot"
cp -v "$RH"/drivers/zenith/* "$COMMON/drivers/zenith/"
cp -v "$RH"/include/soc/oplus/boot/* "$COMMON/include/soc/oplus/boot/"

echo "==> Zenith: hooking Kconfig and Makefile"
if ! grep -q 'drivers/zenith/Kconfig' "$COMMON/drivers/Kconfig"; then
	# insert before the last "endmenu" of drivers/Kconfig
	tac "$COMMON/drivers/Kconfig" \
		| sed '0,/^endmenu/s//endmenu\nsource "drivers\/zenith\/Kconfig"\n/' \
		| tac > "$COMMON/drivers/Kconfig.new"
	mv "$COMMON/drivers/Kconfig.new" "$COMMON/drivers/Kconfig"
fi
grep -q 'zenith/' "$COMMON/drivers/Makefile" || echo 'obj-y += zenith/' >> "$COMMON/drivers/Makefile"
tail -n 4 "$COMMON/drivers/Kconfig"

echo "==> Zenith: defconfig"
sed -i -e '/^CONFIG_LOCALVERSION=/d' -e '/CONFIG_LOCALVERSION_AUTO/d' \
	-e '/CONFIG_MODULE_SIG_PROTECT/d' "$DEFCONFIG"
{
	echo ""
	echo "# Zenith Kernel"
	echo "CONFIG_LOCALVERSION=\"$NAME\""
	echo "# CONFIG_LOCALVERSION_AUTO is not set"
	# Stock GKI modules on the phone are signed with Google's key, not ours.
	echo "# CONFIG_MODULE_SIG_PROTECT is not set"
	if [ "$OPLUS" = "y" ]; then
		echo "CONFIG_ZENITH_OPLUS_COMPAT=y"
		echo "CONFIG_ZENITH_OPLUS_PROJECT=$OPLUS_PROJECT"
	fi
} >> "$DEFCONFIG"
grep -n -E 'LOCALVERSION|ZENITH|MODULE_SIG_PROTECT' "$DEFCONFIG"

if [ "$POWER" = "y" ]; then
	echo "==> Zenith: power profile (less heat, longer battery)"
	sed -i -e '/CONFIG_RCU_LAZY_DEFAULT_OFF/d' -e '/CONFIG_WQ_POWER_EFFICIENT_DEFAULT/d' \
		-e '/CONFIG_DEFAULT_BBR/d' -e '/CONFIG_DEFAULT_CUBIC/d' -e '/CONFIG_LRU_GEN_ENABLED/d' -e '/CONFIG_NET_SCH_FQ/d' -e '/CONFIG_MQ_IOSCHED_KYBER/d' "$DEFCONFIG"
	{
		echo ""
		echo "# Zenith power profile"
		# Lazy RCU: batch RCU callbacks while idle -> fewer CPU wakeups
		echo "# CONFIG_RCU_LAZY_DEFAULT_OFF is not set"
		# Power-efficient workqueues: let the scheduler run kernel work on
		# CPUs that are already awake instead of waking idle (big) cores
		echo "CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y"
		# BBR: fewer retransmits and shorter radio-on time than CUBIC
		echo "CONFIG_DEFAULT_BBR=y"
		# MGLRU enabled, FQ/FQ_CODEL (pairs with BBR), and Kyber UFS scheduler
		echo "CONFIG_LRU_GEN=y"
		echo "CONFIG_LRU_GEN_ENABLED=y"
		echo "CONFIG_NET_SCH_FQ=y"
		echo "CONFIG_NET_SCH_FQ_CODEL=y"
		echo "CONFIG_MQ_IOSCHED_KYBER=y"
	} >> "$DEFCONFIG"

	# Write back dirty page cache every 15 s instead of 5 s: fewer storage
	# wakeups. Apps that need durability still call fsync().
	WB="$COMMON/mm/page-writeback.c"
	sed -i 's|^unsigned int dirty_writeback_interval = 5 \* 100;|unsigned int dirty_writeback_interval = 15 * 100;|' "$WB"
	grep -n '^unsigned int dirty_writeback_interval' "$WB"
	grep -q 'dirty_writeback_interval = 15 \* 100' "$WB"

	# Default fq_codel (for BBR pacing), THP never, and zero-overhead KFENCE (KMI-safe)
	sed -i -e '/CONFIG_DEFAULT_FQ_CODEL/d' -e '/CONFIG_DEFAULT_PFIFO_FAST/d' \
		-e '/CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS/d' \
		-e '/CONFIG_TRANSPARENT_HUGEPAGE_MADVISE/d' \
		-e '/CONFIG_TRANSPARENT_HUGEPAGE_NEVER/d' \
		-e '/CONFIG_KFENCE_SAMPLE_INTERVAL/d' "$DEFCONFIG"
	{
		echo "CONFIG_NET_SCH_DEFAULT=y"
		echo "CONFIG_DEFAULT_FQ_CODEL=y"
		echo "# CONFIG_DEFAULT_PFIFO_FAST is not set"
		echo "# CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS is not set"
		echo "# CONFIG_TRANSPARENT_HUGEPAGE_MADVISE is not set"
		echo "CONFIG_TRANSPARENT_HUGEPAGE_NEVER=y"
		echo "CONFIG_KFENCE_SAMPLE_INTERVAL=0"
	} >> "$DEFCONFIG"

	# EEVDF: tighten base slice and normalized base slice from 700us (~2.8ms) to 500us (~2.0ms on 8 cores)
	FAIR="$COMMON/kernel/sched/fair.c"
	if grep -qE 'sysctl_sched_base_slice[[:space:]]*=[[:space:]]*[0-9]+ULL;' "$FAIR"; then
		sed -i -E 's/(sysctl_sched_base_slice[[:space:]]*=[[:space:]]*)[0-9]+ULL;/\1500000ULL;/g' "$FAIR"
		grep -n 'sysctl_sched_base_slice' "$FAIR" | head -n 3
	else
		echo "==> Zenith: sysctl_sched_base_slice pattern not found (skipping)"
	fi

	# Battery: prevent non-RT children from inheriting low timer_slack_ns from RT parents
	FORK="$COMMON/kernel/fork.c"
	if grep -q 'p->default_timer_slack_ns = current->timer_slack_ns;' "$FORK"; then
		sed -i 's/p->default_timer_slack_ns = current->timer_slack_ns;/p->default_timer_slack_ns = current->default_timer_slack_ns; if (!p->rt_priority) p->timer_slack_ns = p->default_timer_slack_ns;/' "$FORK"
		grep -n 'timer_slack_ns' "$FORK" | head -n 3
	else
		echo "==> Zenith: fork.c timer_slack_ns pattern not found (skipping)"
	fi

	# Performance/Battery: ignore bootloader page_owner=on debug flag (KMI-safe)
	PO="$COMMON/mm/page_owner.c"
	if grep -q 'int ret = kstrtobool(buf, &page_owner_enabled);' "$PO"; then
		sed -i 's/int ret = kstrtobool(buf, &page_owner_enabled);/int ret = kstrtobool(buf, \&page_owner_enabled); page_owner_enabled = false;/' "$PO"
		grep -n 'page_owner_enabled' "$PO" | head -n 5
	else
		echo "==> Zenith: page_owner.c pattern not found (skipping)"
	fi
fi

echo "==> Zenith: keep exports needed by stock dash modules"
# Keep device_find_any_child exported: stock system_dlkm bluetooth.ko
# imports it and Bluetooth does not load without it.
LIST="$COMMON/android/abi_gki_aarch64_mtk"
for sym in device_find_any_child; do
	if ! grep -q "^  $sym\$" "$LIST"; then
		echo "  $sym" >> "$LIST"
		echo "added to $(basename "$LIST"): $sym"
	fi
done

echo "==> Zenith: clean version string (no -dirty)"
sed -i 's/-dirty//g' "$COMMON/scripts/setlocalversion" || true
sed -i 's/check_defconfig//' "$COMMON/build.config.gki" || true

# Short uname: "6.6.118-Zenith-v1.0" instead of
# "6.6.118-android15-8-g<sha>-Zenith-v1.0". Wrap setlocalversion and drop
# everything between the kernel version and our name. Stock vendor modules
# still load: with MODVERSIONS the kernel ignores the release part of vermagic.
SLV="$COMMON/scripts/setlocalversion"
if [ -n "$NAME" ] && [ ! -f "$SLV.orig" ]; then
	mv "$SLV" "$SLV.orig"
	cat > "$SLV" <<EOF
#!/bin/sh
out=\$("\$(dirname "\$0")/setlocalversion.orig" "\$@") || exit \$?
name='$NAME'
case "\$out" in
*"\$name"*) echo "\${out%%-*}\${name}\${out#*"\$name"}" ;;
*) echo "\$out" ;;
esac
EOF
	chmod +x "$SLV" "$SLV.orig"
fi

echo "==> Zenith: done"
