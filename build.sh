#!/bin/bash
[ "$EUID" != 0 ] && exec sudo bash "$0" "$@"
#sudo apt-get update && sudo apt-get install -y vboot-kernel-utils gdisk e2fsprogs util-linux curl unzip coreutils grep sed cgpt
usage() {
	echo "download shim mode: sudo bash builder.sh [board name]"
	echo "local shim mode: sudo bash builder.sh /path/to/shim/shim.bin offline"
	echo "make sure to build on raw shim"
}

credits() {
	echo "mercury workshop: wax for helping this exist"
	echo "kxtz: kvs builder for goated idea to use fdisk to delete useless shim partitons"
	echo "also kvs builder lowk reminded me of where files needed to go on stateful"
	echo "soap on tn: idea to bring this back"
	echo "aeriatelabs or however you spell it: og nano shim"
}

truncate_image() {
	p1_end=$(($(cgpt show -i 1 -b -n -q "$shimbin") + $(cgpt show -i 1 -s -n -q "$shimbin")))
	end_bytes=$(((p1_end + 34) * 512))
	echo "Truncating image to $(numfmt --to=iec-i --suffix=B "$end_bytes")"
	truncate -s "$end_bytes" "$shimbin"
	sgdisk -e "$shimbin" 2>&1 | sed 's/\a//g'
}

board="$1"
if [[ -z "$board" ]]; then
	usage
	exit 1
fi

if [[ "$2" == "offline" ]]; then

	shimbin="$1"
else
	# Note: Adjust path if cros.download uses a different subfolder
	curl -LOf "https://dl.cros.download/files/${board}/${board}.zip" && unzip "$board.zip" && shimbin="$board.bin"
fi

if [[ ! -f "$shimbin" ]]; then
	echo "Error: '$shimbin' not found."
	exit 1
fi

echo "if you get command not found install the dependency required and try again"
sgdisk -e -d 1 -d 4 -d 5 -d 6 -d 7 -d 8 -d 9 -d 10 -d 11 -d 12 "$shimbin" >/dev/null 2>&1

loop=$(losetup -fP --show "$shimbin")
printf '\000' | dd of="${loop}p3" seek=1127 conv=notrunc count=1 bs=1 2>/dev/null
e2fsck -fy "${loop}p3" && resize2fs -M -p "${loop}p3"

block_size=$(tune2fs -l "${loop}p3" | grep "Block size:" | tr -dc '0-9')
block_count=$(tune2fs -l "${loop}p3" | grep "Block count:" | tr -dc '0-9')
cgpt add -i 3 -s $((block_count * block_size / 512)) "$loop"
sgdisk -n 1:0:+1M "$loop" >/dev/null
partx -u "$loop"
mkfs.ext4 -F "${loop}p1"

mkdir -p /tmp/shimmnt
mount "${loop}p1" /tmp/shimmnt
mkdir -p /tmp/shimmnt/dev_image/etc && touch /tmp/shimmnt/dev_image/etc/lsb-factory
umount "${loop}p1"

mount "${loop}p3" /tmp/shimmnt
rm -rf /tmp/shimmnt/usr/sbin/factory_install.sh
cp factory_install.sh /tmp/shimmnt/usr/sbin/factory_install.sh
chmod +x /tmp/shimmnt/usr/sbin/factory_install.sh
umount "${loop}p3"
losetup -d "$loop"

truncate_image "$shimbin"
echo "finished :D"
credits

loop=$(losetup -fP --show "$shimbin")
printf '\000' | dd of="${loop}p3" seek=1127 conv=notrunc count=1 bs=1 2>/dev/null
e2fsck -fy "${loop}p3" && resize2fs -M -p "${loop}p3"
losetup -d "$loop"
