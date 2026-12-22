# Windows loader: the proxy steam_api64.dll (steam_api64_proxy.c). Freestanding like ../net (`make win` there): clang + lld-link, no CRT,
# no windows.h, imports only KERNEL32 (kernel32_imports.def). build.md explains the steps.
#   make          build/steam_api64.dll, build/lab/steam_api64.dll (-DMP_FAKE_STEAM: lab only, never on a PC with Steam),
#                 build/measure/steam_api64.dll (measure_proxy.c: the measuring variant for the two-PC date S23b, only a log) and `make check`
#   make check    hardening and import list (../net/win/check_hardening.sh), export list (check_exports.sh)
#   make test     check, test_gen_def.py, then harness_win.c under Wine: real marker callbacks shutdown rollback load, foreign, fake,
#                 measure, forwarders (every export against the game's real DLL, only with DEPOT)
#                 (without wine: built, not run, said so; on Windows start build/t/*.exe by hand)
# The forwarders come from the game's own DLL: DEPOT=<folder with the original steam_api64.dll>. Without it the 26 names the game
# imports stand in (../expected-imports.txt): enough to build and test, not to ship (check_exports.sh says which one it saw).
SHELL = /bin/bash
CC = clang
B = build
T = $(B)/t
N = ../net
DEPOT ?= $(HOME)/.cache/mistria-lab/windows-depot
ORIG_DLL = $(wildcard $(DEPOT)/steam_api64.dll)
WINE ?= $(shell command -v wine)

# the flags of ../net/Makefile (WCF, WLD; README there, "Hardening of the product build"): /GS cookie, CFG checks, zeroed locals; ASLR, DEP
WCC = $(CC) --target=x86_64-pc-windows-msvc
WCF = -ffreestanding -fno-builtin -fshort-wchar -std=c11 -O2 -nostdinc -isystem $(shell $(CC) -print-resource-dir)/include -I$(N)/win/include \
      -fstack-protector-strong -ftrivial-auto-var-init=zero -Xclang -cfguard -Wall -Wextra -Werror -Wshadow -Wvla
