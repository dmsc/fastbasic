#
#  FastBasic - Fast basic interpreter for the Atari 8-bit computers
#  Copyright (C) 2017-2025 Daniel Serpell
#
#  This program is free software; you can redistribute it and/or modify
#  it under the terms of the GNU General Public License as published by
#  the Free Software Foundation, either version 2 of the License, or
#  (at your option) any later version.
#
#  This program is distributed in the hope that it will be useful,
#  but WITHOUT ANY WARRANTY; without even the implied warranty of
#  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#  GNU General Public License for more details.
#
#  You should have received a copy of the GNU General Public License along
#  with this program.  If not, see <http://www.gnu.org/licenses/>
#

# Main compilation rules
all: $(ATR) $(COMPILER_COMMON) $(COMPILER_TARGET) $(COMPILER_MANIFESTS) $(MC_LIBS) $(MC_TOKEN_ENUMS) $(MC_RULE_ASMS) $(MC_CODEGEN_ASM) $(MC_CODEGEN_H) build/bin/fbci.xex build/bin/fbc.xex build/bin/fbcimc-parse.xex build/bin/fbcimc-dumpfull.xex

dist: $(ATR) $(ZIPFILE)

# Make sure that failed targets are deleted
.DELETE_ON_ERROR:

.PHONY: clean
clean:
	$(Q)rm -f $(OBJS)
	$(Q)rm -f $(LSTS)
	$(Q)rm -f $(FILES)
	$(Q)rm -f $(ATR) $(ZIPFILE)
	$(Q)rm -f $(XEXS) $(MAPS) $(LBLS)
	$(Q)rm -f $(STALE_PROGS) $(STALE_PROGS:.xex=.map) $(STALE_PROGS:.xex=.lbl) $(STALE_DISK)
	$(Q)rm -f $(MC_LIBS)
	$(Q)rm -f $(SYNTP) $(COMPILER_HOST) $(MKFBH_HOST) $(FBHELP_OBJ) $(FBHELP_OBJ:.o=.d)
	$(Q)rm -f $(FASTBASIC_TARGET_OBJ) $(FASTBASIC_HOST_OBJ)
	$(Q)rm -f $(ASM_DEPS)
	$(Q)rm -f $(SYNTAX_PARSER_OBJ) $(SYNTAX_PARSER_DEPS)
	$(Q)rm -f $(FASTBASIC_HOST_DEPS) $(FASTBASIC_TARGET_DEPS)
	$(Q)rm -f $(MC_TOKEN_ENUMS) $(MC_TOKEN_DEFS) $(MC_FP_TOKEN_DEFS) $(MC_RULE_ASMS) $(MC_RULE_ASMS:.asm=.o) $(MC_FP_TOKEN_OBJS)
	$(Q)rm -f $(MC_CODEGEN_ASM) $(MC_FP_CODEGEN_ASM) $(MC_CODEGEN_H) $(MC_FP_CODEGEN_H) $(MC_CODEGEN_OBJ) $(MC_FP_CODEGEN_OBJ)
	$(Q)rm -f build/bin/fbcimc-xextest.xex build/obj/mc-comp/fbcimc-xextest.o build/obj/mc-comp/fbcimc-xextest.lst
	$(Q)rm -f $(MC_COMP_OBJS) $(MC_COMP_OBJS:.o=.lst) $(MC_SHIM_OBJS:.o=.lst) $(MC_COMP_DUMP_OBJS) $(MC_COMP_DUMPFULL_OBJS) $(MC_COMP_PARSE_OBJS) $(MC_COMP_ZEROCODE_OBJS) $(MC_COMP_FP_ZEROCODE_OBJS) $(MC_COMP_DUMP_OBJS:.o=.lst) $(MC_COMP_DUMPFULL_OBJS:.o=.lst) $(MC_COMP_PARSE_OBJS:.o=.lst) $(MC_COMP_ZEROCODE_OBJS:.o=.lst) $(MC_COMP_FP_ZEROCODE_OBJS:.o=.lst) $(MC_TOKEN_OBJS) $(MC_RULE_OBJS) build/bin/fbcimc-dump.xex build/bin/fbcimc-dumpfull.xex build/bin/fbcimc-parse.xex build/bin/fbc-zerocode.xex build/bin/fbci-zerocode.xex build/bin/fbc-zerocode.lbl build/bin/fbc-zerocode.map build/bin/fbci-zerocode.lbl build/bin/fbci-zerocode.map
	$(Q)rm -f $(MC_COMP_FP_OBJS) $(MC_COMP_FP_OBJS:.o=.lst) $(MC_FP_RULE_OBJS)
	$(Q)rm -f $(MC_DEBUG_DUMP_OBJS) $(MC_DEBUG_DUMP_OBJS:.o=.lst) $(MC_DEBUG_DUMPFULL_OBJS) $(MC_DEBUG_DUMPFULL_OBJS:.o=.lst)
	$(Q)rm -f $(MC_UNIT_XEX) $(MC_UNIT_OBJS) $(MC_UNIT_OBJS:.o=.lst) $(MC_UNIT_OBJS:.o=.d)
	$(Q)rm -f $(SAMPLE_BAS:%.bas=build/gen/%.asm)
	$(Q)rm -f $(TESTS_XEX)
	$(Q)rm -f $(TESTS_ROM)
	$(Q)rm -f $(TESTS_ASM)
	$(Q)rm -f $(TESTS_OBJ)
	$(Q)rm -f $(TESTS_ATB) $(TESTS_ATARI_MC)
	$(Q)rm -f $(TESTS_LBL)
	$(Q)rm -f $(TESTS_STAMP) $(TESTS_MC_STAMP)
	$(Q)rm -f $(TESTS_MC_XEX) $(TESTS_MC_ROM) $(TESTS_MC_ASM)
	$(Q)rm -f $(TESTS_MC_OBJ) $(TESTS_MC_ATB)
	$(Q)rm -f $(PEEPHOLE_COVERAGE_FILES)
	$(Q)rm -f $(PEEPHOLE_COVERAGE_INT_ASM)
	$(Q)rm -f $(PEEPHOLE_COVERAGE_FP_ASM)
	$(Q)rm -f $(PEEPHOLE_COVERAGE_INT_MC_ASM)
	$(Q)rm -f $(PEEPHOLE_COVERAGE_FP_MC_ASM)
	$(Q)rmdir $(PEEPHOLE_COVERAGE_DIR) 2>/dev/null || true
	$(Q)for d in build/tests build/tests-mc; do \
		if [ -d "$$d" ]; then \
			for manifest in "$$d"/.fbtest-manifest-*; do \
				[ -f "$$manifest" ] || continue; \
				while read -r kind path; do \
					case "$$kind" in \
						F) rm -f "$$path" ;; \
						D) rmdir "$$path" 2>/dev/null || true ;; \
					esac; \
				done < "$$manifest"; \
				rm -f "$$manifest"; \
			done; \
		fi; \
	done
	$(Q)rmdir build/tests build/tests-mc 2>/dev/null || true
	$(Q)rm -f $(MC_UNIT_STAMP) $(MC_XEX_STAMP)
	$(Q)rm -f $(RUNTEST_OBJS) $(RUNTEST) $(RUNTEST_OBJS:.o=.d)

