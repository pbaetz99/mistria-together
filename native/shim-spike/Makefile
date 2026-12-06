# Spike build. `make test` builds, checks the glibc ceiling and runs the harness against the stub "original" (real) and without Steam (fake).
CC ?= gcc
CFLAGS = -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -pthread
GLIBC_MAX = 2.34# the shim gets by with 2.34 (measured); the game itself needs 2.39, the Steam Linux Runtime container has 2.41, the host more

all: libmpshim.so

libmpshim.so: shim.c flat.h
	$(CC) $(CFLAGS) -fvisibility=hidden -shared -o $@ shim.c -ldl

libsteam_api_stub.so: libsteam_api_stub.c flat.h
	$(CC) $(CFLAGS) -shared -o $@ libsteam_api_stub.c

harness: harness.c flat.h libsteam_api_stub.so
	$(CC) $(CFLAGS) -o $@ harness.c -L. -lsteam_api_stub -Wl,-rpath,'$$ORIGIN' -ldl

test: libmpshim.so harness
	@top=$$(objdump -T libmpshim.so | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1 | cut -c7-); \
	  echo "glibc ceiling of the shim: $$top (limit $(GLIBC_MAX))"; \
	  [ "$$(printf '%s\n%s\n' $$top $(GLIBC_MAX) | sort -V | tail -n 1)" = "$(GLIBC_MAX)" ] || { echo "glibc symbol too new"; exit 1; }
	@MP_SHIM_LOG=/dev/null LD_PRELOAD=$(CURDIR)/libmpshim.so ./harness real
	@MP_SHIM_LOG=/dev/null MP_LAB_FAKE_STEAM=1 LD_PRELOAD=$(CURDIR)/libmpshim.so ./harness fake

clean:
	$(RM) libmpshim.so libsteam_api_stub.so harness

.PHONY: all test clean
