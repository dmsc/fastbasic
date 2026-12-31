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

// compile.h: Main compiler class

#pragma once

#include <string>

namespace syntax
{
class sm_list;
}
class mc_codegen_table;

class compiler
{
  public:
    std::string segname;
    bool do_debug;
    bool optimize;
    bool show_stats;
    bool show_text;
    bool mc;
    bool mc_check;
    const mc_codegen_table *mc_codegen = nullptr;
    std::string mc_dump_ir_file;
    std::string mc_dump_ir_ops_file;
    unsigned short_text;

    compiler();
    int compile_file(std::string input_filename, std::string output_filename,
                     const syntax::sm_list &sl, std::string listing_filename);
};
