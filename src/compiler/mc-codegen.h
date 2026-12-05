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
#include "mc-tokens.h"
#include <map>
#include <set>
#include <string>
#include <vector>

enum mc_repl_id
{
    REPL_BYTE = 1,
    REPL_LO,
    REPL_HI,
    REPL_WORD,
    REPL_LO_RELOC,
    REPL_HI_RELOC,
    REPL_WORD_RELOC,
    REPL_LABEL,
    REPL_VAR_LO,
    REPL_VAR_HI,
    REPL_VAR_LO_P1,
    REPL_VAR_ADDR,
    REPL_VAR_ADDR_P1,
    REPL_COUNT
};

enum class mc_codegen_kind
{
    UNUSED,
    EMPTY,
    TEMPLATE,
    ACTION,
    RUNTIME
};

enum class mc_item_kind
{
    LIT,
    LO,
    HI,
    REPL
};

struct mc_codegen_item
{
    mc_item_kind kind = mc_item_kind::LIT;
    int value = 0;
    std::string symbol;
    int repl = 0;
    int arg = 0;
    int op_index = 0;  // 1-based operand number, 0 for static items
    int var_index = 0; // 1-based variable operand number
};

struct mc_codegen_definition
{
    mc_codegen_kind kind = mc_codegen_kind::UNUSED;
    std::string target;
    std::vector<mc_codegen_item> items;
    int line = 0;
};

class mc_codegen_table
{
  public:
    bool load(const std::string &input, const syntax::sm_list &sl,
              std::string &error);
    const mc_codegen_definition *find(const std::string &name) const;

    std::vector<mc_token_meta> metadata;
    std::map<std::string, mc_codegen_definition> defs;
    std::map<std::string, const mc_token_meta *> meta;
    std::set<std::string> imports;
    std::set<std::string> zp_imports;
};

// Reads the code generator DSL and writes the Atari assembly tables and a
// C++ representation of the token table.  Returns 0 on success.
int dump_mc_codegen(const std::string &input, const std::string &asm_out,
                    const std::string &header_out, const syntax::sm_list &sl);