WLD = /nodefaultlib /dynamicbase /nxcompat /highentropyva /largeaddressaware /guard:cf
HDR = Makefile ../common/channel.h $(wildcard $(N)/*.h $(N)/win/*.h $(N)/win/include/*.h)
COMMON = $(addprefix $(B)/obj/,channel.obj mp_err.obj rt.obj) $(B)/k32.lib
DLL = lld-link /dll /entry:DllMain $(WLD)

all: $(B)/steam_api64.dll $(B)/lab/steam_api64.dll $(B)/measure/steam_api64.dll check

# ---------- the proxy: product, lab variant, and the test build whose net part counts as proven after 1 s instead of 120 s ----------
$(B)/obj/proxy.obj: steam_api64_proxy.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -c $< -o $@
$(B)/lab/obj/proxy.obj: steam_api64_proxy.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -DMP_FAKE_STEAM -c $< -o $@
$(B)/lab/obj/fake_steam.obj: fake_steam.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -c $< -o $@
$(T)/stable/obj/proxy.obj: steam_api64_proxy.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -DMP_NET_STABLE_S=1 -c $< -o $@
$(B)/obj/channel.obj: ../common/channel.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -c $< -o $@
$(B)/obj/mp_err.obj: $(N)/mp_err.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -c $< -o $@
# the net part's runtime (libc subset, /GS cookie, __chkstk, CFG hooks, load configuration) without its DllMain: every DLL here has its own
$(B)/obj/rt.obj: $(N)/win/rt_win.c $(N)/win/minifmt.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -DDllMain=mp_rt_unused_dllmain -c $< -o $@
$(B)/k32.lib: kernel32_imports.def
	@mkdir -p $(@D) && llvm-dlltool -m i386:x86-64 -d $< -l $@

$(B)/imports26.def: ../expected-imports.txt
	@mkdir -p $(@D) && { echo EXPORTS; grep -v '^#' $< | sed 's/^/  /'; } > $@
$(B)/steam_api64.def: $(or $(ORIG_DLL),$(B)/imports26.def) gen_def.py
	@mkdir -p $(@D) && python3 -I gen_def.py $< -o $@
$(B)/steam_api64.lab.def: $(B)/steam_api64.def fake_exports.txt gen_def.py
	@python3 -I gen_def.py $< -o $@ --code-file fake_exports.txt

$(B)/steam_api64.dll: $(B)/obj/proxy.obj $(COMMON) $(B)/steam_api64.def
	@$(DLL) /def:$(B)/steam_api64.def /implib:$(B)/steam_api64.lib /out:$@ $(B)/obj/proxy.obj $(COMMON)
$(B)/lab/steam_api64.dll: $(B)/lab/obj/proxy.obj $(B)/lab/obj/fake_steam.obj $(COMMON) $(B)/steam_api64.lab.def
	@$(DLL) /def:$(B)/steam_api64.lab.def /noimplib /out:$@ $(B)/lab/obj/proxy.obj $(B)/lab/obj/fake_steam.obj $(COMMON)
$(T)/stable/steam_api64.dll: $(T)/stable/obj/proxy.obj $(COMMON) $(B)/steam_api64.def
	@$(DLL) /def:$(B)/steam_api64.def /noimplib /out:$@ $(T)/stable/obj/proxy.obj $(COMMON)

# ---------- the measuring variant (measure_proxy.c): the proxy's flags and export list, a few more KERNEL32 calls, no channel, no net part ----------
# MEASURE_USES: every import the measuring variant may have, by name. Not the proxy's list: a channel (SetEnvironmentVariableW) or a
# file change (DeleteFileW, MoveFileExW, ReadFile) in a "log only" DLL must fail make check.
MEASURE_USES = CloseHandle CreateFileW CreateThread GetCurrentProcess GetCurrentProcessId GetCurrentThreadId GetFileType \
               GetFinalPathNameByHandleW GetModuleFileNameW GetProcAddress GetSystemTimeAsFileTime K32GetMappedFileNameW LoadLibraryW \
               QueryPerformanceCounter QueryPerformanceFrequency Sleep VirtualQuery WaitForSingleObject WriteFile
MEASURE_K32 = QueryPerformanceFrequency GetFileType GetFinalPathNameByHandleW WaitForSingleObject VirtualQuery K32GetMappedFileNameW GetCurrentProcess
$(B)/measure/k32.lib: kernel32_imports.def Makefile
	@mkdir -p $(@D) && { cat $<; printf '%s\n' $(MEASURE_K32); } > $(B)/measure/k32.def && llvm-dlltool -m i386:x86-64 -d $(B)/measure/k32.def -l $@
$(B)/measure/obj/measure.obj: measure_proxy.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -c $< -o $@
$(B)/measure/steam_api64.dll: $(B)/measure/obj/measure.obj $(B)/obj/rt.obj $(B)/measure/k32.lib $(B)/steam_api64.def
	@$(DLL) /def:$(B)/steam_api64.def /noimplib /out:$@ $(B)/measure/obj/measure.obj $(B)/obj/rt.obj $(B)/measure/k32.lib

# ---------- checks ----------
check: $(B)/steam_api64.dll $(B)/lab/steam_api64.dll $(B)/measure/steam_api64.dll
	@sed -n '3,$$s/^/KERNEL32 /p' kernel32_imports.def > $(B)/allowed-imports.txt
	@$(N)/win/check_hardening.sh $(B)/steam_api64.dll $(B)/allowed-imports.txt $(B)/obj "kernel32.dll "
	@$(N)/win/check_hardening.sh $(B)/lab/steam_api64.dll $(B)/allowed-imports.txt $(B)/lab/obj "kernel32.dll "
	@./check_exports.sh $(B)/steam_api64.dll ../expected-imports.txt "$(ORIG_DLL)"
	@printf 'KERNEL32 %s\n' $(MEASURE_USES) > $(B)/measure/allowed-imports.txt
	@$(N)/win/check_hardening.sh $(B)/measure/steam_api64.dll $(B)/measure/allowed-imports.txt $(B)/measure/obj "kernel32.dll "
	@./check_exports.sh $(B)/measure/steam_api64.dll ../expected-imports.txt "$(ORIG_DLL)"

# ---------- harness (test only): the game stand-in, "the original" and the net part's stand-in ----------
TEST_K32 = CreateProcessW WaitForSingleObject GetExitCodeProcess TerminateProcess GetCurrentProcess GetCommandLineW GetModuleHandleW \
           CopyFileW GetStdHandle ExitProcess FindFirstFileW FindNextFileW FindClose RemoveDirectoryW \
           CreateFileMappingW MapViewOfFile UnmapViewOfFile
TLIBS = $(B)/obj/rt.obj $(T)/k32.lib
$(T)/k32.lib: kernel32_imports.def Makefile
	@mkdir -p $(@D) && { cat $<; printf '%s\n' $(TEST_K32); } > $(T)/k32.def && llvm-dlltool -m i386:x86-64 -d $(T)/k32.def -l $@
$(T)/obj/%.obj: %.c $(HDR)
	@mkdir -p $(@D) && $(WCC) $(WCF) -c $< -o $@
$(T)/steam_api64_orig.dll: $(T)/obj/stub_orig.obj $(TLIBS)
	@$(DLL) /noimplib /out:$@ $^
$(T)/mpnet_fake.dll: $(T)/obj/fakenet_win.obj $(TLIBS)
	@$(DLL) /noimplib /out:$@ $^
$(T)/FieldsOfMistria.exe: $(T)/obj/harness_win.obj $(B)/steam_api64.dll $(TLIBS)
	@lld-link /subsystem:console /entry:entry $(WLD) /out:$@ $(T)/obj/harness_win.obj $(B)/steam_api64.lib $(TLIBS)

# the "game folders": t (product), t/stable (1 s build), t/lab (lab variant), t/measure (measuring variant), t/depot (product next to
# the game's real DLL; build/ is not in git)
REALNET = $(wildcard $(N)/build/win/mpnet.dll)
harness: $(T)/FieldsOfMistria.exe $(T)/steam_api64_orig.dll $(T)/mpnet_fake.dll $(T)/stable/steam_api64.dll $(B)/lab/steam_api64.dll $(B)/measure/steam_api64.dll
	@mkdir -p $(T)/lab $(T)/measure && cp $(B)/steam_api64.dll $(T)/ && cp $(T)/FieldsOfMistria.exe $(T)/harness.exe \
	  && cp $(T)/FieldsOfMistria.exe $(T)/steam_api64_orig.dll $(T)/stable/ \
	  && cp $(T)/FieldsOfMistria.exe $(T)/steam_api64_orig.dll $(B)/lab/steam_api64.dll $(T)/lab/ \
	  && cp $(T)/FieldsOfMistria.exe $(T)/steam_api64_orig.dll $(T)/mpnet_fake.dll $(B)/measure/steam_api64.dll $(T)/measure/ \
	  && cp $(T)/harness.exe $(T)/measure/
	@rm -f $(T)/mpnet_real.dll; [ -z "$(REALNET)" ] || cp $(REALNET) $(T)/mpnet_real.dll
	@rm -rf $(T)/depot; [ -z "$(ORIG_DLL)" ] || { mkdir -p $(T)/depot && cp $(T)/harness.exe $(B)/steam_api64.dll $(T)/depot/ && cp "$(ORIG_DLL)" $(T)/depot/steam_api64_orig.dll; }

CASES = real marker callbacks shutdown rollback load
test: check harness
	python3 -I test_gen_def.py $(ORIG_DLL)
	@if [ -z "$(WINE)" ]; then echo "test: harness built, NOT RUN (no wine; run build/t/*.exe on Windows)"; exit 0; fi; \
	  rm -rf $(T)/d $(T)/lab/d $(T)/measure/mt_measure.log; fail=0; \
	  run() { (cd $$1 && WINEPREFIX=$(abspath $(B)/wine) WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" DISPLAY= WAYLAND_DISPLAY= \
	      timeout 300 $(WINE) ./$$2 $$3 2>&1 | grep -v '^MESA\|^pci id'; exit $${PIPESTATUS[0]}) || { echo "$$3: exit $$?"; fail=1; }; }; \
	  for c in $(CASES); do run $(T) FieldsOfMistria.exe $$c; done; \
	  run $(T) harness.exe foreign; run $(T)/lab FieldsOfMistria.exe fake; run $(T)/measure harness.exe foreign; run $(T)/measure FieldsOfMistria.exe measure; \
	  if [ -d $(T)/depot ]; then run $(T)/depot harness.exe forwarders; else echo "[forwarders] NOT RUN (no original DLL, see DEPOT)"; fi; \
	  [ $$fail = 0 ]

clean:
	$(RM) -r $(B)

.PHONY: all check harness test clean
.SECONDARY:
