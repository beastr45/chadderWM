# dwm - dynamic window manager
# See LICENSE file for copyright and license details.

include config.mk

SRC = drw.c dwm.c util.c
OBJ = ${SRC:.c=.o}

all: options chadwm

options:
	@echo dwm build options:
	@echo "CFLAGS   = ${CFLAGS}"
	@echo "LDFLAGS  = ${LDFLAGS}"
	@echo "CC       = ${CC}"

.c.o:
	${CC} -c ${CFLAGS} $<

${OBJ}: config.h config.mk

chadwm: ${OBJ}
	${CC} -o $@ ${OBJ} ${LDFLAGS}

clean:
	rm -f chadwm ${OBJ} dwm-${VERSION}.tar.gz

dist: clean
	mkdir -p dwm-${VERSION}
	cp -R LICENSE Makefile README config.h config.mk\
		dwm.1 drw.h util.h ${SRC} dwm.png transient.c dwm-${VERSION}
	tar -cf dwm-${VERSION}.tar dwm-${VERSION}
	gzip dwm-${VERSION}.tar
	rm -rf dwm-${VERSION}

install: all
	mkdir -p ${DESTDIR}${PREFIX}/bin
	cp -f chadwm dwmc ${DESTDIR}${PREFIX}/bin
	chmod 755 ${DESTDIR}${PREFIX}/bin/chadwm
	mkdir -p ${DESTDIR}${MANPREFIX}/man1
	sed "s/VERSION/${VERSION}/g" < dwm.1 > ${DESTDIR}${MANPREFIX}/man1/chadwm.1
	chmod 644 ${DESTDIR}${MANPREFIX}/man1/chadwm.1
	cp -f contrib/chadwm-session ${DESTDIR}${PREFIX}/bin
	chmod 755 ${DESTDIR}${PREFIX}/bin/chadwm-session
	mkdir -p ${DESTDIR}${XSESSIONDIR}
	cp -f contrib/chadwm.desktop ${DESTDIR}${XSESSIONDIR}/chadwm.desktop
	chmod 644 ${DESTDIR}${XSESSIONDIR}/chadwm.desktop

uninstall:
	rm -f ${DESTDIR}${PREFIX}/bin/chadwm\
 		${DESTDIR}${PREFIX}/bin/dwmc\
		${DESTDIR}${PREFIX}/bin/chadwm-session\
		${DESTDIR}${XSESSIONDIR}/chadwm.desktop\
		${DESTDIR}${MANPREFIX}/man1/chadwm.1

.PHONY: all options clean dist install uninstall)
