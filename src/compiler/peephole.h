/*
 * FastBasic - Fast basic interpreter for the Atari 8-bit computers
 * Copyright (C) 2017-2025 Daniel Serpell
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program.  If not, see <http://www.gnu.org/licenses/>
 */

// peephole.h: Peephole optimizer

#pragma once

#include "codew.h"
#include <cstddef>
#include <string>
#include <vector>

class parse;

namespace syntax
{
class sm_list;
}
namespace peephole_dsl
{
struct program;
}

// The mc flag enables peephole rules that are only valid for the machine-code
// target.  When mc is set, s supplies the label information used by the
// whole-program MC passes.
void do_peephole(std::vector<codew> &code, bool mc = false, parse *s = nullptr);
void do_peephole_rules(std::vector<codew> &code, bool mc = false,
                       size_t var_count = 0);
void set_peephole_program(const peephole_dsl::program *program);
int dump_code_tokens(const std::vector<codew> &code,
                     const syntax::sm_list &sl, const std::string &outfile,
                     bool operands = false);

// Host-only generator for the Atari MC compiler: serialize the MC peephole
// phases, target token IDs and validation result.  Returns 0 on success.
int dump_mc_peephole(const std::string &outfile, const syntax::sm_list &sl);
int dump_mc_rules(const std::string &outfile, const syntax::sm_list &sl);
