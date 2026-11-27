/*
 * FastBasic - Fast basic interpreter for the Atari 8-bit computers
 * Copyright (C) 2017-2026 Daniel Serpell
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
 * with this program; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

// mc-codegen.h: Atari MC code generator table/template generator
#pragma once
#include <string>

namespace syntax
{
class sm_list;
}

// Reads the code generator DSL and writes the Atari assembly tables and a
// C++ representation of the token table.  Returns 0 on success.
int dump_mc_codegen(const std::string &input, const std::string &asm_out,
                    const std::string &header_out, const syntax::sm_list &sl);