.PHONY: distclean
distclean: clean
	$(Q)-rm -f build/gen/int/basic.asm build/gen/fp/basic.asm \
	    build/gen/int/basic.inc  build/gen/fp/basic.inc  \
	    build/gen/int/editor.asm build/gen/fp/editor.asm \
	    $(CMD_BAS_SRC) \
	    $(CMD_BAS_SRC:build/gen/%.bas=build/gen/fp/%.asm) \
	    $(CMD_BAS_SRC:build/gen/%.bas=build/gen/int/%.asm) \
	    $(COMPILER_HOST) $(COMPILER_TARGET) $(COMPILER_COMMON) \
	    $(COMPILER_MANIFESTS)
	$(Q)printf "%s\n" $(BUILD_FOLDERS) | sort -r | while read folder; do \
		test -d $$folder && rmdir $$folder || true ; done

# Build an ATR disk image using "mkatr".
$(ATR): $(DOS:%=$(DOSDIR)/%) $(FILES) | $(MKATR_HOST) build
	$(ECHO) "Creating ATR disk image"
	$(Q)$(MKATR_HOST) $@ $(DOSDIR) -b $^

# Build compiler ZIP file.
$(ZIPFILE): $(COMPILER_COMMON) $(COMPILER_TARGET) $(COMPILER_MANIFESTS) | build
	$(CROSS)strip $(COMPILER_TARGET)
	# This rule is complicated because we want to store only the paths
	# relative to the compiler directory, not the full path of the build
	# directory.
	(cd build/compiler ; zip -9v ../../$@ $(COMPILER_COMMON:build/compiler/%=%) $(COMPILER_TARGET:build/compiler/%=%) $(COMPILER_MANIFESTS:build/compiler/%=%) )

# BAS sources also transformed to ATASCII (replace $0A with $9B)
build/disk/%.bas: samples/fp/%.bas | build/disk
	$(Q)LC_ALL=C tr '\n' '\233' < $< > $@

build/disk/%.bas: samples/int/%.bas | build/disk
	$(Q)LC_ALL=C tr '\n' '\233' < $< > $@

build/disk/%.bas: tests/%.bas | build/disk
	$(Q)LC_ALL=C tr '\n' '\233' < $< > $@

# Rule to convert MD to ATASCII
ATASCII_CONV = LC_ALL=C awk 'BEGIN{for(n=0;n<127;n++)chg[sprintf("%c",n)]=128+n} {l=length($$0);for(i=1;i<=l;i++){c=substr($$0,i,1);if(c=="`"){x=1-x;if(x)c="\002";else c="\026";}else if(x)c=chg[c];printf "%c",c;}printf "\233";}'

# Transform a text file to ATASCII (replace $0A with $9B)
build/disk/%: % version.mk | build/disk
	$(Q)$(SED) 's/%VERSION%/$(VERSION)/' < $< | $(ATASCII_CONV) > $@

# Generate FBH3 help file from manual
build/disk/manual.fbh: manual.md version.mk $(MKFBH_HOST) | build/disk
	$(ECHO) "Creating FBH manual"
	$(Q)$(MKFBH_HOST) --version $(VERSION) manual.md $@

