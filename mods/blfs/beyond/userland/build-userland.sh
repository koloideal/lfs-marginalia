#!/usr/bin/env bash
# Пользовательский слой поверх xorg-stack — внутри lfs-chroot (root).
# dwm/st/dmenu/slock + feh/scrot (imlib2) + tmux/htop/libevent +
# alsa-lib/utils + ranger/fzf/neofetch. Каждый пакет — под blpkg.
# Идемпотентен: при падении чинить причину и перезапускать.
set -euo pipefail

export PATH=/usr/bin:/usr/sbin:/bin:/sbin:/usr/local/bin
export MAKEFLAGS="-j$(nproc)"
SRC=/sources/blfs
CONF=/sources/blfs/userland-configs   # сюда копируется configs/ из мода
mkdir -p "$SRC"

die()  { echo "FAIL: $*" >&2; exit 1; }
step() { printf '\n════════ %s  %s\n' "$(date +%T)" "$*"; }
installed() { [ -f "/var/lib/blpkg/$1.files" ]; }
fetch() { [ -f "$SRC/${1##*/}" ] || wget -nv -c -P "$SRC" "$1" || die "wget $1"; }

extract() { # tarball -> печатает распакованную директорию
  local tb=$1 d
  d=$(mktemp -d /tmp/pkg.XXXXXX)
  tar -xf "$SRC/$tb" -C "$d" --strip-components=1
  echo "$d"
}

# autotools-пакет: conf_pkg <манифест> <tarball> [configure args]
conf_pkg() {
  local name=$1 tb=$2 d; shift 2
  installed "$name" && { step "$name — уже собран"; return; }
  step "$name"
  d=$(extract "$tb")
  ( cd "$d" && ./configure --prefix=/usr --sysconfdir=/etc \
      --localstatedir=/var --disable-static "$@" && make ) || die "configure/make $name"
  blpkg begin "$name"
  ( cd "$d" && make install ) || die "install $name"
  blpkg end "$name"
  rm -rf "$d" && /sbin/ldconfig
}

# suckless-пакет: sl_pkg <манифест> <tarball> <config.h>
sl_pkg() {
  local name=$1 tb=$2 cfg=$3 d
  installed "$name" && { step "$name — уже собран"; return; }
  step "$name"
  d=$(extract "$tb")
  cp "$CONF/$cfg" "$d/config.h"
  ( cd "$d" && make CC=cc ) || die "make $name"
  blpkg begin "$name"
  ( cd "$d" && make CC=cc PREFIX=/usr/local install ) || die "install $name"
  blpkg end "$name"
  rm -rf "$d" && /sbin/ldconfig
}

################## 1. imlib2-цепочка: jpeg → imlib2 → feh/scrot #############

fetch https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.1.2/libjpeg-turbo-3.1.2.tar.gz
if ! installed libjpeg-turbo-3.1.2; then
  step "libjpeg-turbo-3.1.2"
  d=$(extract libjpeg-turbo-3.1.2.tar.gz)
  ( cd "$d" && cmake -B build -DCMAKE_INSTALL_PREFIX=/usr \
      -DCMAKE_BUILD_TYPE=RELEASE -DENABLE_STATIC=FALSE \
      -DCMAKE_INSTALL_DEFAULT_LIBDIR=/usr/lib \
      -DCMAKE_INSTALL_DOCDIR=/usr/share/doc/libjpeg-turbo-3.1.2 \
    && cmake --build build ) || die libjpeg
  blpkg begin libjpeg-turbo-3.1.2
  ( cd "$d" && cmake --install build ) || die "libjpeg install"
  blpkg end libjpeg-turbo-3.1.2
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://downloads.sourceforge.net/enlightenment/imlib2-1.12.5.tar.xz
conf_pkg imlib2-1.12.5 imlib2-1.12.5.tar.xz

fetch https://feh.finalrewind.org/feh-3.11.2.tar.bz2
if ! installed feh-3.11.2; then
  step "feh-3.11.2"
  d=$(extract feh-3.11.2.tar.bz2)
  ( cd "$d" && make PREFIX=/usr/local exif=0 curl=0 ) || die feh
  blpkg begin feh-3.11.2
  ( cd "$d" && make PREFIX=/usr/local exif=0 curl=0 install ) || die "feh install"
  blpkg end feh-3.11.2
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://github.com/resurrecting-open-source-projects/scrot/releases/download/1.12.1/scrot-1.12.1.tar.gz
conf_pkg scrot-1.12.1 scrot-1.12.1.tar.gz --prefix=/usr/local

################## 2. tmux/htop #############################################

fetch https://github.com/libevent/libevent/releases/download/release-2.1.12-stable/libevent-2.1.12-stable.tar.gz
conf_pkg libevent-2.1.12 libevent-2.1.12-stable.tar.gz

fetch https://github.com/tmux/tmux/releases/download/3.5a/tmux-3.5a.tar.gz
conf_pkg tmux-3.5a tmux-3.5a.tar.gz --prefix=/usr/local

fetch https://github.com/htop-dev/htop/releases/download/3.4.1/htop-3.4.1.tar.xz
conf_pkg htop-3.4.1 htop-3.4.1.tar.xz --prefix=/usr/local

################## 3. звук: alsa-lib → alsa-utils ###########################

fetch https://www.alsa-project.org/files/pub/lib/alsa-lib-1.2.14.tar.bz2
conf_pkg alsa-lib-1.2.14 alsa-lib-1.2.14.tar.bz2

