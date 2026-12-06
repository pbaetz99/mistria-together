# Linux shim. `make test` builds, checks glibc ceiling and exports, runs the channel unit test (ASan/UBSan, TSan, Windows size
# limit) and the harness against the stub "original": Steam not running, lab fake, crash marker, foreign process.
SHELL = /bin/bash
CC ?= gcc
CFLAGS = -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -pthread
GLIBC_MAX = 2.34# the shim gets by with 2.34 (measured); the game itself needs 2.39, the Steam Linux Runtime container has 2.41, the host more
IMPORTS = ../expected-imports.txt
T = $(CURDIR)/t
DATA = $${XDG_DATA_HOME:-$$HOME/.local/share}/FieldsOfMistria/momi_mp

all: libmpshim.so libmpshim_labfake.so libmpgates.so

libmpshim.so: shim.c flat.h ../common/channel.c ../common/channel.h
	$(CC) $(CFLAGS) -fvisibility=hidden -shared -o $@ shim.c ../common/channel.c -ldl

libmpshim_labfake.so: labfake.c flat.h
	$(CC) $(CFLAGS) -fvisibility=hidden -shared -o $@ labfake.c

# lab-only measurement for gates A0.1/A0.2 (docs/v6-gates-2026-12-06.md), not part of the product
libmpgates.so: gates.c flat.h
	$(CC) $(CFLAGS) -fvisibility=hidden -shared -o $@ gates.c -ldl

libsteam_api_stub.so: libsteam_api_stub.c flat.h
	$(CC) $(CFLAGS) -shared -o $@ libsteam_api_stub.c

FieldsOfMistria: harness.c flat.h ../common/channel.h libsteam_api_stub.so
	$(CC) $(CFLAGS) -o $@ harness.c -L. -lsteam_api_stub -Wl,-rpath,'$$ORIGIN' -ldl

harness: FieldsOfMistria
	cp $< $@

CHAN = ../common/channel.c ../common/test_channel.c
test-channel:
	@mkdir -p $(T)
	$(CC) -std=c11 -Wall -Wextra -Werror -O1 -fno-builtin -fsanitize=address,undefined -pthread $(CHAN) -o $(T)/tc && $(T)/tc
	$(CC) -std=c11 -Wall -Wextra -Werror -O1 -fsanitize=thread -pthread $(CHAN) -o $(T)/tct && $(T)/tct
	$(CC) -std=c11 -Wall -Wextra -Werror -O1 -DMP_CHAN_MSG_MAX=32700u -fsanitize=address,undefined -pthread $(CHAN) -o $(T)/tcw && $(T)/tcw

test: all FieldsOfMistria harness test-channel
	@top=$$(objdump -T libmpshim.so | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1 | cut -c7-); \
	  echo "glibc ceiling of the shim: $$top (limit $(GLIBC_MAX))"; \
	  [ "$$(printf '%s\n%s\n' $$top $(GLIBC_MAX) | sort -V | tail -n 1)" = "$(GLIBC_MAX)" ] || { echo "glibc symbol too new"; exit 1; }
	@exp() { objdump -T $$1 | awk '$$2 == "g" && $$4 == ".text" {print $$NF}' | grep -E '^Steam' | sort; }; \
	  want=$$(grep -v '^#' $(IMPORTS) | sort); \
	  extra=$$(exp libmpshim.so | comm -23 - <(echo "$$want")); [ -z "$$extra" ] || { echo "shim exports Steam names the game does not import: $$extra"; exit 1; }; \
	  [ "$$(exp libmpshim_labfake.so)" = "$$want" ] || { echo "labfake exports differ from $(IMPORTS)"; exit 1; }; \
	  echo "exports: shim $$(exp libmpshim.so | tr '\n' ' ')(subset of $(IMPORTS)), labfake all $$(echo "$$want" | wc -l)"
	@rm -rf $(T)/d && mkdir -p $(T)/d/real $(T)/d/fake $(T)/d/foreign $(T)/d/marker/FieldsOfMistria/momi_mp
	@touch $(T)/d/marker/FieldsOfMistria/momi_mp/shim.starting
	@XDG_DATA_HOME=$(T)/d/real LD_PRELOAD=$(CURDIR)/libmpshim.so ./FieldsOfMistria real
	@XDG_DATA_HOME=$(T)/d/fake LD_PRELOAD=$(CURDIR)/libmpshim.so:$(CURDIR)/libmpshim_labfake.so ./FieldsOfMistria fake
	@XDG_DATA_HOME=$(T)/d/marker LD_PRELOAD=$(CURDIR)/libmpshim.so ./FieldsOfMistria marker
	@XDG_DATA_HOME=$(T)/d/foreign LD_PRELOAD=$(CURDIR)/libmpshim.so ./harness foreign
	@rm -rf $(T)

# Lift the crash marker on purpose (plan section 5) after the cause is fixed.
shim-reset:
	rm -f "$(DATA)/shim.starting"

clean:
	$(RM) -r libmpshim.so libmpshim_labfake.so libmpgates.so libsteam_api_stub.so FieldsOfMistria harness $(T)

.PHONY: all test test-channel shim-reset clean