# Copy ".XEX" as ".COM"
build/disk/%.com: build/bin/%.xex | build/disk
	$(Q)cp $< $@

# Parser generator for 6502
$(SYNTP): $(SYNTAX_PARSER_OBJ) | build/gen
	$(ECHO) "Compile parser generator tool $@"
	$(Q)$(CXX) $(HOST_CXXFLAGS) -o $@ $^

# Host compiler build
build/obj/cxx/%.o: src/compiler/%.cc | build/obj/cxx
	$(ECHO) "Compile $<"
	$(Q)$(CXX) $(HOST_CXXFLAGS) $(FB_CXX) -c -o $@ $<

$(FASTBASIC_HOST): $(FASTBASIC_HOST_OBJ) | build/bin
	$(ECHO) "Linking host compiler"
	$(Q)$(CXX) $(HOST_CXXFLAGS) $(FB_CXX) -o $@ $^

$(CA65_HOST): $(CA65_SRC) | build/bin
	$(ECHO) "Compile CA65"
	$(Q)$(CC) $(HOST_CFLAGS) $(CC65_CFLAGS) -o $@ $^

$(LD65_HOST): $(LD65_SRC) | build/bin
	$(ECHO) "Compile LD65"
	$(Q)$(CC) $(HOST_CFLAGS) $(CC65_CFLAGS) -o $@ $^

$(AR65_HOST): $(AR65_SRC) | build/bin
	$(ECHO) "Compile AR65"
	$(Q)$(CC) $(HOST_CFLAGS) $(CC65_CFLAGS) -o $@ $^

$(MKATR_HOST): $(MKATR_SRC) | mkatr/src build/bin
	$(ECHO) "Compile MKATR"
	$(Q)$(CC) $(HOST_CFLAGS) -o $@ $^

$(LSATR_HOST): $(LSATR_SRC) | mkatr/src build/bin
	$(ECHO) "Compile LSATR"
	$(Q)$(CC) $(HOST_CFLAGS) -o $@ $^

$(MKFBH_HOST): $(MKFBH_SRC) fbhelp/src/fbh_format.h fbhelp/src/zx02_lib/zx02.h fbhelp/src/zx02_lib/memory.h | build/bin
	$(ECHO) "Compile MKFBH"
	$(Q)$(CC) $(HOST_CFLAGS) -std=c99 -Ifbhelp/src/zx02_lib -o $@ $(MKFBH_SRC)

# Update mkatr submodule if not found
$(sort $(MKATR_SRC) $(LSATR_SRC) mkatr/src) &:
	$(Q)git submodule update --init mkatr

# Target compiler build
ifeq ($(CROSS),)
# No cross-compilation, just copy host tools to target tools:
$(COMPILER_TARGET): build/compiler/%$(TGT_EXT): build/bin/%$(HOST_EXT) | build/compiler
	$(Q)cp -f $< $@
else
# Cross-compilation: compile for target
build/obj/cxx-tgt/%.o: src/compiler/%.cc | build/obj/cxx-tgt
	$(ECHO) "Compile target $<"
	$(Q)$(CROSS)$(CXX) $(TARGET_CXXFLAGS) $(FB_CXX) -c -o $@ $<

$(FASTBASIC_TARGET): $(FASTBASIC_TARGET_OBJ) | build/compiler
	$(ECHO) "Linking target compiler"
	$(Q)$(CROSS)$(CXX) $(TARGET_CXXFLAGS) $(FB_CXX) -o $@ $^

$(CA65_TARGET): $(CA65_SRC) | build/compiler
	$(ECHO) "Compile target CA65"
	$(Q)$(CROSS)$(CC) $(TARGET_CFLAGS) $(CC65_CFLAGS) -o $@ $^

$(LD65_TARGET): $(LD65_SRC) | build/compiler
	$(ECHO) "Compile target LD65"
	$(Q)$(CROSS)$(CC) $(TARGET_CFLAGS) $(CC65_CFLAGS) -o $@ $^

$(AR65_TARGET): $(AR65_SRC) | build/compiler
	$(ECHO) "Compile target AR65"
	$(Q)$(CROSS)$(CC) $(TARGET_CFLAGS) $(CC65_CFLAGS) -o $@ $^

$(MKATR_TARGET): $(MKATR_SRC) | mkatr/src build/compiler
	$(ECHO) "Compile target MKATR"
	$(Q)$(CROSS)$(CC) $(TARGET_CFLAGS) -o $@ $^

$(LSATR_TARGET): $(LSATR_SRC) | mkatr/src build/compiler
	$(ECHO) "Compile target LSATR"
	$(Q)$(CROSS)$(CC) $(TARGET_CFLAGS) -o $@ $^

# Copy compatibility binaries
build/compiler/fb$(TGT_EXT): build/compiler/fastbasic$(TGT_EXT)
	$(Q)cp -f $< $@
endif

# Windows manifests
build/%.manifest: compiler/utf8.manifest
	$(Q)cp -f $< $@

# Generator for syntax file - 6502 version - FLOAT
build/gen/fp/basic.asm: $(SYNTAX_FP) $(SYNTP) | build/gen/fp
	$(ECHO) "Creating FP parsing bytecode"
	$(Q)$(SYNTP) $(SYNTAX_FP) -o $@

