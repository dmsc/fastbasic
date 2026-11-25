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

// mc-tokens.cc: MC operand patterns per token
#include "mc-tokens.h"
#include "parser.h"
#include <map>

namespace
{
struct token_info
{
    const char *name;
    const char *ops;
};

// This table is the single source of truth for how many operands each token
// carries.  The MC emitter uses it to consume the IR entries that follow a
// token, and verify_mc_operands() uses it to check the whole stream.
//
// Keep this table in sync with the runtime routines and the parser actions.
// A token that is not listed here is an internal error in MC mode.
const token_info token_table[] = {
    {"0", ""},
    {"1", ""},
    {"ABS", ""},
    {"ADD", ""},
    {"ADD_CONST", "w"},
    {"ADD_VAR", "v"},
    {"ADD_VAR_STORE", "vv"},
    {"ADD_VAR_DEC", "v"},
    {"ADD_VAR_DPEEK", "v"},
    {"ADD_VAR_INC", "v"},
    {"ADD_VAR_PEEK", "v"},
    {"ADD_VAR_SADDR", "v"},
    {"BGET", ""},
    {"BIT_AND", ""},
    {"BIT_EXOR", ""},
    {"BIT_OR", ""},
    {"BPUT", ""},
    {"BRANCH_NV0", "l"},
    {"BRANCH_NV1", "l"},
    {"BYTE", "b"},
    {"BYTE_PEEK", "b"},
    {"BYTE_POKE", "b"},
    {"BYTE_PUT", "b"},
    {"CALL", "l"},
    {"CAT_STR", ""},
    {"CHR", ""},
    {"CJUMP", "l"},
    {"CJUMP_BYTE_NZ", "l"},
    {"CJUMP_BYTE_Z", "l"},
    {"CJUMP_EQ_BYTE", "wl"},
    {"CJUMP_EQ_V", "vl"},
    {"CJUMP_NE_BYTE", "wl"},
    {"CJUMP_NE_V", "vl"},
    {"CJUMP_NZ", "l"},
    {"CJUMP_Z", "l"},
    {"CLOSE", ""},
    {"CMP_GT_V", "v"},
    {"CMP_GT_W", "w"},
    {"CMP_LT_V", "v"},
    {"CMP_LT_W", "w"},
    {"CMP_STR", ""},
    {"CNJUMP", "l"},
    {"CNRET", ""},
    {"CNRET_Z", ""},
    {"COMP_0", ""},
    {"COMP_0_BYTE", ""},
    {"COPY_STR", ""},
    {"CRET", ""},
    {"CRET_Z", ""},
    {"CSTRING", "s"},
    {"DEC", ""},
    {"DECVAR", "v"},
    {"DIM", "v"},
    {"DIV", ""},
    {"DPEEK", ""},
    {"DPOKE", ""},
    {"DRAWTO", ""},
    {"END", ""},
    {"EQ", ""},
    {"EQ_BYTE", "b"},
    {"FLOAT", "f"},
    {"FOR", ""},
    {"FOR_EXIT", ""},
    {"FOR_NEXT", ""},
    {"FP_ABS", ""},
    {"FP_ADD", ""},
    {"FP_ATN", ""},
    {"FP_CMP", ""},
    {"FP_COS", ""},
    {"FP_DIV", ""},
    {"FP_EXP", ""},
    {"FP_EXP10", ""},
    {"FP_INT", ""},
    {"FP_IPOW", ""},
    {"FP_LOAD", ""},
    {"FP_LOG", ""},
    {"FP_LOG10", ""},
    {"FP_MUL", ""},
    {"FP_NEG", ""},
    {"FP_RND", ""},
    {"FP_SGN", ""},
    {"FP_SIN", ""},
    {"FP_SQRT", ""},
    {"FP_STORE", ""},
    {"FP_STR", ""},
    {"FP_SUB", ""},
    {"FP_TIME", ""},
    {"FOR_VAR", "v"},
    {"FP_VAL", ""},
    {"GET", ""},
    {"GETKEY", ""},
    {"GRAPHICS", ""},
    {"GT", ""},
    {"INC", ""},
    {"INCVAR", "v"},
    {"INPUT_STR", ""},
    {"INT_FP", ""},
    {"INT_STR", ""},
    {"IOCHN", ""},
    {"JUMP", "l"},
    {"L_AND", ""},
    {"L_NOT", ""},
    {"LOCATE", ""},
    {"L_OR", ""},
    {"LT", ""},
    {"MOD", ""},
    {"MOVE", ""},
    {"MSET", ""},
    {"MUL", ""},
    {"MUL6", ""},
    {"NEG", ""},
    {"NEQ", ""},
    {"NMOVE", ""},
    {"NUM", "w"},
    {"NUM_POKE", "w"},
    {"PAUSE", ""},
    {"PEEK", ""},
    {"PLOT", ""},
    {"PMGRAPHICS", ""},
    {"POKE", ""},
    {"POP", ""},
    {"POP_SADDR", ""},
    {"POSITION", ""},
    {"PRINT_RTAB", ""},
    {"PRINT_STR", ""},
    {"PRINT_TAB", ""},
    {"PUSH", ""},
    {"PUSH_0", ""},
    {"PUSH_1", ""},
    {"PUSH_BYTE", "b"},
    {"PUSH_NUM", "w"},
    {"PUSH_SADDR", ""},
    {"PUSH_VAR_LOAD", "v"},
    {"PUT", ""},
    {"RAND", ""},
    {"RET", ""},
    {"SADDR", ""},
    {"SGN", ""},
    {"SHL8", ""},
    {"STR_IDX", ""},
    {"SUB", ""},
    {"SUB_VAR", "v"},
    {"SUB_VAR_STORE", "vv"},
    {"TIME", ""},
    {"USHL", ""},
    {"USR_ADDR", ""},
    {"USR_CALL", ""},
    {"USR_PARAM", ""},
    {"VAL", ""},
    {"VAR_ADDR", "v"},
    {"VAR_FOR_CMP_V", "vvvl"},
    {"VAR_FOR_CMP_W", "vvwl"},
    {"VAR_LOAD", "v"},
    {"VAR_SADDR", "v"},
    {"VAR_STORE", "v"},
    {"VAR_STORE_0", "v"},
    {"VAR_USED", "v"},
    {"XIO", ""},
};
} // namespace