fetch https://www.alsa-project.org/files/pub/utils/alsa-utils-1.2.14.tar.bz2
conf_pkg alsa-utils-1.2.14 alsa-utils-1.2.14.tar.bz2 --with-curses=ncursesw --prefix=/usr/local

################## 4. suckless ##############################################

fetch https://dl.suckless.org/dwm/dwm-6.6.tar.gz
sl_pkg dwm-6.6 dwm-6.6.tar.gz dwm-config.h

fetch https://dl.suckless.org/st/st-0.9.3.tar.gz
sl_pkg st-0.9.3 st-0.9.3.tar.gz st-config.h

fetch https://dl.suckless.org/tools/dmenu-5.4.tar.gz
sl_pkg dmenu-5.4 dmenu-5.4.tar.gz dmenu-config.h

fetch https://dl.suckless.org/tools/slock-1.6.tar.gz
if ! installed slock-1.6; then
  step "slock-1.6"
  d=$(extract slock-1.6.tar.gz)
  cp "$CONF/slock-config.h" "$d/config.h"
  ( cd "$d" && make CC=cc ) || die slock
  blpkg begin slock-1.6
  ( cd "$d" && make CC=cc PREFIX=/usr/local install ) || die "slock install"
  blpkg end slock-1.6
  # без PAM slock читает /etc/shadow — нужен suid
  chmod u+s /usr/local/bin/slock
  rm -rf "$d" && /sbin/ldconfig
fi

################## 5. ranger/fzf/neofetch ###################################

if ! installed ranger-fm; then
  step "ranger-fm (pip)"
  pip3 install --root-user-action=ignore ranger-fm || die ranger
fi

fetch https://github.com/junegunn/fzf/releases/download/v0.67.0/fzf-0.67.0-linux_amd64.tar.gz
if ! installed fzf-0.67.0; then
  step "fzf-0.67.0 (бинарник)"
  blpkg begin fzf-0.67.0
  tar -xzf "$SRC/fzf-0.67.0-linux_amd64.tar.gz" -C /tmp
  install -m755 /tmp/fzf /usr/local/bin/fzf
  rm -f /tmp/fzf
  blpkg end fzf-0.67.0
fi

fetch https://github.com/dylanaraps/neofetch/archive/refs/tags/7.1.0.tar.gz
if ! installed neofetch-7.1.0; then
  step "neofetch-7.1.0 (скрипт)"
  d=$(extract 7.1.0.tar.gz)
  blpkg begin neofetch-7.1.0
  install -m755 "$d/neofetch" /usr/local/bin/neofetch
  blpkg end neofetch-7.1.0
  rm -rf "$d"
fi

fetch https://github.com/areofyl/fetch/archive/refs/heads/main.tar.gz
if ! installed fetch-3.0.0; then
  step "fetch-3.0.0 (3D ASCII лого + sysinfo)"
  d=$(extract main.tar.gz)
  blpkg begin fetch-3.0.0
  ( cd "$d"/fetch-main && make CC=cc && make PREFIX=/usr/local install ) \
    || die "fetch"
  blpkg end fetch-3.0.0
  rm -rf "$d"
fi

fetch https://github.com/pavelc4/rfxh/archive/refs/heads/main.tar.gz
if ! installed rfxh-main; then
  step "rfxh (C++20, 3D ASCII fetch; требует clang 18+ — тот, что для Mesa)"
  d=$(extract main.tar.gz)
  patch -d "$d"/rfxh-main -p1 < "$CONF/rfxh-center.patch" || die "rfxh patch"
  blpkg begin rfxh-main
  ( cd "$d"/rfxh-main && \
      CC=clang CXX=clang++ cmake -B build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release && \
      cmake --build build && \
      install -m755 build/rfxh /usr/local/bin/rfxh ) || die "rfxh"
  blpkg end rfxh-main
  rm -rf "$d"
fi

fetch https://github.com/fastfetch-cli/fastfetch/archive/refs/tags/2.73.1.tar.gz
if ! installed fastfetch-2.73.1; then
  step "fastfetch-2.73.1 (547 лого для fetch/rfxh)"
  d=$(extract 2.73.1.tar.gz)
  blpkg begin fastfetch-2.73.1
  ( cd "$d"/fastfetch-2.73.1 && \
      cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr/local -DBUILD_TESTS=OFF && \
      cmake --build build && \
      cmake --install build ) || die "fastfetch"
  blpkg end fastfetch-2.73.1
  rm -rf "$d"
fi

################## 6. fontconfig: разрешить bitmap (terminus OTB) ###########

if [ -e /etc/fonts/conf.d/70-no-bitmaps-except-emoji.conf ] || \
   [ ! -e /etc/fonts/conf.d/70-yes-bitmaps.conf ]; then
  step "fontconfig: включить bitmap-шрифты"
  rm -f /etc/fonts/conf.d/70-no-bitmaps-except-emoji.conf \
        /etc/fonts/conf.d/70-no-bitmaps.conf \
        /etc/fonts/conf.d/70-no-bitmaps-and-emoji.conf
  ln -sf /usr/share/fontconfig/conf.avail/70-yes-bitmaps.conf \
         /etc/fonts/conf.d/70-yes-bitmaps.conf
fi
fc-cache -f >/dev/null 2>&1 || true

step "ГОТОВО — пользовательский слой собран"
blpkg list | tail -30
