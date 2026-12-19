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

// mc-codegen.cc: parse the MC code generator DSL and emit tables/templates
#include "mc-codegen.h"
#include "mc-tokens.h"
#include <algorithm>
#include <cctype>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace
{
struct Opcode
{
    int code;
    int width; // 0 implied, 1 byte, 2 word
    bool relative;
};

const std::map<std::string, Opcode> &opcodes()
{
    static const std::map<std::string, Opcode> table = {
        {"ADC.I", {0x69, 1, false}},  {"ADC.Z", {0x65, 1, false}},
        {"ADC.ZX", {0x75, 1, false}}, {"ADC.A", {0x6D, 2, false}},
        {"ADC.AX", {0x7D, 2, false}}, {"ADC.AY", {0x79, 2, false}},
        {"ADC.IX", {0x61, 1, false}}, {"ADC.IY", {0x71, 1, false}},
        {"AND.I", {0x29, 1, false}},  {"AND.Z", {0x25, 1, false}},
        {"AND.ZX", {0x35, 1, false}}, {"AND.A", {0x2D, 2, false}},
        {"AND.AX", {0x3D, 2, false}}, {"AND.AY", {0x39, 2, false}},
        {"AND.IX", {0x21, 1, false}}, {"AND.IY", {0x31, 1, false}},
        {"ASL", {0x0A, 0, false}},    {"ASL.Z", {0x06, 1, false}},
        {"ASL.ZX", {0x16, 1, false}}, {"ASL.A", {0x0E, 2, false}},
        {"ASL.AX", {0x1E, 2, false}},
        {"BCC", {0x90, 1, true}},     {"BCS", {0xB0, 1, true}},
        {"BEQ", {0xF0, 1, true}},     {"BMI", {0x30, 1, true}},
        {"BNE", {0xD0, 1, true}},     {"BPL", {0x10, 1, true}},
        {"BVC", {0x50, 1, true}},     {"BVS", {0x70, 1, true}},
        {"BIT.Z", {0x24, 1, false}},  {"BIT.A", {0x2C, 2, false}},
        {"BRK", {0x00, 0, false}},
        {"CLC", {0x18, 0, false}},    {"CLD", {0xD8, 0, false}},
        {"CLI", {0x58, 0, false}},    {"CLV", {0xB8, 0, false}},
        {"CMP.I", {0xC9, 1, false}},  {"CMP.Z", {0xC5, 1, false}},
        {"CMP.ZX", {0xD5, 1, false}}, {"CMP.A", {0xCD, 2, false}},
        {"CMP.AX", {0xDD, 2, false}}, {"CMP.AY", {0xD9, 2, false}},
        {"CMP.IX", {0xC1, 1, false}}, {"CMP.IY", {0xD1, 1, false}},
        {"CPX.I", {0xE0, 1, false}},  {"CPX.Z", {0xE4, 1, false}},
        {"CPX.A", {0xEC, 2, false}},
        {"CPY.I", {0xC0, 1, false}},  {"CPY.Z", {0xC4, 1, false}},
        {"CPY.A", {0xCC, 2, false}},
        {"DEC.Z", {0xC6, 1, false}},  {"DEC.ZX", {0xD6, 1, false}},
        {"DEC.A", {0xCE, 2, false}},
        {"DEC.AX", {0xDE, 2, false}},
        {"DEX", {0xCA, 0, false}},    {"DEY", {0x88, 0, false}},
        {"EOR.I", {0x49, 1, false}},  {"EOR.Z", {0x45, 1, false}},
        {"EOR.ZX", {0x55, 1, false}}, {"EOR.A", {0x4D, 2, false}},
        {"EOR.AX", {0x5D, 2, false}}, {"EOR.AY", {0x59, 2, false}},
        {"EOR.IX", {0x41, 1, false}}, {"EOR.IY", {0x51, 1, false}},
        {"INC.Z", {0xE6, 1, false}},  {"INC.ZX", {0xF6, 1, false}},
        {"INC.A", {0xEE, 2, false}},  {"INC.AX", {0xFE, 2, false}},
        {"INX", {0xE8, 0, false}},    {"INY", {0xC8, 0, false}},
        {"JMP.A", {0x4C, 2, false}},  {"JMP.I", {0x6C, 2, false}},
        {"JMP.IX", {0x7C, 2, false}}, {"JSR.A", {0x20, 2, false}},
        {"LDA.I", {0xA9, 1, false}},  {"LDA.Z", {0xA5, 1, false}},
        {"LDA.ZX", {0xB5, 1, false}}, {"LDA.A", {0xAD, 2, false}},
        {"LDA.AX", {0xBD, 2, false}}, {"LDA.AY", {0xB9, 2, false}},
        {"LDA.IX", {0xA1, 1, false}}, {"LDA.IY", {0xB1, 1, false}},
        {"LDX.I", {0xA2, 1, false}},  {"LDX.Z", {0xA6, 1, false}},
        {"LDX.ZY", {0xB6, 1, false}}, {"LDX.A", {0xAE, 2, false}},
        {"LDX.AY", {0xBE, 2, false}},
        {"LDY.I", {0xA0, 1, false}},  {"LDY.Z", {0xA4, 1, false}},
        {"LDY.ZX", {0xB4, 1, false}}, {"LDY.A", {0xAC, 2, false}},
        {"LDY.AX", {0xBC, 2, false}},
        {"LSR", {0x4A, 0, false}},    {"LSR.Z", {0x46, 1, false}},
        {"LSR.ZX", {0x56, 1, false}}, {"LSR.A", {0x4E, 2, false}},
        {"LSR.AX", {0x5E, 2, false}},
        {"NOP", {0xEA, 0, false}},
        {"ORA.I", {0x09, 1, false}},  {"ORA.Z", {0x05, 1, false}},
        {"ORA.ZX", {0x15, 1, false}}, {"ORA.A", {0x0D, 2, false}},
        {"ORA.AX", {0x1D, 2, false}}, {"ORA.AY", {0x19, 2, false}},
        {"ORA.IX", {0x01, 1, false}}, {"ORA.IY", {0x11, 1, false}},
        {"PHA", {0x48, 0, false}},    {"PHP", {0x08, 0, false}},
        {"PLA", {0x68, 0, false}},    {"PLP", {0x28, 0, false}},
        {"ROL", {0x2A, 0, false}},    {"ROL.Z", {0x26, 1, false}},
        {"ROL.ZX", {0x36, 1, false}}, {"ROL.A", {0x2E, 2, false}},
        {"ROL.AX", {0x3E, 2, false}},
        {"ROR", {0x6A, 0, false}},    {"ROR.Z", {0x66, 1, false}},
        {"ROR.ZX", {0x76, 1, false}}, {"ROR.A", {0x6E, 2, false}},
        {"ROR.AX", {0x7E, 2, false}},
        {"RTI", {0x40, 0, false}},    {"RTS", {0x60, 0, false}},
        {"SBC.I", {0xE9, 1, false}},  {"SBC.Z", {0xE5, 1, false}},
        {"SBC.ZX", {0xF5, 1, false}}, {"SBC.A", {0xED, 2, false}},
        {"SBC.AX", {0xFD, 2, false}}, {"SBC.AY", {0xF9, 2, false}},
        {"SBC.IX", {0xE1, 1, false}}, {"SBC.IY", {0xF1, 1, false}},
        {"SEC", {0x38, 0, false}},    {"SED", {0xF8, 0, false}},
        {"SEI", {0x78, 0, false}},
        {"STA.Z", {0x85, 1, false}},  {"STA.ZX", {0x95, 1, false}},
        {"STA.A", {0x8D, 2, false}},  {"STA.AX", {0x9D, 2, false}},
        {"STA.AY", {0x99, 2, false}}, {"STA.IX", {0x81, 1, false}},
        {"STA.IY", {0x91, 1, false}},
        {"STX.Z", {0x86, 1, false}},  {"STX.ZY", {0x96, 1, false}},
        {"STX.A", {0x8E, 2, false}},
        {"STY.Z", {0x84, 1, false}},  {"STY.ZX", {0x94, 1, false}},
        {"STY.A", {0x8C, 2, false}},
        {"TAX", {0xAA, 0, false}},    {"TAY", {0xA8, 0, false}},
        {"TSX", {0xBA, 0, false}},    {"TXA", {0x8A, 0, false}},
        {"TXS", {0x9A, 0, false}},    {"TYA", {0x98, 0, false}},
    };
    return table;
}

const char *repl_label(int id)
{
    switch(id)
    {
    case REPL_BYTE:
        return "mc_repl_byte";
    case REPL_LO:
        return "mc_repl_lo";
    case REPL_HI:
        return "mc_repl_hi";
    case REPL_WORD:
        return "mc_repl_word";
    case REPL_LABEL:
        return "mc_repl_label";
    case REPL_VAR_LO:
        return "mc_repl_var_lo";
    case REPL_VAR_HI:
        return "mc_repl_var_hi";
    case REPL_VAR_ADDR:
        return "mc_repl_var_addr";
    case REPL_VAR_ADDR_P1:
        return "mc_repl_var_addr_p1";
    default:
        return "mc_repl_bad";
    }
}

const char *repl_enum(int id)
{
    switch(id)
    {
    case REPL_BYTE:
        return "MC_REPL_BYTE";
    case REPL_LO:
        return "MC_REPL_LO";
    case REPL_HI:
        return "MC_REPL_HI";
    case REPL_WORD:
        return "MC_REPL_WORD";
    case REPL_LABEL:
        return "MC_REPL_LABEL";
    case REPL_VAR_LO:
        return "MC_REPL_VAR_LO";
    case REPL_VAR_HI:
        return "MC_REPL_VAR_HI";
    case REPL_VAR_ADDR:
        return "MC_REPL_VAR_ADDR";
    case REPL_VAR_ADDR_P1:
        return "MC_REPL_VAR_ADDR_P1";
    default:
        return "MC_REPL_BAD";
    }
}

int repl_width(int id)
{
    switch(id)
    {
    case REPL_WORD:
    case REPL_LABEL:
    case REPL_VAR_ADDR:
    case REPL_VAR_ADDR_P1:
        return 2;
    default:
        return 1;
    }
}

std::string trim(const std::string &s)
{
    size_t b = s.find_first_not_of(" \t\r\n");
    if(b == std::string::npos)
        return "";
    size_t e = s.find_last_not_of(" \t\r\n");
    return s.substr(b, e - b + 1);
}

std::string lower(std::string s)
{
    for(auto &c : s)
        c = (char)std::tolower((unsigned char)c);
    return s;
}

bool valid_symbol(const std::string &s)
{
    if(s.empty() || !(std::isalpha((unsigned char)s[0]) || s[0] == '_'))
        return false;
    for(char c : s)
        if(!(std::isalnum((unsigned char)c) || c == '_'))
            return false;
    return true;
}

bool zero_page_mode(const std::string &mnemonic)
{
    const auto dot = mnemonic.find('.');
    if(dot == std::string::npos)
        return false;
    const auto mode = mnemonic.substr(dot + 1);
    return mode == "Z" || mode == "ZX" || mode == "ZY" || mode == "IX" ||
           mode == "IY";
}

bool valid_token_name(const std::string &s)
{
    if(s.empty())
        return false;
    for(char c : s)
        if(!(std::isalnum((unsigned char)c) || c == '_'))
            return false;
    return true;
}

std::string strip_tok(const std::string &s)
{
    if(s.rfind("TOK_", 0) == 0)
        return s.substr(4);
    return s;
}

struct Operand
{
    char kind;
    int offset;
    int index;
};

std::vector<Operand> parse_pattern(const std::string &pat)
{
    std::vector<Operand> out;
    // Offsets are relative to the token byte, which is what mc_code_operand
    // and mc_gen_fix_label_at expect.
    int off = 1;
    for(char c : pat)
    {
        int size = 0;
        if(c == 'b' || c == 'v')
            size = 1;
        else if(c == 'w' || c == 'l')
            size = 2;
        else if(c == 'f')
            size = 6;
        out.push_back({c, off, (int)out.size() + 1});
        off += size;
    }
    return out;
}

using DefKind = mc_codegen_kind;
using ItemKind = mc_item_kind;
using Item = mc_codegen_item;
using Definition = mc_codegen_definition;

struct FileContext
{
    std::string name;
    int line = 0;
    std::istream *in = nullptr;
    mc_codegen_table *tab = nullptr;
    std::map<std::string, mc_token_meta> extra_meta;
    bool extra_def = false;
    std::string error;
};

bool fail(FileContext &c, int line, const std::string &msg)
{
    c.error = c.name + ":" + std::to_string(line) + ": " + msg;
    return false;
}

bool get_line(FileContext &c, std::string &line)
{
    if(!std::getline(*c.in, line))
        return false;
    c.line++;
    size_t hash = line.find('#');
    if(hash != std::string::npos)
        line.erase(hash);
    line = trim(line);
    return true;
}

bool add_repl(FileContext &c, int line, const std::string &expr,
              const mc_token_meta &meta, int expected_width,
              std::vector<Item> &items)
{
    auto pat = parse_pattern(meta.pattern);
    size_t colon = expr.find(':');
    if(colon == std::string::npos)
        return fail(c, line, "invalid operand expression '" + expr + "'");

    std::string head = expr.substr(0, colon);
    std::string what = expr.substr(colon + 1);

    if(head.rfind("op", 0) == 0 && head.size() > 2 &&
       std::isdigit((unsigned char)head[2]))
    {
        int n = std::stoi(head.substr(2));
        if(n < 1 || n > (int)pat.size())
            return fail(c, line, "token has no operand " + head);
        const Operand &op = pat[n - 1];
        int width = 0;
        int id = 0;
        if(op.kind == 'b')
        {
            if(what != "byte")
                return fail(c, line, "byte operand needs ':byte'");
            id = REPL_BYTE;
            width = 1;
        }
        else if(op.kind == 'w')
        {
            if(what == "lo")
                id = REPL_LO;
            else if(what == "hi")
                id = REPL_HI;
            else if(what == "word")
                id = REPL_WORD;
            else if(what == "lo_reloc")
                id = REPL_LO;
            else if(what == "hi_reloc")
                id = REPL_HI;
            else if(what == "word_reloc")
                id = REPL_WORD;
            else
                return fail(c, line, "invalid word operand '" + what + "'");
            width = repl_width(id);
        }
        else if(op.kind == 'l')
        {
            if(what != "label")
                return fail(c, line, "label operand needs ':label'");
            id = REPL_LABEL;
            width = 2;
        }
        else
            return fail(c, line, "operand " + head + " cannot be used in a template");

        if(width != expected_width)
            return fail(c, line, "operand '" + expr + "' has width " +
                                     std::to_string(width) + ", expected " +
                                     std::to_string(expected_width));
        if(op.offset > 7)
            return fail(c, line, "operand offset does not fit the template");
        items.push_back({ItemKind::REPL, 0, "", id, op.offset, op.index, 0});
        return true;
    }

    if(head.rfind("var", 0) == 0 && head.size() > 3 &&
       std::isdigit((unsigned char)head[3]))
    {
        int n = std::stoi(head.substr(3));
        int off = n == 1 ? meta.var0 : n == 2 ? meta.var1 : n == 3 ? meta.var2 : 0xFF;
        if(off == 0xFF)
            return fail(c, line, "token has no variable operand " + head);
        off += 1; // include the token byte
        int op_index = 0, vn = 0;
        for(const auto &op : pat)
            if(op.kind == 'v' && ++vn == n)
                op_index = op.index;
        int id = 0;
        if(what == "lo")
            id = REPL_VAR_LO;
        else if(what == "hi")
            id = REPL_VAR_HI;
        else if(what == "addr")
            id = REPL_VAR_ADDR;
        else if(what == "addr_p1")
            id = REPL_VAR_ADDR_P1;
        else
            return fail(c, line, "invalid variable operand '" + what + "'");
        int width = repl_width(id);
        if(width != expected_width)
            return fail(c, line, "operand '" + expr + "' has width " +
                                     std::to_string(width) + ", expected " +
                                     std::to_string(expected_width));
        if(off > 7)
            return fail(c, line, "operand offset does not fit the template");
        items.push_back({ItemKind::REPL, 0, "", id, off, op_index, n});
        return true;
    }

    return fail(c, line, "invalid operand expression '" + expr + "'");
}

bool parse_symbol_expr(const std::string &s, std::string &sym, int &off)
{
    size_t pos = 0;
    while(pos < s.size() &&
          (std::isalnum((unsigned char)s[pos]) || s[pos] == '_'))
        pos++;
    sym = s.substr(0, pos);
    if(!valid_symbol(sym))
        return false;
    off = 0;
    if(pos != s.size())
    {
        if(s[pos] != '+' && s[pos] != '-')
            return false;
        bool neg = s[pos] == '-';
        if(pos + 1 == s.size())
            return false;
        try
        {
            size_t used = 0;
            int v = std::stoi(s.substr(pos + 1), &used, 0);
            if(pos + 1 + used != s.size())
                return false;
            off = neg ? -v : v;
        }
        catch(...)
        {
            return false;
        }
    }
    return true;
}

std::string symbol_text(const std::string &sym, int off)
{
    if(off == 0)
        return sym;
    return sym + (off > 0 ? "+" : "") + std::to_string(off);
}

bool parse_operand(FileContext &c, int line, const std::string &expr,
                   const mc_token_meta &meta, int expected_width,
                   bool zero_page, std::vector<Item> &items)
{
    auto &imports = zero_page ? c.tab->zp_imports : c.tab->imports;
    if(!expr.empty() && (expr[0] == '$' || std::isdigit((unsigned char)expr[0])))
    {
        if(expected_width != 1)
            return fail(c, line, "numeric literal has wrong width");
        int value = 0;
        try
        {
            size_t used = 0;
            if(expr[0] == '$')
            {
                value = std::stoi(expr.substr(1), &used, 16);
                used += 1;
            }
            else
                value = std::stoi(expr, &used, 0);
            if(used != expr.size() || value < 0 || value > 0xFF)
                return fail(c, line, "invalid byte literal '" + expr + "'");
        }
        catch(...)
        {
            return fail(c, line, "invalid byte literal '" + expr + "'");
        }
        items.push_back({ItemKind::LIT, value, "", 0, 0});
        return true;
    }
    if(expr.rfind("lb:", 0) == 0 || expr.rfind("hb:", 0) == 0)
    {
        std::string sym;
        int off;
        if(!parse_symbol_expr(expr.substr(3), sym, off))
            return fail(c, line, "invalid symbol expression '" + expr + "'");
        if(expected_width != 1)
            return fail(c, line, "one-byte symbol operand has wrong width");
        if(!c.extra_def)
            imports.insert(sym);
        items.push_back({expr[0] == 'l' ? ItemKind::LO : ItemKind::HI, 0,
                         symbol_text(sym, off), 0, 0});
        return true;
    }
    if(expr.rfind("lw:", 0) == 0)
    {
        std::string val = expr.substr(3);
        if(!val.empty() &&
           (val[0] == '$' || std::isdigit((unsigned char)val[0])))
        {
            try
            {
                size_t used = 0;
                int n;
                if(val[0] == '$')
                {
                    n = std::stoi(val.substr(1), &used, 16);
                    used += 1;
                }
                else
                    n = std::stoi(val, &used, 0);
                if(used != val.size() || n < 0 || n > 0xFFFF)
                    return fail(c, line, "invalid word literal '" + expr + "'");
                if(expected_width != 2)
                    return fail(c, line, "word literal has wrong width");
                items.push_back({ItemKind::LIT, n & 0xFF, "", 0, 0});
                items.push_back({ItemKind::LIT, (n >> 8) & 0xFF, "", 0, 0});
                return true;
            }
            catch(...)
            {
                return fail(c, line, "invalid word literal '" + expr + "'");
            }
        }
        std::string sym;
        int off;
        if(!parse_symbol_expr(val, sym, off))
            return fail(c, line, "invalid symbol expression '" + expr + "'");
        if(expected_width != 2)
            return fail(c, line, "word symbol operand has wrong width");
        if(!c.extra_def)
            imports.insert(sym);
        std::string text = symbol_text(sym, off);
        items.push_back({ItemKind::LO, 0, text, 0, 0});
        items.push_back({ItemKind::HI, 0, text, 0, 0});
        return true;
    }
    if(expr.rfind("op", 0) == 0 || expr.rfind("var", 0) == 0)
        return add_repl(c, line, expr, meta, expected_width, items);
    return fail(c, line, "invalid operand '" + expr + "'");
}

bool parse_template(FileContext &c, int name_line, const std::string &name,
                    Definition &def)
{
    const mc_token_meta *mit;
    c.extra_def = false;
    auto known = c.tab->meta.find(name);
    if(known != c.tab->meta.end())
        mit = known->second;
    else
    {
        c.extra_def = true;
        auto extra = c.extra_meta.find(name);
        if(extra == c.extra_meta.end())
        {
            mc_token_meta m;
            if(!mc_token_layout(name, m))
                return fail(c, name_line, "unknown token '" + name + "'");
            m.name = name;
            m.id = -1;
            m.parser = false;
            extra = c.extra_meta.emplace(name, std::move(m)).first;
        }
        mit = &extra->second;
    }
    def.kind = DefKind::TEMPLATE;
    def.line = name_line;
    int pc = 0;
    std::set<int> starts;
    std::vector<std::pair<int, int>> branches;
    bool ended = false;
    std::string line;
    while(get_line(c, line))
    {
        if(line.empty())
            continue;
        std::istringstream iss(line);
        std::string mnemonic;
        iss >> mnemonic;
        std::string rest;
        std::getline(iss, rest);
        rest = trim(rest);
        if(lower(mnemonic) == "end")
        {
            ended = true;
            break;
        }
        auto it = opcodes().find(mnemonic);
        if(it == opcodes().end())
            return fail(c, c.line, "unknown opcode '" + mnemonic + "'");
        const Opcode &op = it->second;
        starts.insert(pc);
        if(op.width == 0)
        {
            if(!rest.empty())
                return fail(c, c.line, "opcode takes no operand");
            def.items.push_back({ItemKind::LIT, op.code, "", 0, 0});
            pc += 1;
        }
        else if(op.relative)
        {
            if(rest.size() < 2 || rest[0] != '*')
                return fail(c, c.line, "branch operand must be *+N or *-N");
            int delta = 0;
            try
            {
                size_t pos = 0;
                delta = std::stoi(rest.substr(1), &pos, 0);
                if(1 + pos != rest.size())
                    return fail(c, c.line, "invalid branch target '" + rest + "'");
            }
            catch(...)
            {
                return fail(c, c.line, "invalid branch target '" + rest + "'");
            }
            int target = pc + delta;
            int disp = target - (pc + 2);
            if(disp < -128 || disp > 127)
                return fail(c, c.line, "branch out of range");
            def.items.push_back({ItemKind::LIT, op.code, "", 0, 0});
            def.items.push_back({ItemKind::LIT, disp & 0xFF, "", 0, 0});
            branches.emplace_back(target, c.line);
            pc += 2;
        }
        else
        {
            def.items.push_back({ItemKind::LIT, op.code, "", 0, 0});
            std::vector<Item> items;
            if(!parse_operand(c, c.line, rest, *mit, op.width,
                              zero_page_mode(mnemonic), items))
                return false;
            def.items.insert(def.items.end(), items.begin(), items.end());
            pc += 1 + op.width;
        }
    }
    if(!ended)
        return fail(c, name_line, "template has no 'end'");
    starts.insert(pc);
    for(const auto &b : branches)
        if(b.first < 0 || b.first > pc || starts.find(b.first) == starts.end())
            return fail(c, b.second, "branch target is not an instruction boundary");
    return true;
}

bool parse_dsl(FileContext &c)
{
    std::string line;
    while(get_line(c, line))
    {
        if(line.empty())
            continue;
        std::istringstream iss(line);
        std::string kw, name, target;
        iss >> kw;
        std::string lkw = lower(kw);
        if(lkw == "template")
        {
            iss >> name;
            if(!valid_token_name(name))
                return fail(c, c.line, "invalid template name");
            if(c.tab->defs.count(name))
                return fail(c, c.line, "duplicate token definition '" + name + "'");
            Definition def;
            if(!parse_template(c, c.line, name, def))
                return false;
            c.tab->defs[name] = std::move(def);
        }
        else if(lkw == "action" || lkw == "runtime")
        {
            iss >> name >> target;
            if(!valid_token_name(name) || !valid_symbol(target))
                return fail(c, c.line, "invalid action/runtime definition");
            if(lkw == "action" && target.rfind("mc_gen_", 0) != 0)
                return fail(c, c.line, "action target must start with 'mc_gen_'");
            if(lkw == "runtime" && target.rfind("EXE_", 0) != 0)
                return fail(c, c.line, "runtime target must start with 'EXE_'");
            if(c.tab->defs.count(name))
                return fail(c, c.line, "duplicate token definition '" + name + "'");
            Definition def;
            def.kind = lkw == "action" ? DefKind::ACTION : DefKind::RUNTIME;
            def.target = target;
            def.line = c.line;
            c.tab->defs[name] = std::move(def);
        }
        else if(lkw == "empty" || lkw == "unused")
        {
            iss >> name;
            if(!valid_token_name(name))
                return fail(c, c.line, "invalid token name");
            if(c.tab->defs.count(name))
                return fail(c, c.line, "duplicate token definition '" + name + "'");
            Definition def;
            def.kind = lkw == "empty" ? DefKind::EMPTY : DefKind::UNUSED;
            def.line = c.line;
            c.tab->defs[name] = std::move(def);
        }
        else
            return fail(c, c.line, "unknown directive '" + kw + "'");
    }
    return true;
}

void emit_byte_list(std::ostream &out, const std::vector<std::string> &vals)
{
    for(size_t i = 0; i < vals.size(); i++)
    {
        if(i % 8 == 0)
            out << (i ? "\n" : "") << "        .byte ";
        else
            out << ", ";
        out << vals[i];
    }
    if(!vals.empty())
        out << "\n";
}

static const int mc_lit_bytes[] = {0xA2, 0x8D, 0xA9, 0xAE,
                                    0xAD, 0xCD, 0x85, 0x8E};

static const int mc_lit_seq[][2] = {
    {0x18, 0x6D}, {0x8A, 0xED}, {0x38, 0xED}, {0x18, 0xED},
    {0xC9, 0x00}, {0x50, 0x05}, {0x18, 0xE5}, {0xD0, 0x03}};

static int static_pair_at(const std::vector<Item> &run, size_t off)
{
    if(off + 1 >= run.size() || run[off].kind != ItemKind::LIT ||
       run[off + 1].kind != ItemKind::LIT)
        return -1;
    for(size_t i = 0; i < sizeof(mc_lit_seq) / sizeof(mc_lit_seq[0]); i++)
        if(run[off].value == mc_lit_seq[i][0] &&
           run[off + 1].value == mc_lit_seq[i][1])
            return (int)i;
    return -1;
}

size_t emit_static_run(std::ostream &out, const std::vector<Item> &run,
                       bool final)
{
    if(!final && run.size() == 2)
    {
        int pair = static_pair_at(run, 0);
        if(pair >= 0)
        {
            out << "        .byte $" << std::hex
                << (0x80 | (10 << 3) | pair) << std::dec << "\n";
            return 1;
        }
    }
    if(!final && run.size() == 1 && run[0].kind == ItemKind::LIT)
    {
        for(size_t i = 0; i < sizeof(mc_lit_bytes) / sizeof(mc_lit_bytes[0]);
            i++)
            if(run[0].value == mc_lit_bytes[i])
            {
                out << "        .byte $" << std::hex
                    << (0x80 | (9 << 3) | i) << std::dec << "\n";
                return 1;
            }
    }
    if(run.size() >= 3)
    {
        int pair = static_pair_at(run, 0);
        if(pair >= 0)
        {
            out << "        .byte $" << std::hex
                << (0x80 | (10 << 3) | pair) << std::dec << "\n";
            std::vector<Item> rest(run.begin() + 2, run.end());
            return 1 + emit_static_run(out, rest, final);
        }
    }
    size_t bytes = 0;
    size_t i = 0;
    while(i < run.size())
    {
        size_t n = std::min<size_t>(run.size() - i, 63);
        bool last = final && i + n == run.size();
        out << "        .byte " << (n | (last ? 0x40 : 0));
        for(size_t j = 0; j < n; j++)
        {
            const Item &it = run[i + j];
            out << ", ";
            if(it.kind == ItemKind::LIT)
            {
                char buf[8];
                std::snprintf(buf, sizeof(buf), "$%02X", it.value & 0xFF);
                out << buf;
            }
            else if(it.kind == ItemKind::LO)
                out << "<(" << it.symbol << ")";
            else
                out << ">(" << it.symbol << ")";
        }
        out << "\n";
        bytes += 1 + n;
        i += n;
    }
    return bytes;
}

size_t emit_template(std::ostream &out, const std::string &name,
                      const std::vector<Item> &items, int tail_slot = -1,
                      size_t tail_prefix = 0)
{
    out << "mc_tpl_" << name << ":\n";
    size_t bytes = 0;
    std::vector<Item> run;
    for(const auto &it : items)
    {
        if(it.kind == ItemKind::REPL)
        {
            bytes += emit_static_run(out, run, false);
            run.clear();
            out << "        .byte $" << std::hex
                << (0x80 | ((it.repl - 1) << 3) | it.arg) << std::dec << "\n";
            bytes += 1;
        }
        else
            run.push_back(it);
    }
    if(run.empty())
    {
        out << "        .byte $40\n";
        bytes += 1;
    }
    else if(tail_slot >= 0 && tail_prefix <= run.size())
    {
        std::vector<Item> prefix(run.begin(), run.begin() + tail_prefix);
        if(!prefix.empty())
            bytes += emit_static_run(out, prefix, false);
        out << "        .byte $" << std::hex
            << (0x80 | (11 << 3) | tail_slot) << std::dec << "\n";
        bytes += 1;
    }
    else
        bytes += emit_static_run(out, run, true);
    return bytes;
}

// Static literal-run helpers for shared template tails.  They mirror the
// byte counts and item comparisons used by emit_static_run().
static bool same_static_item(const Item &a, const Item &b)
{
    return a.kind == b.kind && a.value == b.value && a.symbol == b.symbol;
}

static bool same_static_run(const std::vector<Item> &a,
                            const std::vector<Item> &b)
{
    if(a.size() != b.size())
        return false;
    for(size_t i = 0; i < a.size(); i++)
        if(!same_static_item(a[i], b[i]))
            return false;
    return true;
}

static std::vector<Item> final_literal_run(const std::vector<Item> &items)
{
    size_t start = 0;
    for(size_t i = 0; i < items.size(); i++)
        if(items[i].kind == ItemKind::REPL)
            start = i + 1;
    return std::vector<Item>(items.begin() + start, items.end());
}

static bool static_run_is_single(const std::vector<Item> &run)
{
    if(run.size() != 1 || run[0].kind != ItemKind::LIT)
        return false;
    for(size_t i = 0; i < sizeof(mc_lit_bytes) / sizeof(mc_lit_bytes[0]); i++)
        if(run[0].value == mc_lit_bytes[i])
            return true;
    return false;
}

static size_t static_run_size(const std::vector<Item> &run, bool final)
{
    if(!final && run.size() == 2 && static_pair_at(run, 0) >= 0)
        return 1;
    if(!final && static_run_is_single(run))
        return 1;
    if(run.size() >= 3 && static_pair_at(run, 0) >= 0)
    {
        std::vector<Item> rest(run.begin() + 2, run.end());
        return 1 + static_run_size(rest, final);
    }
    size_t bytes = 0;
    size_t i = 0;
    while(i < run.size())
    {
        size_t n = std::min<size_t>(run.size() - i, 63);
        bytes += 1 + n;
        i += n;
    }
    return bytes;
}

static bool static_run_has_suffix(const std::vector<Item> &run,
                                  const std::vector<Item> &tail)
{
    if(tail.size() > run.size())
        return false;
    size_t off = run.size() - tail.size();
    for(size_t i = 0; i < tail.size(); i++)
        if(!same_static_item(run[off + i], tail[i]))
            return false;
    return true;
}

static size_t tail_run_size(const std::vector<Item> &run,
                            const std::vector<Item> &tail)
{
    size_t prefix_len = run.size() - tail.size();
    std::vector<Item> prefix(run.begin(), run.begin() + prefix_len);
    return (prefix.empty() ? 0 : static_run_size(prefix, false)) + 1;
}

static std::string static_item_key(const Item &it)
{
    switch(it.kind)
    {
    case ItemKind::LIT:
        return "L" + std::to_string(it.value);
    case ItemKind::LO:
        return "l" + it.symbol;
    case ItemKind::HI:
        return "h" + it.symbol;
    default:
        return "?";
    }
}

static std::string static_run_key(const std::vector<Item> &run)
{
    std::string key;
    for(const auto &it : run)
    {
        key += static_item_key(it);
        key += '/';
    }
    return key;
}

struct TailUse
{
    int slot;
    size_t prefix;
};

// Net size change from sharing up to eight final literal-run suffixes.
static int tail_net_size(
    const std::vector<std::pair<std::string, std::vector<Item>>> &templates,
    const std::vector<std::vector<Item>> &selected)
{
    size_t saving = 0;
    for(const auto &t : templates)
    {
        size_t old_size = static_run_size(t.second, true);
        size_t best = 0;
        for(const auto &tail : selected)
        {
            if(!static_run_has_suffix(t.second, tail))
                continue;
            size_t new_size = tail_run_size(t.second, tail);
            if(old_size > new_size)
                best = std::max(best, old_size - new_size);
        }
        saving += best;
    }
    size_t cost = 0;
    for(const auto &tail : selected)
        cost += static_run_size(tail, true) + 2;
    // 4 bytes of dispatcher and 13 bytes for the tail handler.
    return (int)saving - (int)cost - 17;
}

static std::vector<std::vector<Item>> select_shared_tails(
    const std::vector<std::pair<std::string, std::vector<Item>>> &templates,
    std::map<std::string, TailUse> &uses)
{
    std::map<std::string, std::vector<Item>> candidates;
    for(const auto &t : templates)
    {
        const auto &run = t.second;
        for(size_t k = 2; k <= run.size() && k <= 63; k++)
        {
            std::vector<Item> tail(run.end() - k, run.end());
            candidates[static_run_key(tail)] = std::move(tail);
        }
    }

    std::vector<std::vector<Item>> selected;
    int cur = tail_net_size(templates, selected);
    while(selected.size() < 8)
    {
        int best = cur;
        const std::vector<Item> *best_tail = nullptr;
        for(const auto &c : candidates)
        {
            bool used = false;
            for(const auto &s : selected)
                if(same_static_run(s, c.second))
                    used = true;
            if(used)
                continue;
            auto trial = selected;
            trial.push_back(c.second);
            int net = tail_net_size(templates, trial);
            if(net > best)
            {
                best = net;
                best_tail = &c.second;
            }
        }
        if(!best_tail)
            break;
        selected.push_back(*best_tail);
        cur = best;
    }

    uses.clear();
    for(const auto &t : templates)
    {
        size_t old_size = static_run_size(t.second, true);
        size_t best = 0;
        int best_slot = -1;
        size_t best_prefix = 0;
        for(size_t slot = 0; slot < selected.size(); slot++)
        {
            const auto &tail = selected[slot];
            if(!static_run_has_suffix(t.second, tail))
                continue;
            size_t new_size = tail_run_size(t.second, tail);
            if(old_size > new_size && old_size - new_size > best)
            {
                best = old_size - new_size;
                best_slot = (int)slot;
                best_prefix = t.second.size() - tail.size();
            }
        }
        if(best_slot >= 0)
        {
            TailUse use;
            use.slot = best_slot;
            use.prefix = best_prefix;
            uses[t.first] = use;
        }
    }
    return selected;
}

std::string target_for(const std::string &name, const Definition &d)
{
    switch(d.kind)
    {
    case DefKind::TEMPLATE:
        return "mc_tpl_" + name;
    case DefKind::RUNTIME:
        // Runtime tokens store the JSR target directly in the token table;
        // the high-bit marker distinguishes them from templates/actions.
        return d.target;
    case DefKind::EMPTY:
        return "mc_tpl_empty";
    case DefKind::ACTION:
        return d.target;
    default:
        return "0";
    }
}

const char *kind_enum(DefKind k)
{
    switch(k)
    {
    case DefKind::EMPTY:
        return "MC_CG_EMPTY";
    case DefKind::TEMPLATE:
        return "MC_CG_TEMPLATE";
    case DefKind::ACTION:
        return "MC_CG_ACTION";
    case DefKind::RUNTIME:
        return "MC_CG_RUNTIME";
    default:
        return "MC_CG_UNUSED";
    }
}

std::string c_string(const std::string &s)
{
    std::string out = "\"";
    for(char c : s)
    {
        if(c == '\\' || c == '"')
            out += '\\';
        out += c;
    }
    out += '"';
    return out;
}
} // namespace

bool mc_codegen_table::load(const std::string &input, const syntax::sm_list &sl,
                            std::string &error)
{
    metadata.clear();
    defs.clear();
    meta.clear();
    imports.clear();
    zp_imports.clear();

    if(!mc_token_metadata(sl, metadata, error))
        return false;
    FileContext c;
    c.name = input;
    c.tab = this;
    std::ifstream in(input);
    if(!in)
    {
        error = "cannot read '" + input + "'";
        return false;
    }
    c.in = &in;
    for(const auto &m : metadata)
    {
        std::string name = strip_tok(m.name);
        if(meta.count(name))
        {
            error = "duplicate canonical token '" + name + "'";
            return false;
        }
        meta[name] = &m;
    }
    if(!parse_dsl(c))
    {
        error = c.error;
        return false;
    }
    // Definitions for tokens outside the current target are allowed: the
    // same DSL is shared by all MC targets.  Only target tokens are emitted.
    for(const auto &m : metadata)
    {
        std::string name = strip_tok(m.name);
        auto d = defs.find(name);
        if(d == defs.end())
        {
            error = "token '" + name + "' is not defined";
            return false;
        }
        if(d->second.kind == mc_codegen_kind::ACTION ||
           d->second.kind == mc_codegen_kind::RUNTIME)
            imports.insert(d->second.target);
    }
    for(const auto &imp : zp_imports)
    {
        if(imports.count(imp))
        {
            error = "symbol imported as both zero-page and absolute: '" + imp +
                    "'";
            return false;
        }
    }
    return true;
}

