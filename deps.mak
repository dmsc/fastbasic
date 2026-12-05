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

# Make dependencies

$(A800_FP_OBJS): src/deftok.inc src/mc.inc
$(A800_OBJS): src/deftok.inc src/mc.inc
$(A800_FP_ROM_OBJS) $(A800_ROM_OBJS): src/deftok.inc src/mc.inc
$(A5200_OBJS): src/mc.inc
$(MC_FP_OBJS) $(MC_INT_OBJS): src/deftok.inc src/mc.inc
$(MC_COMP_OBJS) $(MC_COMP_FP_OBJS): src/deftok.inc src/mc.inc
$(MC_DEBUG_DUMP_OBJS) $(MC_DEBUG_DUMPFULL_OBJS): src/deftok.inc src/mc.inc
build/obj/fp/parse.o: src/parse.asm build/gen/fp/basic.asm
build/obj/int/parse.o: src/parse.asm build/gen/int/basic.asm
build/obj/mc-comp/parse.o: src/parse.asm build/gen/int/basic.asm
build/obj/mc-comp-fp/parse.o: src/parse.asm build/gen/fp/basic.asm

# Assembly dependencies, written by ca65 --create-dep.
MC_COMP_DEPS_OBJS=\
    $(MC_COMP_OBJS) $(MC_COMP_FP_OBJS) \
    $(MC_COMP_DUMP_OBJS) $(MC_COMP_DUMPFULL_OBJS) $(MC_COMP_PARSE_OBJS) \
    $(MC_COMP_ZEROCODE_OBJS) $(MC_COMP_FP_ZEROCODE_OBJS) \
    $(MC_DEBUG_DUMP_OBJS) $(MC_DEBUG_DUMPFULL_OBJS) \
    $(MC_TOKEN_OBJS) $(MC_FP_TOKEN_OBJS) \
    $(MC_RULE_OBJS) $(MC_FP_RULE_OBJS) \
    $(MC_CODEGEN_OBJ) $(MC_FP_CODEGEN_OBJ)
ASM_DEPS=$(OBJS:.o=.d) $(MC_COMP_DEPS_OBJS:.o=.d)

$(FASTBASIC_HOST_OBJ) $(FASTBASIC_TARGET_OBJ): version.mk

# The compiler dependencies - auto-generated from c++ files
FASTBASIC_HOST_DEPS=$(FASTBASIC_HOST_OBJ:.o=.d)
FASTBASIC_TARGET_DEPS=$(FASTBASIC_TARGET_OBJ:.o=.d)
SYNTAX_PARSER_DEPS=$(SYNTAX_PARSER_OBJ:.o=.d)

# Automatic generation of dependency information for C++ files
build/obj/cxx/%.d: src/compiler/%.cc | build/obj/cxx
	@$(CXX) -MM -MP -MF $@ -MT "$(@:.d=.o) $@" $(FB_CXX) $(HOST_CXXFLAGS) $<
ifneq ($(CROSS),)
build/obj/cxx-tgt/%.d: src/compiler/%.cc | build/obj/cxx-tgt
	@$(CROSS)$(CXX) -MM -MP -MF $@ -MT "$(@:.d=.o) $@" $(FB_CXX) $(TARGET_CXXFLAGS) $<
endif

ifneq "$(MAKECMDGOALS)" "clean"
    ifneq "$(MAKECMDGOALS)" "distclean"
        -include $(ASM_DEPS)
        -include $(FASTBASIC_HOST_DEPS)
        -include $(SYNTAX_PARSER_DEPS)
        ifneq ($(CROSS),)
            -include $(FASTBASIC_TARGET_DEPS)
        endif
    endif
endif
