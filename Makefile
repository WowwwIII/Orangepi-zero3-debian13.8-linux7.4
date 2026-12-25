SHELL := /bin/bash
.PHONY: preflight firmware kernel kernel-v0 kernel-v1 rootfs rootfs-v0 rootfs-v1 rootfs-gnome image image-v0 image-v1 image-gnome verify verify-v0 verify-v1 verify-gnome clean-work

preflight:
	bash "scripts/00-preflight.sh"
firmware:
	bash "scripts/01-build-firmware.sh"
kernel:
	bash "scripts/02-build-kernel.sh" v1
kernel-v0:
	bash "scripts/02-build-kernel.sh" v0
kernel-v1:
	bash "scripts/02-build-kernel.sh" v1
rootfs:
	bash "scripts/03-build-rootfs.sh" v1
rootfs-v0:
	bash "scripts/03-build-rootfs.sh" v0
rootfs-v1:
	bash "scripts/03-build-rootfs.sh" v1
rootfs-gnome:
	bash "scripts/03-build-rootfs.sh" gnome
image:
	bash "scripts/04-assemble-image.sh" v1
image-v0:
	bash "scripts/04-assemble-image.sh" v0
image-v1:
	bash "scripts/04-assemble-image.sh" v1
image-gnome:
	bash "scripts/04-assemble-image.sh" gnome
verify:
	bash "scripts/05-verify-image.sh" v1
verify-v0:
	bash "scripts/05-verify-image.sh" v0
verify-v1:
	bash "scripts/05-verify-image.sh" v1
verify-gnome:
	bash "scripts/05-verify-image.sh" gnome
clean-work:
	rm -rf /var/tmp/opz3-linux7.4-work/rootfs-* /var/tmp/opz3-linux7.4-work/kernel-* /var/tmp/opz3-linux7.4-work/firmware /var/tmp/opz3-linux7.4-work/manifest