# Generator for syntax file - 6502 version - INTEGER
build/gen/int/basic.asm: $(SYNTAX_INT) $(SYNTP) | build/gen/int
	$(ECHO) "Creating INT parsing bytecode"
	$(Q)$(SYNTP) $(SYNTAX_INT) -o $@

# Generated MC token enum for the Atari compiler - INTEGER
build/gen/atari-int/mc-tokens.asm: $(FASTBASIC_HOST) compiler/atari-int.tgt $(SYNTAX_INT) | build/gen/atari-int
	$(ECHO) "Creating INT MC token enum"
	$(Q)$(FASTBASIC_HOST) $(FB_INT_FLAGS) -mc -mc-dump-tokens:$@

# Generated MC token enum for the Atari compiler - FLOAT
build/gen/atari-fp/mc-tokens.asm: $(FASTBASIC_HOST) compiler/atari-fp.tgt $(SYNTAX_FP) | build/gen/atari-fp
	$(ECHO) "Creating FP MC token enum"
	$(Q)$(FASTBASIC_HOST) $(FB_FP_FLAGS) -mc -mc-dump-tokens:$@

build/gen/atari-int/mc-tokens.def: $(FASTBASIC_HOST) compiler/atari-int.tgt $(SYNTAX_INT) | build/gen/atari-int
	$(ECHO) "Generating canonical MC token list"
	$(Q)$(FASTBASIC_HOST) $(FB_INT_FLAGS) -mc -mc-token-def:$@

build/gen/atari-fp/mc-tokens.def: $(FASTBASIC_HOST) compiler/atari-fp.tgt $(SYNTAX_FP) | build/gen/atari-fp
	$(ECHO) "Generating canonical FP MC token list"
	$(Q)$(FASTBASIC_HOST) $(FB_FP_FLAGS) -mc -mc-token-def:$@

# Generated MC codegen table and templates.
$(MC_CODEGEN_ASM) $(MC_CODEGEN_H) &: $(FASTBASIC_HOST) $(MC_CODEGEN_DEF) $(MC_TOKEN_DEFS) | build/gen/atari-int
	$(ECHO) "Generating MC code generator tables"
	$(Q)$(FASTBASIC_HOST) $(FB_INT_FLAGS) -mc -mc-codegen:$(MC_CODEGEN_DEF) -mc-codegen-asm:$(MC_CODEGEN_ASM) -mc-codegen-h:$(MC_CODEGEN_H)

$(MC_FP_CODEGEN_ASM) $(MC_FP_CODEGEN_H) &: $(FASTBASIC_HOST) $(MC_CODEGEN_DEF) $(MC_FP_TOKEN_DEFS) | build/gen/atari-fp
	$(ECHO) "Generating FP MC code generator tables"
	$(Q)$(FASTBASIC_HOST) $(FB_FP_FLAGS) -mc -mc-codegen:$(MC_CODEGEN_DEF) -mc-codegen-asm:$(MC_FP_CODEGEN_ASM) -mc-codegen-h:$(MC_FP_CODEGEN_H)

.PHONY: check-mc-codegen
check-mc-codegen: $(MC_CODEGEN_ASM) $(MC_CODEGEN_H)
	$(Q)$(SHELL) tools/check-mc-codegen.sh $(MC_CODEGEN_ASM) $(MC_CODEGEN_H)

build/gen/atari-int/mc-tokens.o: build/gen/atari-int/mc-tokens.asm | $(CA65_HOST)
	$(ECHO) "Assembly MC token enum"
	$(Q)$(CA65_HOST) $(CA65_DEP) -t atari -o $@ $<

build/gen/atari-fp/mc-tokens.o: build/gen/atari-fp/mc-tokens.asm | $(CA65_HOST)
	$(ECHO) "Assembly FP MC token enum"
	$(Q)$(CA65_HOST) $(CA65_DEP) -t atari -o $@ $<

# Generated MC peephole rule tables for the Atari compiler
build/gen/atari-int/mc-rules.asm: $(FASTBASIC_HOST) compiler/atari-int.tgt $(SYNTAX_INT) $(PEEPHOLE_FILES) | build/gen/atari-int
	$(ECHO) "Creating INT MC rule tables"
	$(Q)$(FASTBASIC_HOST) $(FB_INT_FLAGS) -mc -mc-dump-rules:$@

build/gen/atari-fp/mc-rules.asm: $(FASTBASIC_HOST) compiler/atari-fp.tgt $(SYNTAX_FP) $(PEEPHOLE_FILES) | build/gen/atari-fp
	$(ECHO) "Creating FP MC rule tables"
	$(Q)$(FASTBASIC_HOST) $(FB_FP_FLAGS) -mc -mc-dump-rules:$@

build/gen/atari-int/mc-rules.o: build/gen/atari-int/mc-rules.asm | $(CA65_HOST)
	$(ECHO) "Assembly MC rule tables"
	$(Q)$(CA65_HOST) $(CA65_DEP) -t atari -o $@ $<

build/gen/atari-fp/mc-rules.o: build/gen/atari-fp/mc-rules.asm | $(CA65_HOST)
	$(ECHO) "Assembly FP MC rule tables"
	$(Q)$(CA65_HOST) $(CA65_DEP) -t atari -o $@ $<