std::vector<std::string> mc_token_names()
{
    std::vector<std::string> ret;
    ret.reserve(sizeof(token_table) / sizeof(token_table[0]));
    for(const auto &t : token_table)
        ret.push_back(std::string("TOK_") + t.name);
    return ret;
}

const char *mc_operand_pattern(const std::string &tok)
{
    static const std::map<std::string, const char *> map = [] {
        std::map<std::string, const char *> m;
        for(const auto &t : token_table)
            m[t.name] = t.ops;
        return m;
    }();
    std::string name = tok;
    if(name.compare(0, 4, "TOK_") == 0)
        name = name.substr(4);
    auto it = map.find(name);
    return it == map.end() ? nullptr : it->second;
}

namespace
{
const char *kind_name(char kind)
{
    switch(kind)
    {
    case 'w':
        return "word";
    case 'b':
        return "byte";
    case 'v':
        return "variable";
    case 's':
        return "string";
    case 'f':
        return "float";
    case 'l':
        return "label";
    default:
        return "?";
    }
}

bool is_kind(const codew &c, char kind)
{
    switch(kind)
    {
    case 'w':
        return c.is_word() || c.is_sword();
    case 'b':
        return c.is_byte() || c.is_sbyte();
    case 'v':
        return c.is_varn();
    case 's':
        return c.is_string();
    case 'f':
        return c.is_fp();
    case 'l':
        return c.is_sword();
    default:
        return false;
    }
}

const char *codew_kind(const codew &c)
{
    if(c.is_word())
        return "word";
    if(c.is_sword())
        return "word symbol";
    if(c.is_byte())
        return "byte";
    if(c.is_sbyte())
        return "byte symbol";
    if(c.is_varn())
        return "variable";
    if(c.is_string())
        return "string";
    if(c.is_fp())
        return "float";
    if(c.is_label())
        return "label";
    if(c.is_tok())
        return "token";
    return "?";
}
} // namespace

std::string verify_mc_operands(std::vector<codew> &code, parse &s)
{
    enum class mode
    {
        code,
        data
    };
    mode current = mode::code;
    const std::string prefix = parse::label_prefix;
    const size_t prefix_len = prefix.size();

    size_t i = 0;
    while(i < code.size())
    {
        auto &c = code[i];
        if(c.is_label())
        {
            auto name = c.get_str();
            if(name.compare(0, prefix_len, prefix) == 0)
            {
                auto it = s.labels.find(name.substr(prefix_len));
                if(it != s.labels.end())
                    current = it->second.is_proc() ? mode::code : mode::data;
            }
            i++;
            continue;
        }
        if(current == mode::data)
        {
            i++;
            continue;
        }
        if(!c.is_tok())
            return "line " + std::to_string(c.linenum()) +
                   ": operand '" + codew_kind(c) +
                   "' is not preceded by a token";
        auto tok = c.get_tok();
        auto pattern = mc_operand_pattern(tok);
        if(!pattern)
            return "line " + std::to_string(c.linenum()) + ": token " + tok +
                   " is not in the MC operand table";
        i++;
        for(const char *p = pattern; *p; p++)
        {
            if(i >= code.size())
                return "line " + std::to_string(c.linenum()) + ": token " +
                       tok + " is truncated, expected " + kind_name(*p);
            auto &op = code[i];
            if(!is_kind(op, *p))
                return "line " + std::to_string(c.linenum()) + ": token " +
                       tok + " expects " + kind_name(*p) + ", got " +
                       codew_kind(op);
            i++;
        }
    }
    return std::string();
}
