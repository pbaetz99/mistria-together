# Net part (docs/PLAN-V6-INPROCESS.md, AP1). Every *.c here, tests/test_*.c and fuzz/fuzz_*.c are picked up by wildcard, so
# wave-1 packages add files without touching this Makefile.
#   make            libmpnet.so (product flags)
#   make test       glibc ceiling and export check of libmpnet.so, then every tests/test_*.c with ASan/UBSan and with product flags
#                   (stack leftover checks only see real stack frames, not ASan's fake stack)
#   make tsan       every tests/test_*.c with TSan
#   make win        Windows build/win/mpnet.dll (clang + lld-link, freestanding) with import and hardening checks (AP3)
#   make test-win   build/win/bin/*.exe, run under Wine when there is one (else built, not run, said so)
#   make check-winapi  win/winapi.h against Wine's copy of the real Windows headers (compile only)
#   make check-momi-pin  the MOMI hash in install_win.c against tools/windows/Common.ps1
#   make check-all  test, tsan, win, test-win, check-winapi, check-momi-pin, ../shim-windows test (Wine), fuzz-smoke
#   make fuzz-smoke every fuzz/fuzz_*.c for FUZZ_SECONDS (seeds from fuzz/corpus/<name>/ if present; a finding is saved as build/fuzz/<name>-crash-*)
SHELL = /bin/bash
CC = clang
GLIBC_MAX = 2.34# same ceiling as the shim (shim-spike/Makefile)
FUZZ_SECONDS ?= 30
B = build
TP = ../third_party

LIB_SRC = $(filter-out %_win.c,$(wildcard *.c))# *_win.c (plat_win.c, plat_proc_win.c, install_win.c) belong to the Windows build (AP3)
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

# product hardening (README.md "Hardening of the product build"); ../check-hardening.sh checks the result in the ELF. -U first: some distros
# define _FORTIFY_SOURCE themselves and a second definition is an error. -ftrivial-auto-var-init=zero: an uninitialised local reads
# as zero, not as what an earlier call left on the stack.
HARD = -fstack-protector-strong -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2 -ftrivial-auto-var-init=zero
LDHARD = -Wl,-z,relro,-z,now
CF_prod = -std=c11 -O2 -fPIC -fvisibility=hidden -pthread $(HARD) $(INC)
CF_asan = $(DBG) $(ASAN)
CF_tsan = $(DBG) -fsanitize=thread
CF_fuzz = $(DBG) $(ASAN) -fsanitize=fuzzer-no-link
# vendored code is not what the fuzzers look at: no coverage counters there (they made every bignum multiply 3x slower)
CFTP_prod = $(CF_prod)
CFTP_asan = $(CF_asan)
CFTP_tsan = $(CF_tsan)
CFTP_fuzz = $(DBG) $(ASAN)

all: libmpnet.so

# one object tree and archive per flavour; third-party code keeps upstream warnings visible but never fails the build
define FLAVOR
$(B)/$(1)/%.o: %.c $(HDR)
	@mkdir -p $$(@D) && $$(CC) $$(CF_$(1)) $$(WARN) -c $$< -o $$@
$(B)/$(1)/tp/%.o: $(TP)/%.c
	@mkdir -p $$(@D) && $$(CC) $$(CFTP_$(1)) -Wall -c $$< -o $$@
$(B)/$(1)/libnet.a: $(addprefix $(B)/$(1)/,$(LIB_SRC:.c=.o)) $(addprefix $(B)/$(1)/tp/,$(TP_SRC:.c=.o))
	@rm -f $$@ && ar rcs $$@ $$^