build/gen/atari-int/mc-codegen.o: build/gen/atari-int/mc-codegen.asm | $(CA65_HOST)
	$(ECHO) "Assembly MC code generator"
	$(Q)$(CA65_HOST) $(CA65_DEP) -t atari -o $@ $<

build/gen/atari-fp/mc-codegen.o: build/gen/atari-fp/mc-codegen.asm | $(CA65_HOST)
	$(ECHO) "Assembly FP MC code generator"
	$(Q)$(CA65_HOST) $(CA65_DEP) -t atari -o $@ $<

# Sets the version inside command line compiler source
build/gen/cmdline-vers.bas: src/cmdline.bas version.mk
	$(Q)$(SED) 's/%VERSION%/$(VERSION)/' < $< > $@

# Main program file
build/bin/fb.xex: $(IDE_OBJS_FP) $(A800_FP_OBJS) $(IDE_BAS_OBJS_FP) | build/bin $(LD65_HOST)
	$(ECHO) "Linking floating point IDE"
	$(Q)$(LD65_HOST) $(LD65_FLAGS) -Ln $(@:.xex=.lbl) -vm -m $(@:.xex=.map) -o $@ $^
	@printf "\e[1;33mFP IDE HEAP START: "
	@$(SED) -n -e 's/^[^ ]* 00\([0-9A-F]*\) .*HEAP_RUN.*/\1/p' $(@:.xex=.lbl)
	@printf "\e[0m"

build/bin/fbcb.xex: $(CMD_OBJS_FP) $(A800_FP_OBJS) $(CMD_BAS_OBJS_FP) | build/bin $(LD65_HOST)
	$(ECHO) "Linking command line compiler"
	$(Q)$(LD65_HOST) $(LD65_FLAGS) -Ln $(@:.xex=.lbl) -vm -m $(@:.xex=.map) -o $@ $^
	@printf "\e[1;33mCOMMAND LINE COMPILER HEAP START: "
	@$(SED) -n -e 's/^[^ ]* 00\([0-9A-F]*\) .*HEAP_RUN.*/\1/p' $(@:.xex=.lbl)
	@printf "\e[0m"

build/bin/fbcib.xex: $(CMD_OBJS_INT) $(A800_OBJS) $(CMD_BAS_OBJS_INT) | build/bin $(LD65_HOST)
	$(ECHO) "Linking command line integer compiler"
	$(Q)$(LD65_HOST) $(LD65_FLAGS) -Ln $(@:.xex=.lbl) -vm -m $(@:.xex=.map) -o $@ $^
	@printf "\e[1;33mCOMMAND LINE INTEGER COMPILER HEAP START: "
	@$(SED) -n -e 's/^[^ ]* 00\([0-9A-F]*\) .*HEAP_RUN.*/\1/p' $(@:.xex=.lbl)
	@printf "\e[0m"

build/bin/fbi.xex: $(IDE_OBJS_INT) $(A800_OBJS) $(IDE_BAS_OBJS_INT) | build/bin $(LD65_HOST)
	$(ECHO) "Linking integer IDE"
	$(Q)$(LD65_HOST) $(LD65_FLAGS) -Ln $(@:.xex=.lbl) -vm -m $(@:.xex=.map) -o $@ $^
	@printf "\e[1;33mINTEGER IDE HEAP START: "
	@$(SED) -n -e 's/^[^ ]* 00\([0-9A-F]*\) .*HEAP_RUN.*/\1/p' $(@:.xex=.lbl)
	@printf "\e[0m"

build/bin/fbcimc-dump.xex: $(MC_COMP_DUMP_OBJS) $(MC_DEBUG_DUMP_OBJS) $(MC_TOKEN_OBJS) $(MC_RULE_OBJS) $(LIB_MC_INT) compiler/fastbasic-mc.cfg | build/bin $(LD65_HOST)
	$(ECHO) "Linking Atari MC compiler (dump)"
	$(Q)$(LD65_HOST) $(LD65_MC_FLAGS) -o $@ $(filter-out compiler/fastbasic-mc.cfg,$^)

build/obj/mc-comp/mc-stream-dump.o: src/mc-stream.asm | build/obj/mc-comp $(CA65_HOST)
	$(ECHO) "Assembly MC compiler dump mode"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -o $@ $<

build/bin/fbcimc-dumpfull.xex: $(MC_COMP_DUMPFULL_OBJS) $(MC_DEBUG_DUMPFULL_OBJS) $(MC_TOKEN_OBJS) $(MC_RULE_OBJS) $(LIB_MC_INT) compiler/fastbasic-mc.cfg | build/bin $(LD65_HOST)
	$(ECHO) "Linking Atari MC compiler (full dump)"
	$(Q)$(LD65_HOST) $(LD65_MC_FLAGS) -o $@ $(filter-out compiler/fastbasic-mc.cfg,$^)

build/obj/mc-comp/mc-stream-dumpfull.o: src/mc-stream.asm | build/obj/mc-comp $(CA65_HOST)
	$(ECHO) "Assembly MC compiler full dump mode"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -D MC_RUN_PASSES=1 -o $@ $<

