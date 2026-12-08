# Net part (docs/PLAN-V6-INPROCESS.md, AP1). Every *.c here, tests/test_*.c and fuzz/fuzz_*.c are picked up by wildcard, so
# wave-1 packages add files without touching this Makefile.
#   make            libmpnet.so (product flags)
#   make test       glibc ceiling and export check of libmpnet.so, then every tests/test_*.c with ASan/UBSan and with product flags
#                   (stack leftover checks only see real stack frames, not ASan's fake stack)
#   make tsan       every tests/test_*.c with TSan
#   make fuzz-smoke every fuzz/fuzz_*.c for FUZZ_SECONDS (seeds from fuzz/corpus/<name>/ if present; a finding is saved as build/fuzz/<name>-crash-*)
SHELL = /bin/bash
CC = clang
GLIBC_MAX = 2.34# same ceiling as the shim (shim-spike/Makefile)
FUZZ_SECONDS ?= 30
B = build
TP = ../third_party

LIB_SRC = $(filter-out %_win.c,$(wildcard *.c))# *_win.c (plat_win.c, install_win.c) belong to the Windows build (AP3)
TP_SRC = monocypher/monocypher.c monocypher/optional/monocypher-ed25519.c \
         $(patsubst $(TP)/%,%,$(wildcard $(TP)/bearssl/src/int/*.c $(TP)/bearssl/src/hash/*.c $(TP)/bearssl/src/codec/*.c))
HDR = $(wildcard *.h)
TESTS = $(patsubst tests/%.c,%,$(wildcard tests/test_*.c))
FUZZERS = $(patsubst fuzz/%.c,%,$(wildcard fuzz/fuzz_*.c))

INC = -I$(TP)/monocypher -I$(TP)/monocypher/optional -I$(TP)/bearssl/inc -I$(TP)/bearssl/src
# -Wvla and the frame limit keep buffers fixed and off the stack (README.md rules)
WARN = -Wall -Wextra -Werror -Wshadow -Wvla -Wframe-larger-than=16384
DBG = -std=c11 -O1 -g -fno-omit-frame-pointer -pthread $(INC)
ASAN = -fsanitize=address,undefined -fno-sanitize-recover=all

# product hardening (README.md "Härtung des Produktbaus"); ../check-hardening.sh checks the result in the ELF. -U first: some distros
# define _FORTIFY_SOURCE themselves and a second definition is an error. -ftrivial-auto-var-init=zero: an uninitialised local reads
# as zero, not as what an earlier call left on the stack.
HARD = -fstack-protector-strong -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2 -ftrivial-auto-var-init=zero
LDHARD = -Wl,-z,relro,-z,now
CF_prod = -std=c11 -O2 -fPIC -fvisibility=hidden -pthread $(HARD) $(INC)
CF_asan = $(DBG) $(ASAN)
CF_tsan = $(DBG) -fsanitize=thread
CF_fuzz = $(DBG) $(ASAN) -fsanitize=fuzzer-no-link

all: libmpnet.so

# one object tree and archive per flavour; third-party code keeps upstream warnings visible but never fails the build
define FLAVOR
$(B)/$(1)/%.o: %.c $(HDR)
	@mkdir -p $$(@D) && $$(CC) $$(CF_$(1)) $$(WARN) -c $$< -o $$@
$(B)/$(1)/tp/%.o: $(TP)/%.c
	@mkdir -p $$(@D) && $$(CC) $$(CF_$(1)) -Wall -c $$< -o $$@
$(B)/$(1)/libnet.a: $(addprefix $(B)/$(1)/,$(LIB_SRC:.c=.o)) $(addprefix $(B)/$(1)/tp/,$(TP_SRC:.c=.o))
	@rm -f $$@ && ar rcs $$@ $$^
$(B)/$(1)/bin/%: tests/%.c $(B)/$(1)/libnet.a $(HDR) $(wildcard tests/*.h)
	@mkdir -p $$(@D) && $$(CC) $$(CF_$(1)) $$(WARN) $$< $(B)/$(1)/libnet.a -o $$@
endef
$(foreach f,prod asan tsan fuzz,$(eval $(call FLAVOR,$(f))))

libmpnet.so: $(B)/prod/libnet.a
	$(CC) -shared -pthread -Wl,--no-undefined $(LDHARD) -o $@ -Wl,--whole-archive $< -Wl,--no-whole-archive

$(B)/fuzz/fz/%: fuzz/%.c $(B)/fuzz/libnet.a $(HDR)
	@mkdir -p $(@D) && $(CC) $(DBG) $(WARN) $(ASAN) -fsanitize=fuzzer $< $(B)/fuzz/libnet.a -o $@

# mpnet.h and session.h must lay out the same for Windows; freestanding like ../shim-windows/build.md, the full Windows build is AP3
$(B)/win/test_abi.obj: tests/test_abi.c $(HDR)
	@mkdir -p $(@D) && $(CC) --target=x86_64-pc-windows-msvc -ffreestanding -fno-builtin -std=c11 $(WARN) -c $< -o $@

check-hardening: libmpnet.so
	../check-hardening.sh libmpnet.so

test: libmpnet.so check-hardening $(addprefix $(B)/asan/bin/,$(TESTS)) $(addprefix $(B)/prod/bin/,$(TESTS)) $(B)/win/test_abi.obj
	@top=$$(objdump -T libmpnet.so | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1 | cut -c7-); \
	  echo "glibc ceiling of libmpnet.so: $$top (limit $(GLIBC_MAX))"; \
	  [ "$$(printf '%s\n%s\n' $$top $(GLIBC_MAX) | sort -V | tail -n 1)" = "$(GLIBC_MAX)" ] || { echo "glibc symbol too new"; exit 1; }
	@steam=$$(objdump -T libmpnet.so | awk '$$2 == "g" && $$4 == ".text" {print $$NF}' | grep -E '^Steam' || true); \
	  [ -z "$$steam" ] || { echo "libmpnet.so must not export Steam names (the loader owns ../expected-imports.txt): $$steam"; exit 1; }
	@set -e; for t in $(TESTS); do $(B)/asan/bin/$$t; $(B)/prod/bin/$$t > /dev/null; done

tsan: $(addprefix $(B)/tsan/bin/,$(TESTS))
	@set -e; for t in $(TESTS); do $(B)/tsan/bin/$$t; done

fuzz-smoke: $(addprefix $(B)/fuzz/fz/,$(FUZZERS))
	@set -e; for f in $(FUZZERS); do \
	  c=$(B)/fuzz/corpus/$$f; mkdir -p $$c; seeds=; [ -d fuzz/corpus/$$f ] && seeds=fuzz/corpus/$$f; \
	  $(B)/fuzz/fz/$$f -max_total_time=$(FUZZ_SECONDS) -print_final_stats=1 -artifact_prefix=$(B)/fuzz/$$f- $$c $$seeds > $(B)/fuzz/$$f.log 2>&1 \
	    || { tail -n 40 $(B)/fuzz/$$f.log; echo "$$f: FINDING"; exit 1; }; \
	  echo "$$f: $$(grep -o 'stat::number_of_executed_units: *[0-9]*' $(B)/fuzz/$$f.log | grep -o '[0-9]*$$') runs in $(FUZZ_SECONDS) s, no finding"; \
	done

clean:
	$(RM) -r $(B) libmpnet.so

.PHONY: all test check-hardening tsan fuzz-smoke clean
.SECONDARY:
