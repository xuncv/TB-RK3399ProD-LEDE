# TB-RK3399ProD 16 GB only. No generic Rockchip whole-disk fallback.
REQUIRE_IMAGE_METADATA=1
RAMFS_COPY_BIN="$RAMFS_COPY_BIN /usr/bin/usign sha256sum mktemp head tr readlink"
RAMFS_COPY_DATA="$RAMFS_COPY_DATA /lib/upgrade/toybrick.pub"

tb_partition() {
	local node="$1" label="$2" start="$3" sectors="$4" idx="$5"
	[ -b "/dev/${node##*/}" ] && [ "$(cat "$node/partition")" = "$idx" ] &&
		grep -Fxq "PARTNAME=$label" "$node/uevent" &&
		[ "$(cat "$node/start")" = "$start" ] && [ "$(cat "$node/size")" = "$sectors" ] &&
		[ "$(cat "$node/ro")" = 0 ]
}

tb_identify() {
	local disk chosen='' boot root
	[ "$(cat /tmp/sysinfo/board_name)" = rockchip,rk3399pro-toybrick-prod ] || return 1
	[ "$(tr '\000' '\n' </proc/device-tree/compatible | head -n 1)" = rockchip,rk3399pro-toybrick-prod ] || return 1
	grep -Eq '(^| )root=PARTLABEL=rootfs( |$)' /proc/cmdline || return 1
	for disk in /sys/class/block/mmcblk[0-9]*; do
		[ -r "$disk/device/type" ] && [ "$(cat "$disk/device/type")" = MMC ] || continue
		case "${disk##*/}" in mmcblk[0-9]|mmcblk[0-9][0-9]) ;; *) continue ;; esac
		[ -z "$chosen" ] || return 1
		chosen=$disk
	done
	# Linux reports physical sectors; the factory GPT backup LBA is NOT the disk end.
	[ -n "$chosen" ] && [ "$(cat "$chosen/size")" = 30777344 ] &&
		[ "$(cat "$chosen/queue/logical_block_size")" = 512 ] && [ "$(cat "$chosen/ro")" = 0 ] || return 1
	boot=${chosen}p15; root=${chosen}p16
	tb_partition "$boot" boot_linux 12517376 65536 15 || return 1
	tb_partition "$root" rootfs 12582912 17952735 16 || return 1
	TB_BOOT=/dev/${boot##*/}; TB_ROOT=/dev/${root##*/}
	TB_BOOT_ID=$(cat "$boot/dev") && TB_ROOT_ID=$(cat "$root/dev") || return 1
	[ -n "$TB_BOOT_ID" ] && [ -n "$TB_ROOT_ID" ] && [ "$TB_BOOT_ID" != "$TB_ROOT_ID" ]
}

tb_mounts() {
	# Match kernel major:minor, not /dev/root or a guessed mmcblk number.
	awk -v mode="$1" -v b="$TB_BOOT_ID" -v r="$TB_ROOT_ID" '
		$3==b { bad=1 }
		$3==r { if ($5=="/rom" && / - squashfs /) rom=1; else bad=1 }
		$5=="/" && / - tmpfs / { ram=1 }
		$5=="/overlay" { overlay=1 }
		END { exit !(!bad && (mode=="check" ? rom && !ram : ram && !rom && !overlay)) }
	' /proc/self/mountinfo
}

tb_verify() {
	local image="$1" size used
	[ -f "$image" ] && [ ! -L "$image" ] || return 1
	size=$(wc -c < "$image") || return 1
	[ "$size" -gt 167772672 ] && [ "$size" -lt 167776768 ] || return 1
	fwtool -q -i meta "$image" || return 1
	# Fixed-size payloads, one sector for an independent usign signature, then fwtool metadata.
	dd if="$image" of=boot bs=65536 count=512 2>/dev/null &&
	dd if="$image" of=rootfs bs=65536 skip=512 count=2048 2>/dev/null &&
	dd if="$image" of=sector bs=512 skip=327680 count=1 2>/dev/null || return 1
	[ "$(wc -c < boot)" -eq 33554432 ] && [ "$(wc -c < rootfs)" -eq 134217728 ] || return 1
	head -n 2 sector >signature || return 1
	sha256sum boot rootfs meta >manifest || return 1
	usign -V -p /lib/upgrade/toybrick.pub -m manifest -x signature || return 1
	grep -Fq '"tb_layout":"tb-rk3399prod-16g-v1"' meta || return 1
	[ "$(hexdump -s 1080 -n 2 -e '2/1 "%02x"' boot)" = 53ef ] || return 1
	[ "$(hexdump -n 4 -e '4/1 "%02x"' rootfs)" = 68737173 ] || return 1
	used=$(hexdump -s 40 -n 4 -e '1/4 "%u"' rootfs) || return 1
	[ "$used" -gt 4096 ] && [ "$used" -le 125829120 ] || return 1
	TB_OVERLAY_BLOCK=$(( (used + 65535) / 65536 ))
}

tb_backup() {
	# fstools rootdisk looks for a nameless gzip at ALIGN(squashfs.bytes_used, 64 KiB).
	local file="$1" bytes
	[ -n "$file" ] || return 0
	[ -f "$file" ] && [ ! -L "$file" ] || return 1
	bytes=$(wc -c < "$file") || return 1
	[ "$bytes" -gt 0 ] && [ "$bytes" -le 7340032 ] || return 1
	[ "$(hexdump -n 4 -e '4/1 "%02x"' "$file")" = 1f8b0800 ] && gzip -t "$file" || return 1
	dd if="$file" of=rootfs bs=65536 seek="$TB_OVERLAY_BLOCK" conv=notrunc 2>/dev/null &&
		[ "$(wc -c < rootfs)" -eq 134217728 ]
}

tb_write() {
	local src="$1" dev="$2" count="$3" want got
	want=$(sha256sum "$src") || return 1
	dd if="$src" of="$dev" bs=65536 count="$count" conv=fsync,notrunc || return 1
	got=$(dd if="$dev" bs=65536 count="$count" 2>/dev/null | sha256sum) || return 1
	[ "${want%% *}" = "${got%% *}" ]
}

tb_run() (
	local mode="$1" image="$2" tmp
	case "$image" in /tmp/*) ;; *) return 1 ;; esac
	tb_identify && tb_mounts "$mode" || { echo 'Not the expected TB 16GB eMMC layout or mount state' >&2; return 1; }
	umask 077
	tmp=$(mktemp -d /tmp/tb-upgrade.XXXXXX) || return 1
	trap 'rm -rf "$tmp"' EXIT
	cd "$tmp" || return 1
	tb_verify "$image" || { echo 'Invalid or unsigned Toybrick firmware' >&2; return 1; }
	[ "$mode" = check ] && return 0
	[ "$mode" = flash ] || return 1
	tb_backup "${UPGRADE_BACKUP:-}" || { echo 'Invalid or oversized backup (max 7 MiB)' >&2; return 1; }
	sync
	tb_write rootfs "$TB_ROOT" 2048 && tb_write boot "$TB_BOOT" 512 && sync
)

platform_check_image() {
	if [ "${FWTOOL_DEVICE_MATCH:-0}" != 0 ] || [ "${FWTOOL_SIGNATURE:-0}" != 0 ] || ! tb_run check "$1"; then
		notify_firmware_broken
		return 1
	fi
	return 0
}

platform_do_upgrade() {
	# Lean's do_stage2 does not check the return code: exit explicitly on failure.
	tb_run flash "$1" || { echo 'Toybrick upgrade aborted; check console, do not force reset' >&2; exit 1; }
}