$(B)/$(1)/bin/%: tests/%.c $(B)/$(1)/libnet.a $(HDR) $(wildcard tests/*.h)
	@mkdir -p $$(@D) && $$(CC) $$(CF_$(1)) $$(WARN) $$< $(B)/$(1)/libnet.a -o $$@
endef
$(foreach f,prod asan tsan fuzz,$(eval $(call FLAVOR,$(f))))

libmpnet.so: $(B)/prod/libnet.a
	$(CC) -shared -pthread -Wl,--no-undefined $(LDHARD) -o $@ -Wl,--whole-archive $< -Wl,--no-whole-archive

# LAB ONLY (S17b): the net part with the lab Steam double (../shim-spike/labsteam.c, set up by MT_LAB_STEAM) for two lab games
# over the shim; never shipped. net_main.c is built again with -DMP_LAB_STEAM, the archive's copy is then not pulled in.
libmpnet_lab.so: $(B)/prod/libnet.a net_main.c ../shim-spike/labsteam.c ../shim-spike/labfake_msgs.c $(HDR)
	$(CC) $(CF_prod) $(WARN) -DMP_LAB_STEAM -shared -pthread -Wl,--no-undefined $(LDHARD) -o $@ net_main.c ../shim-spike/labsteam.c $<

# LAB ONLY (AP-23): the net part with the test key and a GitHub stand-in on 127.0.0.1 (MT_LAB_UPDATE_BASE); never shipped
libmpnet_labupd.so: $(B)/prod/libnet.a update.c update_verify.c https.c https_linux.c net_main.c $(HDR)
	$(CC) $(CF_prod) $(WARN) -DMP_LAB_UPDATE $(if $(LAB_NET_VERSION),-DMP_NET_VERSION='"$(LAB_NET_VERSION)"') -shared -pthread -Wl,--no-undefined $(LDHARD) -o $@ update.c update_verify.c https.c https_linux.c net_main.c $<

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
	  $(B)/fuzz/fz/$$f -max_total_time=$(FUZZ_SECONDS) -max_len=4096 -len_control=0 -print_final_stats=1 -artifact_prefix=$(B)/fuzz/$$f- $$c $$seeds > $(B)/fuzz/$$f.log 2>&1 \
	    || { tail -n 40 $(B)/fuzz/$$f.log; echo "$$f: FINDING"; exit 1; }; \
	  echo "$$f: $$(grep -o 'stat::number_of_executed_units: *[0-9]*' $(B)/fuzz/$$f.log | grep -o '[0-9]*$$') runs in $(FUZZ_SECONDS) s, no finding"; \
	done

# ---------- Windows build (AP3, S10a): freestanding clang + lld-link like ../shim-windows/build.md, no CRT, no windows.h ----------
# Imports only KERNEL32, WS2_32, bcrypt and WINHTTP (update download, U-3): the import libraries are made from win/allowed-imports.txt, so an unlisted call cannot link.
# win/include/ replaces the libc headers, so a libc function that rt_win.c does not supply fails at compile time, not at load time.
W = $(B)/win
WCC = $(CC) --target=x86_64-pc-windows-msvc
# The install step (S20) is part of mpnet.dll since AP-23 part 2: it runs in the helper after the game ended (install_helper_win.c,
# rundll32), never in the game. Gate A0.5 (what Defender and Smart App Control make of the child processes) needs the VM.
WINSTALL =
WSRC = $(filter-out %_linux.c,$(wildcard *.c))
WINC = -nostdinc -isystem $(shell $(CC) -print-resource-dir)/include -Iwin/include $(INC)
# product hardening (README, Hardening of the product build): /GS cookie (win/rt_win.c supplies it), CFG checks, zeroed locals
WCF = -ffreestanding -fno-builtin -fshort-wchar -std=c11 -O2 $(WINC) -fstack-protector-strong -ftrivial-auto-var-init=zero -Xclang -cfguard
WLD = /nodefaultlib /dynamicbase /nxcompat /highentropyva /largeaddressaware /guard:cf
WLIBS = $(addprefix $(W)/imp/,KERNEL32.lib WS2_32.lib bcrypt.lib WINHTTP.lib)
WOBJ = $(addprefix $(W)/,$(WSRC:.c=.obj)) $(addprefix $(W)/tp/,$(TP_SRC:.c=.obj)) $(W)/rt_win.obj
WIOBJ = $(addprefix $(W)/,$(WINSTALL:.c=.obj))

$(W)/%.obj: %.c $(HDR) $(wildcard win/*.h)
	@mkdir -p $(@D) && $(WCC) $(WCF) $(WARN) -c $< -o $@
$(W)/tp/%.obj: $(TP)/%.c
	@mkdir -p $(@D) && $(WCC) $(WCF) -Wall -c $< -o $@
$(W)/rt_win.obj: win/rt_win.c win/minifmt.c $(wildcard win/*.h)
	@mkdir -p $(@D) && $(WCC) $(WCF) $(WARN) -c $< -o $@
$(W)/test_rt.obj: win/test_rt.c $(wildcard win/*.h)
	@mkdir -p $(@D) && $(WCC) $(WCF) $(WARN) -c $< -o $@
$(W)/tests/%.obj: tests/%.c $(HDR) $(wildcard tests/*.h win/*.h)
	@mkdir -p $(@D) && $(WCC) $(WCF) $(WARN) -c $< -o $@
$(W)/tests/%.obj: win/tests/%.c $(HDR) $(wildcard tests/*.h win/*.h)
	@mkdir -p $(@D) && $(WCC) $(WCF) -Wall -Wextra -Werror -Wshadow -c $< -o $@
$(W)/imp/%.lib: win/allowed-imports.txt
	@mkdir -p $(@D) && { echo "LIBRARY $*.dll"; echo EXPORTS; awk -v d=$* '$$1 == d {print $$2}' win/allowed-imports.txt; } > $(@D)/$*.def \
	  && llvm-dlltool -m i386:x86-64 -d $(@D)/$*.def -l $@

$(W)/mpnet.dll: $(WOBJ) $(WLIBS)
	@lld-link /dll /entry:DllMain $(WLD) /noimplib /out:$@ $(WOBJ) $(WLIBS)
# a test program: the whole net part, the install step and the test runtime (console, malloc), linked as a console program
$(W)/bin/%.exe: $(W)/tests/%.obj $(WOBJ) $(WIOBJ) $(W)/test_rt.obj $(WLIBS)
	@mkdir -p $(@D) && lld-link /subsystem:console /entry:mainCRTStartup $(WLD) /out:$@ $< $(WOBJ) $(WIOBJ) $(W)/test_rt.obj $(WLIBS)

WTESTS = test_install test_zipcheck test_plat test_plat_fs test_bundle test_bundle_golden test_update test_minifmt test_rtwin loadtest test_base test_codec test_crypto test_handshake test_json test_guard test_lnl_chan test_udp test_files test_auto test_chan test_chan_dual test_snapshot test_crash test_diag test_figure test_invite test_steam test_steam_flat test_artbuild test_artrun
$(W)/bin/loadtest.exe: $(W)/mpnet.dll
# test_install (S20): fakemomi.exe stands in for MOMI; pe/ holds a program that imports three functions from steam_api64.dll,
# a loader that exports them and one that lacks one (win/tests/pe_fix.c, never run)
WPE = $(W)/bin/pe
WFIX = $(W)/bin/fakemomi.exe $(addprefix $(WPE)/,game.exe loader_good.dll loader_bad.dll)
$(WPE)/steam_api64.lib:
	@mkdir -p $(@D) && printf 'LIBRARY steam_api64.dll\nEXPORTS\nSteamAPI_InitFlat\nSteamAPI_Shutdown\nSteamAPI_RunCallbacks\n' > $(WPE)/steam_api64.def \
	  && llvm-dlltool -m i386:x86-64 -d $(WPE)/steam_api64.def -l $@
$(WPE)/game.exe: win/tests/pe_fix.c $(WPE)/steam_api64.lib
	@$(WCC) -ffreestanding -DPE_GAME -c $< -o $(WPE)/game.obj && lld-link /subsystem:console /entry:start /nodefaultlib /out:$@ $(WPE)/game.obj $(WPE)/steam_api64.lib
$(WPE)/loader_good.dll: win/tests/pe_fix.c
	@mkdir -p $(@D) && $(WCC) -ffreestanding -c $< -o $(WPE)/good.obj && lld-link /dll /noentry /nodefaultlib /noimplib /out:$@ $(WPE)/good.obj
$(WPE)/loader_bad.dll: win/tests/pe_fix.c
	@mkdir -p $(@D) && $(WCC) -ffreestanding -DPE_MISSING -c $< -o $(WPE)/bad.obj && lld-link /dll /noentry /nodefaultlib /noimplib /out:$@ $(WPE)/bad.obj
WNEG = gsfail# must die: a stack overflow with /GS ends the process (make test-win wants exit 9 and no "survived")
WINE ?= $(shell command -v wine)
win: $(W)/mpnet.dll check-hardening-win

# checks the DLL: only the three allowed DLLs and only listed functions, DLL characteristics, stack protector, CFG tables
check-hardening-win: $(W)/mpnet.dll
	@./win/check_hardening.sh $< win/allowed-imports.txt $(W)

# the check must not be vacuous: the same objects linked without the hardening flags have to fail it
selftest-hardening-win: $(WOBJ) $(WLIBS)
	@mkdir -p $(W)/neg && lld-link /dll /entry:DllMain /nodefaultlib /dynamicbase:no /nxcompat:no /highentropyva:no /fixed /noimplib /out:$(W)/neg/off.dll $(WOBJ) $(WLIBS) \
	  && if ./win/check_hardening.sh $(W)/neg/off.dll win/allowed-imports.txt $(W) > $(W)/neg/off.log; then echo "selftest-hardening-win: unhardened DLL PASSED the check"; exit 1; \
	     else echo "selftest-hardening-win: ok (unhardened DLL rejected: $$(head -n 1 $(W)/neg/off.log | cut -c1-90))"; fi
	@lld-link /dll /entry:DllMain $(WLD) /noimplib /merge:.00cfg=.data /out:$(W)/neg/wcfg.dll $(WOBJ) $(WLIBS) \
	  && if ./win/check_hardening.sh $(W)/neg/wcfg.dll win/allowed-imports.txt $(W) > $(W)/neg/wcfg.log; then echo "selftest-hardening-win: CFG pointers in a writable section PASSED the check"; exit 1; \
	     else echo "selftest-hardening-win: ok (CFG pointers in .data rejected: $$(head -n 1 $(W)/neg/wcfg.log | cut -c1-90))"; fi

test-win: $(addprefix $(W)/bin/,$(addsuffix .exe,$(WTESTS) $(WNEG))) $(WFIX)
	@if [ -z "$(WINE)" ]; then echo "test-win: built, NOT RUN (no wine; run build/win/bin/*.exe on Windows)"; exit 0; fi; \
	  mkdir -p $(B)/wine; fail=0; run() { WINEPREFIX=$(abspath $(B)/wine) WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" DISPLAY= WAYLAND_DISPLAY= timeout 120 $(WINE) $(W)/bin/$$1.exe 2>&1; }; \
	  for t in $(WTESTS); do out=$$(run $$t); rc=$$?; \
	    grep -v '^MESA\|^pci id' <<<"$$out"; [ $$rc = 0 ] || { echo "$$t: exit $$rc"; fail=1; }; done; \
	  for t in $(WNEG); do out=$$(run $$t); rc=$$?; \
	    if [ $$rc = 9 ] && ! grep -q survived <<<"$$out"; then echo "$$t: stopped as it must (exit 9, the low byte of 0xC0000409)"; else echo "$$t: NOT stopped as expected (exit $$rc, want 9)"; fail=1; fi; done; \
	  [ $$fail = 0 ]

# win/winapi.h is written by hand: its sizes and numbers are compared with the real headers (Wine's copy of windows.h)
WREAL ?= /usr/include/wine
check-winapi: win/check_winapi.sh win/winapi.h
	@[ -f $(WREAL)/windows/windows.h ] || { echo "check-winapi: NOT RUN (no real Windows headers at $(WREAL), e.g. the wine package)"; exit 0; }
	@mkdir -p $(W) && ./win/check_winapi.sh $(W)/check_winapi.c && $(WCC) -fsyntax-only -Wall -Werror -nostdinc -isystem $(shell $(CC) -print-resource-dir)/include \
	  -I$(WREAL)/msvcrt -I$(WREAL)/windows -I. $(W)/check_winapi.c && echo "check-winapi: ok"

# the MOMI the install step starts is the one the setup scripts check
check-momi-pin:
	@sh win/check_momi_pin.sh

# mp_update_key in update.c is the public key the relay checks in (update-public.key): one key for both channels (AP-23)
check-update-key:
	@python3 -I -c 'import base64,re,sys;k=base64.b64decode(open(sys.argv[1]).read().strip());c=re.search(r"mp_update_key\[32\] = \{([^}]*)\}",open(sys.argv[2]).read()).group(1);b=bytes(int(x,16) for x in re.findall(r"0x([0-9a-f]{2})",c));sys.exit(0 if b==k else "mp_update_key in update.c is not update-public.key")' ../../relay/MistriaTogether.Relay/Update/update-public.key update.c && echo "check-update-key: ok"

# the Windows loader (marker, shutdown, rollback, foreign) under Wine, TST-02; without Wine it only builds
test-shim-win:
	@$(MAKE) -C ../shim-windows test

check-all: test tsan win selftest-hardening-win test-win check-winapi check-momi-pin check-update-key test-shim-win fuzz-smoke

clean:
	$(RM) -r $(B) libmpnet.so libmpnet_lab.so

.PHONY: all test check-hardening tsan fuzz-smoke win check-hardening-win selftest-hardening-win test-win check-winapi check-momi-pin check-update-key test-shim-win check-all clean
.SECONDARY:
