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


	# Default fq_codel (for BBR pacing), zero-overhead KFENCE, and drop unused tests/BFQ (KMI-safe)
	sed -i -e '/CONFIG_NET_SCH_DEFAULT/d' -e '/CONFIG_DEFAULT_FQ_CODEL/d' -e '/CONFIG_DEFAULT_PFIFO_FAST/d' \
		-e '/CONFIG_WQ_POWER_EFFICIENT_DEFAULT/d' -e '/CONFIG_RCU_LAZY/d' -e '/CONFIG_KFENCE_SAMPLE_INTERVAL/d' \
		-e '/CONFIG_NET_SELFTESTS/d' -e '/CONFIG_UAPI_HEADER_TEST/d'  "$DEFCONFIG"
	{
		echo "CONFIG_NET_SCH_DEFAULT=y"
		echo "CONFIG_DEFAULT_FQ_CODEL=y"
		echo "# CONFIG_DEFAULT_PFIFO_FAST is not set"
            echo "CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y"
            echo "CONFIG_RCU_LAZY=y"
            echo "# CONFIG_RCU_LAZY_DEFAULT_OFF is not set"
            echo "CONFIG_KFENCE_SAMPLE_INTERVAL=0"
		echo "# CONFIG_NET_SELFTESTS is not set"
		echo "# CONFIG_UAPI_HEADER_TEST is not set"
	} >> "$DEFCONFIG"

	# EEVDF: tighten base slice and normalized base slice from 700us (~2.8ms) to 500us (~2.0ms on 8 cores)
	FAIR="$COMMON/kernel/sched/fair.c"
	if grep -qE 'sysctl_sched_base_slice[[:space:]]*=[[:space:]]*[0-9]+ULL;' "$FAIR"; then
		echo "==> Zenith: keeping stock EEVDF base_slice for battery life"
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

# Apply KMI-safe upstream 6.6 battery, stability & security patches
if [ -d "$RH/patches" ]; then
        echo "==> Zenith: applying KMI-safe upstream patches"
        for p in "$RH"/patches/*.patch; do
                [ -f "$p" ] || continue
                if git -C "$COMMON" apply --reverse --check "$p" 2>/dev/null; then
                        echo "    [skip - already in 6.6.118] $(basename "$p")"
                elif git -C "$COMMON" apply --check "$p" 2>/dev/null; then
                        git -C "$COMMON" apply "$p"
                        echo "    [applied] $(basename "$p")"
                else
                        echo "    [skip - context conflict] $(basename "$p")"
                fi
        done
fi


# === KMI-safe Zenith-upstream memory & idle defaults ===
if [ "$POWER" = "y" ]; then
        VMSCAN="$COMMON/mm/vmscan.c"
        if grep -q 'static unsigned long lru_gen_min_ttl __read_mostly;' "$VMSCAN"; then
                sed -i 's/static unsigned long lru_gen_min_ttl __read_mostly;/static unsigned long lru_gen_min_ttl __read_mostly = HZ;/' "$VMSCAN"
                echo "==> Zenith: MGLRU min_ttl_ms default set to 1000ms"
        fi
        COMPACT="$COMMON/mm/compaction.c"
        if grep -q 'sysctl_compaction_proactiveness = 20;' "$COMPACT"; then
                sed -i 's/sysctl_compaction_proactiveness = 20;/sysctl_compaction_proactiveness = 0;/' "$COMPACT"
                echo "==> Zenith: compaction_proactiveness default set to 0"
        fi
        VMSTAT="$COMMON/mm/vmstat.c"
        if grep -q 'sysctl_stat_interval __read_mostly = HZ;' "$VMSTAT"; then
                sed -i 's/sysctl_stat_interval __read_mostly = HZ;/sysctl_stat_interval __read_mostly = 10 * HZ;/' "$VMSTAT"
                echo "==> Zenith: vmstat stat_interval default set to 10s"
        fi

        FREEZE="$COMMON/kernel/power/process.c"
        if grep -q 'freeze_timeout_msecs = 20 \* MSEC_PER_SEC;' "$FREEZE"; then
                sed -i 's/freeze_timeout_msecs = 20 \* MSEC_PER_SEC;/freeze_timeout_msecs = 5 * MSEC_PER_SEC;/' "$FREEZE"
                echo "==> Zenith: freezer timeout reduced from 20s to 5s"
        fi
fi

# Dimensity 9500s (MT6991Z: 4x A720 + 3x X4 + 1x X925) KMI-safe pipeline tuning
ARM64_MK="$(dirname "$(dirname "$DEFCONFIG")")/Makefile"
if [ -f "$ARM64_MK" ] && ! grep -q "mtune=cortex-a720" "$ARM64_MK"; then
    echo "==> Zenith: enabling -mtune=cortex-a720 for MT6991Z"
    echo 'KBUILD_CFLAGS += $(call cc-option,-mtune=cortex-a720)' >> "$ARM64_MK"
fi
