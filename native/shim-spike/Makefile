# Linux loader (shim). `make test` builds, checks glibc ceiling, exports and hardening, runs the channel unit test (ASan/UBSan, TSan,
# Windows size limit) and the harness against the stub "original" and a fake net part (fakenet.c): Steam not running, lab fake,
# crash marker, foreign process, callbacks, shutdown, rollback, load. `make sanitize` runs the harness with ASan/UBSan, `make tsan` with TSan.
SHELL = /bin/bash
CC ?= gcc
CFLAGS = -std=gnu11 -O2 -Wall -Wextra -Werror -fPIC -pthread
# Product build hardening (net/README.md, "Hardening of the product build"); checked by `make check-hardening`
HARD = -fstack-protector-strong -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2 -ftrivial-auto-var-init=zero
LDHARD = -Wl,-z,relro,-z,now
GLIBC_MAX = 2.34# the shim gets by with 2.34 (measured); the game itself needs 2.39, the Steam Linux Runtime container has 2.41, the host more
IMPORTS = ../expected-imports.txt
T = $(CURDIR)/t
DATA = $${XDG_DATA_HOME:-$$HOME/.local/share}/FieldsOfMistria/momi_mp

all: libmpshim.so libmpshim_labfake.so libmpgates.so

# gate A0.8, lab only, not part of `all`: LD_PRELOAD for the MOMI CLI (see the header of momi-trace.c)
libmomitrace.so: momi-trace.c
	$(CC) $(CFLAGS) -fvisibility=hidden -shared -o $@ momi-trace.c -ldl

SHIM_SRC = shim.c ../common/channel.c ../net/mp_err.c
SHIM_DEP = Makefile shim.c install_sh.h ../net/mp_err.c flat.h ../common/channel.c ../common/channel.h ../net/mpnet.h ../net/mp_err.h ../net/mp_log.h

# install.sh as a C string for the shim (the install of a staged update, AP-23 part 2)
install_sh.h: install.sh
	sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/^/"/' -e 's/$$/\\n"/' $< > $@

libmpshim.so: $(SHIM_DEP)
	$(CC) $(CFLAGS) $(HARD) -fvisibility=hidden -shared $(LDHARD) -o $@ $(SHIM_SRC) -ldl

# test build: the net part counts as proven after 1 s instead of 120 s (harness case rollback), everything else identical
libmpshim_stable1.so: $(SHIM_DEP)
	$(CC) $(CFLAGS) $(HARD) -DMP_NET_STABLE_S=1 -fvisibility=hidden -shared $(LDHARD) -o $@ $(SHIM_SRC) -ldl

# the net part's stand-in for the harness, never shipped
libmpnet_fake.so: fakenet.c ../net/mpnet.h ../net/mp_err.h ../net/mp_log.h
	$(CC) $(CFLAGS) -fvisibility=hidden -shared -o $@ fakenet.c -ldl

# the "empty net part" of the plan's lab series (20 starts and quits): the same file, loaded by the game with no FAKENET_* variable set,
# so mpnet_start/mpnet_stop only answer MP_OK and write fakenet.log. Install it as net/mpnet-<v>.so + net/current in the lab HOME.
libmpnet_empty.so: libmpnet_fake.so
	cp $< $@

libmpshim_labfake.so: labfake.c flat.h
	$(CC) $(CFLAGS) -fvisibility=hidden -shared -o $@ labfake.c

# lab-only measurement for gates A0.1/A0.2 (docs/v6-gates-2026-12-06.md), not part of the product
libmpgates.so: gates.c flat.h
	$(CC) $(CFLAGS) -fvisibility=hidden -shared -o $@ gates.c -ldl

# S23a only (gates A0.3/A0.4 on Linux with real Steam, tools/s23a-start.sh), not part of `all`, never a release or start option
libmtmeasure.so: measure.c flat.h
	$(CC) $(CFLAGS) $(HARD) -fvisibility=hidden -shared $(LDHARD) -o $@ measure.c -ldl