const mc_codegen_definition *mc_codegen_table::find(
    const std::string &name) const
{
    auto it = defs.find(name);
    return it == defs.end() ? nullptr : &it->second;
}

int dump_mc_codegen(const std::string &input, const std::string &asm_out,
                    const std::string &header_out, const syntax::sm_list &sl)
{
    mc_codegen_table table;
    std::string error;
    if(!table.load(input, sl, error))
    {
        std::cerr << "mc-codegen: " << error << "\n";
        return 1;
    }

    int count = 0;
    for(const auto &m : table.metadata)
        count = std::max(count, m.id + 1);

    std::vector<const Definition *> by_id(count, nullptr);
    std::vector<std::string> names(count);
    for(const auto &m : table.metadata)
    {
        if(m.id < 0 || m.id >= count)
        {
            std::cerr << "mc-codegen: token ID out of range: " << m.name << "\n";
            return 1;
        }
        std::string name = strip_tok(m.name);
        names[m.id] = name;
        by_id[m.id] = &table.defs[name];
    }

    for(int i = 1; i < REPL_COUNT; i++)
        table.imports.insert(repl_label(i));

    std::ofstream asm_file(asm_out);
    if(!asm_file)
    {
        std::cerr << "mc-codegen: cannot write '" << asm_out << "'\n";
        return 1;
    }

    asm_file << "; Generated by mc-codegen.  Do not edit.\n"
             << "; Token table is sorted by canonical MC token value.\n";
    for(const auto &imp : table.imports)
        asm_file << ".import " << imp << "\n";
    for(const auto &imp : table.zp_imports)
        asm_file << ".importzp " << imp << "\n";
    std::vector<std::string> low, high;
    for (int i = 0; i < count; i++) {
      std::string t = by_id[i] ? target_for(names[i], *by_id[i]) : "0";
      low.push_back(t == "0" ? "0" : "<" + t);
      if(by_id[i] && by_id[i]->kind == DefKind::RUNTIME)
        high.push_back(">(" + t + ") | $80");
      else
        high.push_back(t == "0" ? "0" : ">" + t);
    }
    asm_file << "\n.segment \"MCTABL\"\n.export mc_tok_tab_l\nmc_tok_tab_l:\n";
    emit_byte_list(asm_file, low);
    asm_file << "\n.segment \"MCTABH\"\n.export mc_tok_tab_h\nmc_tok_tab_h:\n";
    emit_byte_list(asm_file, high);

    asm_file << "\n.segment \"MCTPL\"\n";

    // mc_tpl_SADDR is exactly the last literal run of mc_tpl_VAR_SADDR, which
    // starts at byte six (two one-byte literal runs plus their length bytes
    // and two replacements).  Emit an alias when the parsed templates still
    // have that shape; otherwise fall back to a normal body.
    const Definition *var_saddr = table.find("VAR_SADDR");
    const Definition *saddr = table.find("SADDR");
    bool saddr_tail =
        var_saddr && saddr && var_saddr->kind == DefKind::TEMPLATE &&
        saddr->kind == DefKind::TEMPLATE && var_saddr->items.size() == 4 + saddr->items.size() &&
        var_saddr->items[0].kind == ItemKind::LIT &&
        var_saddr->items[1].kind == ItemKind::REPL &&
        var_saddr->items[2].kind == ItemKind::LIT &&
        var_saddr->items[3].kind == ItemKind::REPL;
    for(size_t j = 0; saddr_tail && j < saddr->items.size(); j++)
    {
        const auto &a = var_saddr->items[4 + j];
        const auto &b = saddr->items[j];
        saddr_tail = a.kind == b.kind && a.value == b.value &&
                     a.symbol == b.symbol && a.repl == b.repl &&
                     a.arg == b.arg;
    }
    int saddr_offset = 6;
    if(saddr_tail)
    {
        saddr_offset = 0;
        for(size_t j = 0; j < 4; j++)
        {
            const auto &it = var_saddr->items[j];
            if(it.kind == ItemKind::REPL)
                saddr_offset += 1;
            else
            {
                bool special = false;
                for(int lit : mc_lit_bytes)
                    if(it.value == lit)
                        special = true;
                saddr_offset += special ? 1 : 2;
            }
        }
    }

    std::vector<std::pair<std::string, std::vector<Item>>> tail_templates;
    for (int i = 0; i < count; i++) {
        if(!by_id[i] || by_id[i]->kind != DefKind::TEMPLATE)
            continue;
        if(saddr_tail && names[i] == "SADDR")
            continue;
        auto run = final_literal_run(by_id[i]->items);
        if(run.size() >= 2)
            tail_templates.push_back(
                std::make_pair(names[i], std::move(run)));
    }
    std::map<std::string, TailUse> tail_uses;
    std::vector<std::vector<Item>> selected_tails =
        select_shared_tails(tail_templates, tail_uses);

    std::vector<std::pair<std::string, std::string>> template_aliases;
    std::map<std::string, size_t> template_sizes;
    for (int i = 0; i < count; i++) {
      if (!by_id[i])
        continue;
      if (by_id[i]->kind == DefKind::TEMPLATE)
      {
        if(saddr_tail && names[i] == "SADDR")
            asm_file << "mc_tpl_SADDR = mc_tpl_VAR_SADDR + "
                     << saddr_offset << "\n";
        else if(names[i] == "POKE" && table.find("BYTE_POKE_SADDR"))
            template_aliases.emplace_back("mc_tpl_POKE",
                                          "mc_tpl_BYTE_POKE_SADDR + 2");
        else if(names[i] == "JUMP" && table.find("CJUMP_BYTE_Z"))
            template_aliases.emplace_back("mc_tpl_JUMP",
                                          "mc_tpl_CJUMP_BYTE_Z + 2");
        else
        {
            int tail_slot = -1;
            size_t tail_prefix = 0;
            auto use = tail_uses.find(names[i]);
            if(use != tail_uses.end())
            {
                tail_slot = use->second.slot;
                tail_prefix = use->second.prefix;
            }
            if(tail_slot >= 0 && tail_prefix == 0 &&
               final_literal_run(by_id[i]->items).size() == by_id[i]->items.size())
            {
                template_aliases.emplace_back(
                    "mc_tpl_" + names[i],
                    "mc_tail_" + std::to_string(tail_slot));
            }
            else
                template_sizes[names[i]] = emit_template(
                    asm_file, names[i], by_id[i]->items, tail_slot, tail_prefix);
        }
      }
    }

    // The empty template is a single $40 terminator, which is exactly the
    // last byte of any template ending in a replacement.  Share one when
    // possible; the fallback keeps the definition if the DSL has no such
    // template.
    bool empty_shared = false;
    for (int i = 0; i < count && !empty_shared; i++)
    {
        if (!by_id[i] || by_id[i]->kind != DefKind::TEMPLATE)
            continue;
        auto size = template_sizes.find(names[i]);
        if (size == template_sizes.end() || by_id[i]->items.empty() ||
            by_id[i]->items.back().kind != ItemKind::REPL)
            continue;
        asm_file << "mc_tpl_empty = mc_tpl_" << names[i] << " + "
                 << (size->second - 1) << "\n";
        empty_shared = true;
    }
    if(!empty_shared)
        asm_file << "mc_tpl_empty:\n        .byte $40\n";

    std::vector<std::string> tail_off;
    for(size_t i = 0; i < selected_tails.size(); i++)
        tail_off.push_back("mc_tail_" + std::to_string(i) + " - mc_tail_0");
    asm_file << "\n.export mc_tail_off\nmc_tail_off:\n";
    emit_byte_list(asm_file, tail_off);
    asm_file << ".export mc_tail_0\nmc_tail_0:\n";
    std::vector<int> tail_ref(selected_tails.size(), -1);
    for(size_t i = 0; i < selected_tails.size(); i++)
    {
        size_t best_len = 0;
        for(size_t j = 0; j < selected_tails.size(); j++)
        {
            if(i == j || selected_tails[j].size() >= selected_tails[i].size())
                continue;
            if(selected_tails[j].size() > best_len &&
               static_run_has_suffix(selected_tails[i], selected_tails[j]))
            {
                best_len = selected_tails[j].size();
                tail_ref[i] = (int)j;
            }
        }
    }
    for(size_t i = 0; i < selected_tails.size(); i++)
    {
        if(i)
            asm_file << "mc_tail_" << i << ":\n";
        if(tail_ref[i] >= 0)
        {
            const auto &tail = selected_tails[i];
            const auto &ref = selected_tails[tail_ref[i]];
            std::vector<Item> prefix(tail.begin(), tail.end() - ref.size());
            if(!prefix.empty())
                emit_static_run(asm_file, prefix, false);
            asm_file << "        .byte $" << std::hex
                     << (0x80 | (11 << 3) | tail_ref[i]) << std::dec << "\n";
        }
        else
            emit_static_run(asm_file, selected_tails[i], true);
    }
    asm_file << "mc_tail_end:\n"
             << ".assert mc_tail_end - mc_tail_0 < 256, error, "
                "\"MC tail table crosses a page\"\n";
    for(const auto &alias : template_aliases)
        asm_file << alias.first << " = " << alias.second << "\n";

    asm_file << "\n.segment \"MCGEN\"\n.export mc_tpl_seq_tab\n"
             << "mc_tpl_seq_tab:\n        .byte ";
    for(size_t i = 0; i < sizeof(mc_lit_seq) / sizeof(mc_lit_seq[0]); i++)
        asm_file << (i ? ", " : "") << "$" << std::hex << mc_lit_seq[i][0]
                 << std::dec;
    asm_file << "\n        .byte ";
    for(size_t i = 0; i < sizeof(mc_lit_seq) / sizeof(mc_lit_seq[0]); i++)
        asm_file << (i ? ", " : "") << "$" << std::hex << mc_lit_seq[i][1]
                 << std::dec;
    asm_file << "\n.export mc_tpl_lit_tab\n"
             << "mc_tpl_lit_tab:\n        .byte ";
    for(size_t i = 0; i < sizeof(mc_lit_bytes) / sizeof(mc_lit_bytes[0]); i++)
        asm_file << (i ? ", $" : "$") << std::hex << mc_lit_bytes[i]
                 << std::dec;
    asm_file << "\n.export mc_repl_tab_l\n"
             << "mc_repl_tab_l:\n";
    low.clear();
    high.clear();
    for(int i = 1; i < REPL_COUNT; i++)
    {
        low.push_back(std::string("<") + repl_label(i));
        high.push_back(std::string(">") + repl_label(i));
    }
    emit_byte_list(asm_file, low);
    asm_file << "\n.export mc_repl_tab_h\nmc_repl_tab_h:\n";
    emit_byte_list(asm_file, high);

    std::ofstream hdr_file(header_out);
    if(!hdr_file)
    {
        std::cerr << "mc-codegen: cannot write '" << header_out << "'\n";
        return 1;
    }
    hdr_file << "// Generated by mc-codegen.  Do not edit.\n"
             << "#pragma once\n\n"
             << "constexpr int MC_CODEGEN_TOKEN_COUNT = " << count << ";\n\n"
             << "enum mc_codegen_kind {\n"
             << "    MC_CG_UNUSED, MC_CG_EMPTY, MC_CG_TEMPLATE,\n"
             << "    MC_CG_ACTION, MC_CG_RUNTIME\n"
             << "};\n\n"
             << "struct mc_codegen_token {\n"
             << "    int id;\n    const char *name;\n"
             << "    mc_codegen_kind kind;\n    const char *target;\n"
             << "};\n\n"
             << "static const mc_codegen_token mc_codegen_tokens[] = {\n";
    for(int i = 0; i < count; i++)
    {
        const Definition *d = by_id[i];
        std::string name = names[i].empty() ? "" : names[i];
        std::string target = d ? target_for(name, *d) : "";
        hdr_file << "    {" << i << ", " << c_string(name) << ", "
                 << (d ? kind_enum(d->kind) : "MC_CG_UNUSED") << ", "
                 << (target.empty() || target == "0" ? "nullptr"
                                                     : c_string(target))
                 << "},\n";
    }
    hdr_file << "};\n\n"
             << "enum mc_codegen_repl {\n";
    for(int i = 1; i < REPL_COUNT; i++)
        hdr_file << "    " << repl_enum(i) << " = " << i << ",\n";
    hdr_file << "    MC_REPL_COUNT = " << REPL_COUNT << "\n"
             << "};\n";
    return 0;
}
