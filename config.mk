# dwm version
VERSION = 6.5

# Customize below to fit your system

# paths
PREFIX = /usr/local
MANPREFIX = ${PREFIX}/share/man
# display managers only read /usr/share/xsessions, not /usr/local/share
XSESSIONDIR = /usr/share/xsessions
#KVMLIB = -lkvm

# Libraries are located with pkg-config so the build works unmodified on
# Fedora, Arch, Debian, ... (no hard-coded /usr/X11R6 or freetype2 paths).
# Fedora build deps:
#   sudo dnf install gcc make pkgconf-pkg-config libX11-devel libXft-devel \
#     libXinerama-devel libXrender-devel libxcb-devel imlib2-devel \
#     fontconfig-devel freetype-devel
PKG_CONFIG = pkg-config
PKGS = x11 x11-xcb xcb xcb-res xft xrender fontconfig freetype2 imlib2

# Xinerama, comment if you don't want it
XINERAMAPKG   = xinerama
XINERAMAFLAGS = -DXINERAMA

# OpenBSD (uncomment)
#MANPREFIX = ${PREFIX}/man

# includes and libs
INCS = `${PKG_CONFIG} --cflags ${PKGS} ${XINERAMAPKG}`
LIBS = `${PKG_CONFIG} --libs ${PKGS} ${XINERAMAPKG}` ${KVMLIB}

# flags
CPPFLAGS = -D_DEFAULT_SOURCE -D_BSD_SOURCE -D_XOPEN_SOURCE=700L -DVERSION=\"${VERSION}\" ${XINERAMAFLAGS} -Wno-unused-function
CFLAGS   = -g -std=c99 -pedantic -Wall -O0 ${INCS} ${CPPFLAGS}
# CFLAGS   = -std=c99 -pedantic -Wall -Wno-deprecated-declarations -O3 -march=native ${INCS} ${CPPFLAGS}
LDFLAGS  = ${LIBS}

# Solaris
#CFLAGS = -fast ${INCS} -DVERSION=\"${VERSION}\"
#LDFLAGS = ${LIBS}

# compiler and linker
CC = cc