# test-measure: the log holds only numbers and fixed words, every character is checked, runs of 16 digits (SteamIDs) fail.
test-measure: libmtmeasure.so libsteam_api_stub.so
	@rm -rf $(T)/m && mkdir -p $(T)/m
	$(CC) $(CFLAGS) -rdynamic -o $(T)/m/FieldsOfMistria measure_test.c -L. -lsteam_api_stub -Wl,-rpath,$(CURDIR)
	@cp $(T)/m/FieldsOfMistria $(T)/m/other
	@set -e; cd $(T)/m; P=$(CURDIR)/libmtmeasure.so; \
	  STUB_INIT=0 MT_MEASURE_LOG=$$PWD/n.log MT_MEASURE_A04_S=1 MT_MEASURE_A04_DELAY_S=0 LD_PRELOAD=$$P ./FieldsOfMistria normal; \
	  STUB_INIT=0 STUB_SHUTDOWN_MS=300 MT_MEASURE_LOG=$$PWD/d.log MT_MEASURE_A04_S=60 MT_MEASURE_A04_DELAY_S=0 LD_PRELOAD=$$P ./FieldsOfMistria during; \
	  STUB_INIT=0 MT_MEASURE_LOG=$$PWD/o.log MT_MEASURE_A04_S=1 LD_PRELOAD=$$P ./other normal >/dev/null || true; \
	  [ ! -e o.log ] || { echo "FAIL foreign process wrote a log"; exit 1; }; \
	  for f in n.log d.log; do ! LC_ALL=C grep -nE '[^a-z0-9_ =.:-]|[0-9]{16}' $$f || { echo "FAIL $$f: character outside the allowed set"; exit 1; }; done; \
	  for w in 'start v=1' 'initflat r=0' 'hb s=1 ' 'gap us=' 'cb id=337 ' 'a04 start' 'a04 friends n=3 online=' 'a04 rp set ok=1' 'a04 end ' \
	           'cbids 337=5' 'shutdown enter' 'shutdown done' 'exit since_shutdown_ms='; do grep -q "$$w" n.log || { echo "FAIL n.log lacks: $$w"; exit 1; }; done; \
	  grep -q 'shutdown enter .*a04=done' n.log || { echo "FAIL normal: A0.4 should be done before the quit"; exit 1; }; \
	  grep -q 'shutdown enter .*a04=running' d.log && grep -qE 'shutdown done .* during=[1-9]' d.log || { echo "FAIL during: no calls during Shutdown"; exit 1; }; \
	  echo "test-measure: ok"
	@[ -n "$$KEEP" ] || rm -rf $(T)/m

libsteam_api_stub.so: libsteam_api_stub.c flat.h
	$(CC) $(CFLAGS) -shared -o $@ libsteam_api_stub.c

FieldsOfMistria: harness.c flat.h ../common/channel.h libsteam_api_stub.so
	$(CC) $(CFLAGS) -o $@ harness.c -L. -lsteam_api_stub -Wl,-rpath,'$$ORIGIN' -ldl

harness: FieldsOfMistria
	cp $< $@

NETCASES = callbacks shutdown rollback load update
NETRUN = env FAKENET_SO=$(CURDIR)/libmpnet_fake.so STABLE_SHIM=$(CURDIR)/libmpshim_stable1.so

CHAN = ../common/channel.c ../common/test_channel.c
test-channel:
	@mkdir -p $(T)
	$(CC) -std=c11 -Wall -Wextra -Werror -O1 -fno-builtin -fsanitize=address,undefined -pthread $(CHAN) -o $(T)/tc && $(T)/tc
	$(CC) -std=c11 -Wall -Wextra -Werror -O1 -fsanitize=thread -pthread $(CHAN) -o $(T)/tct && $(T)/tct
	$(CC) -std=c11 -Wall -Wextra -Werror -O1 -DMP_CHAN_MSG_MAX=32700u -fsanitize=address,undefined -pthread $(CHAN) -o $(T)/tcw && $(T)/tcw

check-hardening: libmpshim.so libmpshim_stable1.so
	../check-hardening.sh libmpshim.so libmpshim_stable1.so

test: all libmpshim_stable1.so libmpnet_fake.so FieldsOfMistria harness test-channel check-hardening
	@top=$$(objdump -T libmpshim.so | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1 | cut -c7-); \
	  echo "glibc ceiling of the shim: $$top (limit $(GLIBC_MAX))"; \
	  [ "$$(printf '%s\n%s\n' $$top $(GLIBC_MAX) | sort -V | tail -n 1)" = "$(GLIBC_MAX)" ] || { echo "glibc symbol too new"; exit 1; }
	@exp() { objdump -T $$1 | awk '$$2 == "g" && $$4 == ".text" {print $$NF}' | grep -E '^Steam' | sort; }; \
	  want=$$(grep -v '^#' $(IMPORTS) | sort); \
	  extra=$$(exp libmpshim.so | comm -23 - <(echo "$$want")); [ -z "$$extra" ] || { echo "shim exports Steam names the game does not import: $$extra"; exit 1; }; \
	  [ "$$(exp libmpshim_labfake.so)" = "$$want" ] || { echo "labfake exports differ from $(IMPORTS)"; exit 1; }; \
	  echo "exports: shim $$(exp libmpshim.so | tr '\n' ' ')(subset of $(IMPORTS)), labfake all $$(echo "$$want" | wc -l)"
	@rm -rf $(T)/d && mkdir -p $(T)/d/real $(T)/d/fake $(T)/d/foreign $(T)/d/marker/FieldsOfMistria/momi_mp $(addprefix $(T)/d/,$(NETCASES))
	@touch $(T)/d/marker/FieldsOfMistria/momi_mp/shim.starting
	@XDG_DATA_HOME=$(T)/d/real LD_PRELOAD=$(CURDIR)/libmpshim.so ./FieldsOfMistria real
	@XDG_DATA_HOME=$(T)/d/fake LD_PRELOAD=$(CURDIR)/libmpshim.so:$(CURDIR)/libmpshim_labfake.so ./FieldsOfMistria fake
	@XDG_DATA_HOME=$(T)/d/marker LD_PRELOAD=$(CURDIR)/libmpshim.so ./FieldsOfMistria marker
	@XDG_DATA_HOME=$(T)/d/foreign LD_PRELOAD=$(CURDIR)/libmpshim.so ./harness foreign
	@set -e; for c in $(NETCASES); do $(NETRUN) XDG_DATA_HOME=$(T)/d/$$c LD_PRELOAD=$(CURDIR)/libmpshim.so ./FieldsOfMistria $$c; done
	@rm -rf $(T)

# The harness and the loader under sanitizers (the fake net part and the stub too); ASan needs its runtime first in the list
SAN_sanitize = -fsanitize=address,undefined -fno-sanitize-recover=all
SAN_tsan = -fsanitize=thread
SANENV_sanitize = ASAN_OPTIONS=verify_asan_link_order=0:detect_leaks=0
SANENV_tsan = TSAN_OPTIONS=halt_on_error=1
sanitize tsan: %: libsteam_api_stub.so install_sh.h
	@mkdir -p $(T)/$* && cd $(T)/$* && S=$(CURDIR); K="-std=gnu11 -O1 -g -fno-omit-frame-pointer -Wall -Wextra -Werror -fPIC -pthread $(SAN_$*)"; \
	  $(CC) $$K -fvisibility=hidden -shared -DMP_NET_STABLE_S=1 -o libmpshim.so $$S/shim.c $$S/../common/channel.c $$S/../net/mp_err.c -ldl && \
	  $(CC) $$K -fvisibility=hidden -shared -o libmpnet_fake.so $$S/fakenet.c -ldl && \
	  $(CC) $$K -o FieldsOfMistria $$S/harness.c -L$$S -lsteam_api_stub -Wl,-rpath,$$S -ldl && \
	  set -e; for c in real $(NETCASES); do mkdir -p d/$$c; env $(SANENV_$*) FAKENET_SO=$$PWD/libmpnet_fake.so STABLE_SHIM=$$PWD/libmpshim.so \
	    XDG_DATA_HOME=$$PWD/d/$$c LD_PRELOAD=$$PWD/libmpshim.so ./FieldsOfMistria $$c; done
	@rm -rf $(T)/$*

# everything above in one go (S12b)
check-all: test sanitize tsan test-measure

# Lift the crash marker on purpose (plan section 5) after the cause is fixed.
shim-reset:
	rm -f "$(DATA)/shim.starting" "$(DATA)/net.running"

clean:
	$(RM) -r install_sh.h libmomitrace.so libmpshim.so libmpshim_stable1.so libmpnet_fake.so libmpnet_empty.so libmpshim_labfake.so libmpgates.so libmtmeasure.so libsteam_api_stub.so FieldsOfMistria harness $(T)

.PHONY: all check-all test test-measure test-channel check-hardening sanitize tsan shim-reset clean