build/obj/mc-comp/mc-fbc.o: src/mc-fbc.asm | build/obj/mc-comp $(CA65_HOST)
	$(ECHO) "Assembly MC compiler (XEX output)"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -D MC_RUN_PASSES=1 -l $(@:.o=.lst) -o $@ $<

build/obj/mc-comp-fp/mc-fbc.o: src/mc-fbc.asm | build/obj/mc-comp-fp $(CA65_HOST)
	$(ECHO) "Assembly FP MC compiler (XEX output)"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_FP_FLAGS) -D MC_RUN_PASSES=1 -l $(@:.o=.lst) -o $@ $<

build/obj/mc-comp/mc-stream-parse.o: src/mc-stream.asm | build/obj/mc-comp $(CA65_HOST)
	$(ECHO) "Assembly MC compiler (parse mode)"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -D MC_RUN_PASSES=1 -l $(@:.o=.lst) -o $@ $<

build/obj/mc-comp/mc-fbc-zerocode.o: src/mc-fbc.asm | build/obj/mc-comp $(CA65_HOST)
	$(ECHO) "Assembly MC compiler (zero-code debug)"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -D MC_RUN_PASSES=1 -D MC_DEBUG_ZERO_CODE -l $(@:.o=.lst) -o $@ $<

build/obj/mc-comp-fp/mc-fbc-zerocode.o: src/mc-fbc.asm | build/obj/mc-comp-fp $(CA65_HOST)
	$(ECHO) "Assembly FP MC compiler (zero-code debug)"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_FP_FLAGS) -D MC_RUN_PASSES=1 -D MC_DEBUG_ZERO_CODE -l $(@:.o=.lst) -o $@ $<

build/bin/fbcimc-parse.xex: $(MC_COMP_PARSE_OBJS) $(MC_TOKEN_OBJS) $(MC_RULE_OBJS) $(LIB_MC_INT) compiler/fastbasic-mc.cfg | build/bin $(LD65_HOST)
	$(ECHO) "Linking Atari MC compiler (parse mode)"
	$(Q)$(LD65_HOST) $(LD65_MC_FLAGS) -o $@ $(filter-out compiler/fastbasic-mc.cfg,$^)

build/bin/fbci.xex: $(MC_COMP_OBJS) $(MC_TOKEN_OBJS) $(MC_RULE_OBJS) $(MC_CODEGEN_OBJ) $(LIB_MC_INT) compiler/fastbasic-mc.cfg | build/bin $(LD65_HOST)
	$(ECHO) "Linking Atari MC compiler"
	$(Q)$(LD65_HOST) $(LD65_MC_FLAGS) -Ln $(@:.xex=.lbl) -m $(@:.xex=.map) -o $@ $(filter-out compiler/fastbasic-mc.cfg,$^)
	@printf "\e[1;33mMC COMPILER HEAP START: "
	@$(SED) -n -e 's/^[^ ]* 00\([0-9A-F]*\) .*HEAP_RUN.*/\1/p' $(@:.xex=.lbl)
	@printf "\e[0m"

build/bin/fbci-zerocode.xex: $(MC_COMP_ZEROCODE_OBJS) $(MC_TOKEN_OBJS) $(MC_RULE_OBJS) $(MC_CODEGEN_OBJ) $(LIB_MC_INT) compiler/fastbasic-mc.cfg | build/bin $(LD65_HOST)
	$(ECHO) "Linking Atari MC compiler (zero-code debug)"
	$(Q)$(LD65_HOST) $(LD65_MC_FLAGS) -Ln $(@:.xex=.lbl) -m $(@:.xex=.map) -o $@ $(filter-out compiler/fastbasic-mc.cfg,$^)
	@printf "\e[1;33mMC ZERO-CODE COMPILER HEAP START: "
	@$(SED) -n -e 's/^[^ ]* 00\([0-9A-F]*\) .*HEAP_RUN.*/\1/p' $(@:.xex=.lbl)
	@printf "\e[0m"

build/bin/fbc.xex: $(MC_COMP_FP_OBJS) $(MC_FP_TOKEN_OBJS) $(MC_FP_RULE_OBJS) $(MC_FP_CODEGEN_OBJ) $(LIB_MC_FP) compiler/fastbasic-mc.cfg | build/bin $(LD65_HOST)
	$(ECHO) "Linking Atari FP MC compiler"
	$(Q)$(LD65_HOST) $(LD65_MC_FLAGS) -Ln $(@:.xex=.lbl) -m $(@:.xex=.map) -o $@ $(filter-out compiler/fastbasic-mc.cfg,$^)
	@printf "\e[1;33mFP MC COMPILER HEAP START: "
	@$(SED) -n -e 's/^[^ ]* 00\([0-9A-F]*\) .*HEAP_RUN.*/\1/p' $(@:.xex=.lbl)
	@printf "\e[0m"

build/bin/fbc-zerocode.xex: $(MC_COMP_FP_ZEROCODE_OBJS) $(MC_FP_TOKEN_OBJS) $(MC_FP_RULE_OBJS) $(MC_FP_CODEGEN_OBJ) $(LIB_MC_FP) compiler/fastbasic-mc.cfg | build/bin $(LD65_HOST)
	$(ECHO) "Linking Atari FP MC compiler (zero-code debug)"
	$(Q)$(LD65_HOST) $(LD65_MC_FLAGS) -Ln $(@:.xex=.lbl) -m $(@:.xex=.map) -o $@ $(filter-out compiler/fastbasic-mc.cfg,$^)
	@printf "\e[1;33mFP MC ZERO-CODE COMPILER HEAP START: "
	@$(SED) -n -e 's/^[^ ]* 00\([0-9A-F]*\) .*HEAP_RUN.*/\1/p' $(@:.xex=.lbl)
	@printf "\e[0m"

$(FBHELP_OBJ): fbhelp/src/atari/fbhelp.asm fbhelp/src/atari/zx02_dec.asm | build/obj/fbhelp $(CA65_HOST)
	$(ECHO) "Assembly help viewer"
	$(Q)$(CA65_HOST) -g -t atari -I fbhelp/src/atari -I cc65/asminc -o $@ fbhelp/src/atari/fbhelp.asm

build/bin/fbhelp.xex: $(FBHELP_OBJ) fbhelp/src/atari/fbhelp.cfg | build/bin $(LD65_HOST)
	$(ECHO) "Linking help viewer"
	$(Q)$(LD65_HOST) -C fbhelp/src/atari/fbhelp.cfg -Ln $(@:.xex=.lbl) -m $(@:.xex=.map) -o $@ $(FBHELP_OBJ)

# Compiled program files
build/bin/%.xex: build/obj/fp/%.o $(LIB_FP) | build/bin $(LD65_HOST)
	$(ECHO) "Linking floating point $@"
	$(Q)$(LD65_HOST) $(LD65_FLAGS) -Ln $(@:.xex=.lbl) -vm -m $(@:.xex=.map) -o $@ $^

build/bin/%.xex: build/obj/int/%.o $(LIB_INT) | build/bin $(LD65_HOST)
	$(ECHO) "Linking integer $@"
	$(Q)$(LD65_HOST) $(LD65_FLAGS) -Ln $(@:.xex=.lbl) -vm -m $(@:.xex=.map) -o $@ $^

# Generates basic bytecode from source file
build/gen/fp/%.asm: build/gen/%.bas $(FASTBASIC_HOST) $(PEEPHOLE_FILES) | build/gen/fp
	$(ECHO) "Compiling FP BASIC $<"
	$(Q)$(FASTBASIC_HOST) $(FB_FP_FLAGS) -bc -o $@ -c $<

build/gen/int/%.asm: build/gen/%.bas $(FASTBASIC_HOST) $(PEEPHOLE_FILES) | build/gen/int
	$(ECHO) "Compiling INT BASIC $<"
	$(Q)$(FASTBASIC_HOST) $(FB_INT_FLAGS) -bc -o $@ -c $<

build/gen/fp/%.asm: src/%.bas $(FASTBASIC_HOST) $(PEEPHOLE_FILES) | build/gen/fp
	$(ECHO) "Compiling FP BASIC $<"
	$(Q)$(FASTBASIC_HOST) $(FB_FP_FLAGS) -bc -o $@ -c $<

build/gen/int/%.asm: src/%.bas $(FASTBASIC_HOST) $(PEEPHOLE_FILES) | build/gen/int
	$(ECHO) "Compiling INT BASIC $<"
	$(Q)$(FASTBASIC_HOST) $(FB_INT_FLAGS) -bc -o $@ -c $<

build/gen/fp/%.asm: samples/fp/%.bas $(FASTBASIC_HOST) $(PEEPHOLE_FILES) | build/gen/fp
	$(ECHO) "Compiling FP BASIC sample $<"
	$(Q)$(FASTBASIC_HOST) $(FB_FP_FLAGS) -bc -o $@ -c $<

build/gen/int/%.asm: samples/int/%.bas $(FASTBASIC_HOST) $(PEEPHOLE_FILES) | build/gen/int
	$(ECHO) "Compiling INT BASIC sample $<"
	$(Q)$(FASTBASIC_HOST) $(FB_INT_FLAGS) -bc -o $@ -c $<

# Object file rules
build/obj/fp/%.o: src/%.asm | $(AS_FOLDERS:src%=build/obj/fp%) $(CA65_HOST)
	$(ECHO) "Assembly FP $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_FP_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/fp/%.o: build/gen/fp/%.asm | build/obj/fp $(CA65_HOST)
	$(ECHO) "Assembly FP $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_FP_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/rom-fp/%.o: src/%.asm | $(AS_FOLDERS:src%=build/obj/rom-fp%) $(CA65_HOST)
	$(ECHO) "Assembly Cart FP $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_FP_FLAGS) $(CA65_ROM) -l $(@:.o=.lst) -o $@ $<

build/obj/int/%.o: src/%.asm | $(AS_FOLDERS:src%=build/obj/int%) $(CA65_HOST)
	$(ECHO) "Assembly INT $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_INT_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/int/%.o: build/gen/int/%.asm | build/obj/int $(CA65_HOST)
	$(ECHO) "Assembly INT $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_INT_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/rom-int/%.o: src/%.asm | $(AS_FOLDERS:src%=build/obj/rom-int%) $(CA65_HOST)
	$(ECHO) "Assembly Cart INT $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_INT_FLAGS) $(CA65_ROM) -l $(@:.o=.lst) -o $@ $<

build/obj/a5200/%.o: src/%.asm | $(AS_FOLDERS:src%=build/obj/a5200%) $(CA65_HOST)
	$(ECHO) "Assembly Atari-5200 INT $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_A5200_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/a5200-mc/%.o: src/%.asm | $(MC_AS_FOLDERS:src%=build/obj/a5200-mc%) $(CA65_HOST)
	$(ECHO) "Assembly Atari-5200 MC $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_A5200_MC_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/mc-int/%.o: src/%.asm | $(MC_AS_FOLDERS:src%=build/obj/mc-int%) $(CA65_HOST)
	$(ECHO) "Assembly MC INT $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/mc-fp/%.o: src/%.asm | $(MC_AS_FOLDERS:src%=build/obj/mc-fp%) $(CA65_HOST)
	$(ECHO) "Assembly MC FP $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_FP_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/mc-cart-int/%.o: src/%.asm | $(MC_AS_FOLDERS:src%=build/obj/mc-cart-int%) $(CA65_HOST)
	$(ECHO) "Assembly MC Cart INT $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_CART_INT_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/mc-cart-fp/%.o: src/%.asm | $(MC_AS_FOLDERS:src%=build/obj/mc-cart-fp%) $(CA65_HOST)
	$(ECHO) "Assembly MC Cart FP $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_CART_FP_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/mc-comp/%.o: src/%.asm | build/obj/mc-comp $(CA65_HOST)
	$(ECHO) "Assembly MC compiler $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/mc-comp-fp/%.o: src/%.asm | build/obj/mc-comp-fp $(CA65_HOST)
	$(ECHO) "Assembly FP MC compiler $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_FP_FLAGS) -l $(@:.o=.lst) -o $@ $<

# XEX-only compiler modules are linked only into generated-code targets.
$(MC_COMP_XEX_OBJS): build/obj/mc-comp/%.o: src/%.asm | build/obj/mc-comp $(CA65_HOST)
	$(ECHO) "Assembly MC compiler (XEX) $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -D MC_RUN_PASSES=1 -l $(@:.o=.lst) -o $@ $<

$(MC_COMP_FP_XEX_OBJS): build/obj/mc-comp-fp/%.o: src/%.asm | build/obj/mc-comp-fp $(CA65_HOST)
	$(ECHO) "Assembly FP MC compiler (XEX) $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_FP_FLAGS) -D MC_RUN_PASSES=1 -l $(@:.o=.lst) -o $@ $<

build/obj/mc-debug-dump/%.o: src/%.asm | build/obj/mc-debug-dump $(CA65_HOST)
	$(ECHO) "Assembly MC compact debug $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -l $(@:.o=.lst) -o $@ $<

build/obj/mc-debug-dumpfull/%.o: src/%.asm | build/obj/mc-debug-dumpfull $(CA65_HOST)
	$(ECHO) "Assembly MC full debug $<"
	$(Q)$(CA65_HOST) $(CA65_DEP) $(CA65_MC_INT_FLAGS) -l $(@:.o=.lst) -o $@ $<

# Rule to build all folders
$(BUILD_FOLDERS):
	$(Q)mkdir -p $@

# Library files
$(LIB_FP): $(RT_OBJS_FP) $(A800_FP_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating FP library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_ROM_FP): $(RT_OBJS_ROM_FP) $(A800_FP_ROM_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating Cart FP library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_INT): $(RT_OBJS_INT) $(A800_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating INT library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_ROM_INT): $(RT_OBJS_ROM_INT) $(A800_ROM_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating Cart INT library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_A5200): $(A5200_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating Atari-5200 INT library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_MC_A5200): $(MC_A5200_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating Atari-5200 MC library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_MC_INT): $(MC_INT_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating MC INT library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_MC_FP): $(MC_FP_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating MC FP library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_MC_CART_INT): $(MC_CART_INT_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating MC Cart INT library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

$(LIB_MC_CART_FP): $(MC_CART_FP_OBJS) | build/compiler $(AR65_HOST)
	$(ECHO) "Creating MC Cart FP library $@"
	$(Q)rm -f $@
	$(Q)$(AR65_HOST) a $@ $^

# Copy manual to compiler changing the version string.
build/compiler/MANUAL.md: manual.md a5200.md | version.mk build/compiler
	$(Q)LC_ALL=C sed 's/%VERSION%/$(VERSION)/' $(filter %.md,$^) > $@

# Copy other files to compiler folder
build/compiler/%: compiler/% | build/compiler
	$(Q)cp -f $< $@

# Copy compatibility binaries
build/bin/fb$(HOST_EXT): build/bin/fastbasic$(HOST_EXT)
	$(Q)cp -f $< $@

# Copy syntax files to compiler folder
build/compiler/syntax/%: src/syntax/% | build/compiler/syntax
	$(Q)cp -f $< $@

# Copy peephole rule files to compiler folder
build/compiler/peephole/%: src/peephole/% | build/compiler/peephole
	$(Q)cp -f $< $@

# Copy other files to compiler folder
build/compiler/%: compiler/% | build/compiler
	$(Q)cp -f $< $@

# Copy assembly include files from CC65
build/compiler/asminc/%: cc65/asminc/% | build/compiler/asminc
	$(Q)cp -f $< $@


