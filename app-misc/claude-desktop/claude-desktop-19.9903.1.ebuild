# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

CHROMIUM_LANGS="af am ar bg bn ca cs da de el en-GB es es-419 et fa fi fil fr gu he
	hi hr hu id it ja kn ko lt lv ml mr ms nb nl pl pt-BR pt-PT ro ru sk sl sr
	sv sw ta te th tr uk ur vi zh-CN zh-TW"

inherit chromium-2 linux-info optfeature pax-utils unpacker xdg

DESCRIPTION="Desktop application for Claude.ai"
HOMEPAGE="https://claude.ai/download"
POOL="https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/${PN}"
SRC_URI="
	amd64? ( ${POOL}/${PN}_${PV}_amd64.deb -> ${P}-amd64.deb )
	arm64? ( ${POOL}/${PN}_${PV}_arm64.deb -> ${P}-arm64.deb )
"
S="${WORKDIR}"

# Proprietary app on Electron (MIT), which bundles Chromium (BSD and others),
# FFmpeg (LGPL-2.1), SwiftShader and the Vulkan loader (Apache-2.0).
LICENSE="all-rights-reserved Apache-2.0 BSD LGPL-2.1 MIT"
SLOT="0"
KEYWORDS="-* ~amd64 ~arm64"
IUSE="cowork"
# Cowork looks for the firmware at Debian's paths, and only the x86_64 layout
# of sys-firmware/edk2 maps onto them; see src_install.
REQUIRED_USE="cowork? ( amd64 )"
RESTRICT="bindist mirror strip"

RDEPEND="
	app-accessibility/at-spi2-core:2
	app-crypt/libsecret
	dev-libs/expat
	dev-libs/glib:2
	dev-libs/nspr
	dev-libs/nss
	dev-util/desktop-file-utils
	media-libs/alsa-lib
	media-libs/mesa[opengl]
	media-video/pipewire
	net-print/cups
	sys-apps/dbus
	sys-apps/xdg-desktop-portal
	virtual/libudev
	x11-libs/cairo
	x11-libs/gtk+:3
	x11-libs/libdrm
	x11-libs/libnotify
	x11-libs/libX11
	x11-libs/libxcb
	x11-libs/libXcomposite
	x11-libs/libXdamage
	x11-libs/libXext
	x11-libs/libXfixes
	x11-libs/libxkbcommon
	x11-libs/libXrandr
	x11-libs/libXtst
	x11-libs/pango
	x11-misc/xdg-utils
	cowork? (
		app-emulation/qemu[qemu_softmmu_targets_x86_64,slirp]
		app-emulation/virtiofsd
		|| (
			sys-firmware/edk2
			sys-firmware/edk2-bin[qemu_softmmu_targets_x86_64(+)]
		)
	)
"

QA_PREBUILT="*"

pkg_setup() {
	chromium_suid_sandbox_check_kernel_config

	if use cowork && [[ ${MERGE_TYPE} != buildonly ]]; then
		ERROR_KVM="Cowork runs its tasks in a QEMU virtual machine, so it needs KVM (and
KVM_INTEL or KVM_AMD) built into your kernel or loaded as a module."
		ERROR_VHOST_VSOCK="Cowork talks to its virtual machine over vsock, so it needs
VHOST_VSOCK built into your kernel or loaded as a module."
		CONFIG_CHECK="~KVM ~VHOST_VSOCK"
		check_extra_config
	fi
}

src_prepare() {
	default

	pushd usr/lib/${PN}/locales >/dev/null || die
	chromium_remove_language_paks
	popd >/dev/null || die

	# Cowork falls back to this copy only on Ubuntu 22.04, which has no
	# virtiofsd package; everywhere else it runs app-emulation/virtiofsd.
	rm usr/lib/${PN}/resources/virtiofsd{,.LICENSE-*} || die
}

src_install() {
	local appdir=/opt/${PN}

	mkdir -p "${ED}${appdir%/*}" || die
	cp -r usr/lib/${PN} "${ED}${appdir}" || die
	# After the copy: cp drops the xattr that XT markings use.
	pax-mark m "${ED}${appdir}/${PN}"
	fperms 4755 ${appdir}/chrome-sandbox

	dosym -r ${appdir}/${PN} /usr/bin/${PN}

	# Terminal launcher for Claude Code sessions, shipped by some builds only.
	if [[ -x usr/lib/${PN}/resources/bin/ccd ]]; then
		dosym -r ${appdir}/resources/bin/ccd /usr/bin/ccd
	fi

	insinto /usr/share
	doins -r usr/share/{applications,icons}

	# Upstream's postinst registers these from the app directory at runtime.
	local resources=usr/lib/${PN}/resources

	insinto /usr/share/mime/packages
	doins ${resources}/linux-mime/com.anthropic.Claude.xml

	insinto /usr/share/gnome-shell/search-providers
	doins ${resources}/gnome-search-provider/com.anthropic.Claude.search-provider.ini

	sed -e "s|/usr/lib/${PN}/|${EPREFIX}${appdir}/|" -e "s|/usr/bin/gjs|${EPREFIX}/usr/bin/gjs|" \
		${resources}/gnome-search-provider/com.anthropic.Claude.SearchProvider.service \
		> "${T}"/com.anthropic.Claude.SearchProvider.service || die
	insinto /usr/share/dbus-1/services
	doins "${T}"/com.anthropic.Claude.SearchProvider.service

	if use cowork; then
		# Cowork only looks for the firmware at Debian's hardcoded paths, and
		# derives the variables template from the code path. Gentoo's 2M
		# OVMF_CODE.fd is raw like Debian's; the 4M images are qcow2, which
		# Cowork can't use. No other package installs to /usr/share/OVMF.
		local fw
		for fw in OVMF_CODE.fd OVMF_VARS.fd; do
			dosym -r /usr/share/edk2/OvmfX64/${fw} /usr/share/OVMF/${fw}
		done
	fi
}

pkg_postinst() {
	xdg_pkg_postinst

	optfeature "storing the sign-in" virtual/secret-service
	optfeature "a desktop portal backend (dialogs, global shortcuts and screen capture on Wayland)" \
		sys-apps/xdg-desktop-portal-gtk kde-plasma/xdg-desktop-portal-kde sys-apps/xdg-desktop-portal-gnome
	optfeature "sandboxing Claude Code sessions" "sys-apps/bubblewrap net-misc/socat"
	optfeature "Claude Code sessions on remote hosts over SSH" virtual/ssh
	optfeature "Claude Code sessions in Git repositories" dev-vcs/git
	optfeature "GNOME Shell search integration" dev-libs/gjs

	if use cowork; then
		elog "Cowork needs read-write access to /dev/kvm and /dev/vhost-vsock."
		elog "Add yourself to the kvm group and log in again:"
		elog
		elog "  usermod -aG kvm <user>"
	fi
}
