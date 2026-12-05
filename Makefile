PREFIX ?= /usr
FOUNDATION ?= foundation
OUT ?= build
FOUNDATIONC ?= foundationc
SCRATCH ?= $(CURDIR)/.test

.PHONY: all build test check install clean

all: build

build:
	$(FOUNDATION) build . -o $(OUT)

test:
	rm -rf $(SCRATCH) && mkdir -p $(SCRATCH)
	TMPDIR=$(SCRATCH) $(FOUNDATION) test .
	rm -rf $(SCRATCH)

check:
	$(FOUNDATIONC) format --check core && $(FOUNDATIONC) lint core
	$(FOUNDATIONC) format --check sinty-cored && $(FOUNDATIONC) lint sinty-cored
	$(FOUNDATIONC) format --check sinty-screen && $(FOUNDATIONC) lint sinty-screen
	$(FOUNDATIONC) format --check sinty-v4l2-proxy && $(FOUNDATIONC) lint sinty-v4l2-proxy

install: build
	install -Dm755 $(OUT)/sinty-cored $(DESTDIR)$(PREFIX)/libexec/sinty-cored
	install -Dm755 $(OUT)/sinty-screen $(DESTDIR)$(PREFIX)/bin/sinty-screen
	install -Dm755 $(OUT)/sinty-v4l2-proxy $(DESTDIR)$(PREFIX)/libexec/sinty-v4l2-proxy
	install -Dm644 packaging/sinty-cored.service $(DESTDIR)$(PREFIX)/lib/systemd/system/sinty-cored.service
	install -Dm644 packaging/sinty-screen.service $(DESTDIR)$(PREFIX)/lib/systemd/system/sinty-screen.service
	install -Dm644 packaging/sinty-cored.conf $(DESTDIR)$(PREFIX)/share/dbus-1/system.d/sinty-cored.conf
	install -Dm644 packaging/sinty-core.firewall.json $(DESTDIR)$(PREFIX)/share/sinty-firewalld/services/sinty-core.json

clean:
	rm -rf $(OUT) $(SCRATCH)
