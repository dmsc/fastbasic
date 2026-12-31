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
#include "synt-sm-list.h"
#include <algorithm>
#include <fstream>
#include <iostream>
#include <map>
#include <tuple>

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
    {"BLIT", ""},
    {"BPUT", ""},
    {"BRANCH_NV0", "l"},
    {"BRANCH_NV1", "l"},
    {"BYTE", "b"},
    {"BYTE_PEEK", "b"},
    {"BYTE_POKE", "b"},
    {"BYTE_POKE_SADDR", "w"},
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
    {"DATA", "w"},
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
    {"SADDR_LOAD", ""},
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

const std::vector<std::string> &mc_internal_token_names()
{
    static const std::vector<std::string> names = {
        "TOK_ADD_CONST",     "TOK_ADD_VAR_DEC",   "TOK_ADD_VAR_DPEEK",
        "TOK_ADD_VAR_INC",   "TOK_ADD_VAR_PEEK",  "TOK_ADD_VAR_SADDR",
        "TOK_ADD_VAR_STORE", "TOK_BRANCH_NV0",    "TOK_BRANCH_NV1",
        "TOK_CJUMP_BYTE_NZ", "TOK_CJUMP_BYTE_Z",  "TOK_CJUMP_EQ_BYTE",
        "TOK_CJUMP_EQ_V",    "TOK_CJUMP_NE_BYTE", "TOK_CJUMP_NE_V",
        "TOK_CJUMP_NZ",      "TOK_CJUMP_Z",       "TOK_CMP_GT_V",
        "TOK_CMP_GT_W",      "TOK_CMP_LT_V",      "TOK_CMP_LT_W",
        "TOK_CNRET_Z",       "TOK_COMP_0_BYTE",   "TOK_CRET_Z",
        "TOK_FOR_VAR",       "TOK_SUB_VAR",       "TOK_SUB_VAR_STORE",
        "TOK_VAR_FOR_CMP_V", "TOK_VAR_FOR_CMP_W", "TOK_VAR_USED",
        "TOK_DATA",
        // Appended to keep existing internal token IDs stable.
        "TOK_BYTE_POKE_SADDR", "TOK_SADDR_LOAD",
    };
    return names;
}

bool mc_token_table(const syntax::sm_list &sl, std::vector<mc_token_entry> &out,
                    std::string &error)
{
    out.clear();
    const auto &parser = sl.tok.map();
    auto end = parser.find("TOK_END");
    if(end == parser.end() || end->second != 0)
    {
        error = "parser token TOK_END is not 0";
        return false;
    }
    if(sl.tok.next() >= 128)
    {
        error = "parser token count is " + std::to_string(sl.tok.next()) +
                ", must be < 128";
        return false;
    }
    for(const auto &t : parser)
    {
        if(!mc_operand_pattern(t.first))
        {
            error = "parser token " + t.first + " has no MC layout";
            return false;
        }
        out.push_back({t.first, t.second, true});
    }

    const auto &internal = mc_internal_token_names();
    if(128 + internal.size() >= 192)
    {
        error = "too many internal MC tokens";
        return false;
    }
    for(size_t i = 0; i < internal.size(); i++)
    {
        if(parser.find(internal[i]) != parser.end())
        {
            error = "internal MC token " + internal[i] +
                    " is present in the target syntax";
            return false;
        }
        if(!mc_operand_pattern(internal[i]))
        {
            error = "internal MC token " + internal[i] + " has no MC layout";
            return false;
        }
        out.push_back({internal[i], 128 + (int)i, false});
    }
    return true;
}

// Returns the number of IR bytes after a token, or a special marker for
// variable-size operands.  The walker uses 0xFF for CSTRING and 0xFE for
// TOK_DATA; ordinary tokens fit in a byte.
static int mc_operand_bytes(const char *ops)
{
    int n = 0;
    for(; *ops; ops++)
    {
        switch(*ops)
        {
        case 'b':
        case 'v':
            n += 1;
            break;
        case 'w':
        case 'l':
            n += 2;
            break;
        case 'f':
            n += 6;
            break;
        case 's':
            return 0xFF;
        default:
            return 0xFF;
        }
    }
    return n;
}

bool mc_token_layout(const std::string &name, mc_token_meta &m)
{
    const char *ops = mc_operand_pattern(name);
    if(!ops)
        return false;
    std::string base = name;
    if(base.rfind("TOK_", 0) == 0)
        base = base.substr(4);
    m.pattern = ops;
    m.size = mc_operand_bytes(ops);
    if(base == "DATA")
        m.size = 0xFE;
    m.label_off = 0xFF;
    m.var0 = m.var1 = m.var2 = 0xFF;
    int off = 0, vn = 0;
    for(const char *p = ops; *p; p++)
    {
        if(*p == 'l')
            m.label_off = off;
        else if(*p == 'v')
        {
            if(vn == 0)
                m.var0 = off;
            else if(vn == 1)
                m.var1 = off;
            else if(vn == 2)
                m.var2 = off;
            vn++;
        }
        if(*p == 'b' || *p == 'v')
            off += 1;
        else if(*p == 'w' || *p == 'l')
            off += 2;
        else if(*p == 'f')
            off += 6;
        else if(*p == 's')
            off = 0xFF; // variable-length; no static offset table
    }
    return true;
}

bool mc_token_metadata(const syntax::sm_list &sl,
                       std::vector<mc_token_meta> &out, std::string &error)
{
    std::vector<mc_token_entry> tokens;
    if(!mc_token_table(sl, tokens, error))
        return false;
    std::sort(tokens.begin(), tokens.end(),
              [](const mc_token_entry &a, const mc_token_entry &b) {
                  return a.id < b.id;
              });
    out.clear();
    for(const auto &t : tokens)
    {
        mc_token_meta m;
        m.name = t.name;
        m.id = t.id;
        m.parser = t.parser;
        if(!mc_token_layout(t.name, m))
        {
            error = "token " + t.name + " has no MC operand pattern";
            return false;
        }
        out.push_back(std::move(m));
    }
    return true;
}

int dump_mc_token_def(const std::string &outfile, const syntax::sm_list &sl)
{
    std::vector<mc_token_meta> tokens;
    std::string error;
    if(!mc_token_metadata(sl, tokens, error))
    {
        std::cerr << "mc-token-def: " << error << "\n";
        return 1;
    }
    std::ofstream out(outfile);
    if(!out)
    {
        std::cerr << "mc-token-def: cannot write '" << outfile << "'\n";
        return 1;
    }
    out << "# Generated canonical MC token list.  Do not edit.\n"
        << "# name id parser size label_off var0 var1 var2 pattern\n";
    for(const auto &t : tokens)
        out << t.name << " " << t.id << " " << (t.parser ? 1 : 0) << " "
            << t.size << " " << t.label_off << " " << t.var0 << " "
            << t.var1 << " " << t.var2 << " "
            << (t.pattern.empty() ? "-" : t.pattern) << "\n";
    out << "TOK_COUNT " << (tokens.empty() ? 0 : tokens.back().id + 1)
        << "\n";
    return 0;
}

int dump_mc_tokens(const std::string &outfile, const syntax::sm_list &sl)
{
    std::vector<mc_token_entry> tokens;
    std::string error;
    if(!mc_token_table(sl, tokens, error))
    {
        std::cerr << "mc-dump-tokens: " << error << "\n";
        return 1;
    }
    std::sort(tokens.begin(), tokens.end(),
              [](const mc_token_entry &a, const mc_token_entry &b) {
                  return a.id < b.id;
              });
    size_t parser_count = 0, internal_count = 0;
    for(const auto &t : tokens)
        if(t.parser)
            parser_count++;
        else
            internal_count++;

    std::ofstream out(outfile);
    if(!out)
    {
        std::cerr << "mc-dump-tokens: cannot write '" << outfile << "'\n";
        return 1;
    }
    out << "; MC token enum for the Atari compiler\n"
        << "; parser tokens: " << parser_count
        << ", internal tokens: " << internal_count
        << ", mc-base: 128, mc-end: " << (128 + internal_count) << "\n"
        << ".enum\n";
    for(const auto &t : tokens)
        if(t.parser)
            out << t.name << " = " << t.id << "\n";
    out << "TOK_MC_BASE = 128\n";
    for(const auto &t : tokens)
        if(!t.parser)
            out << t.name << " = " << t.id << "\n";
    out << "TOK_MC_END = " << (128 + internal_count) << "\n"
        << ".endenum\n";
    for(const auto &t : tokens)
        out << ".exportzp " << t.name << "\n";
    out << ".exportzp TOK_MC_BASE\n"
        << ".exportzp TOK_MC_END\n";

    // Operand-size table indexed by MC token ID.  CSTRING and DATA need
    // their length read from the IR, so they use explicit markers.
    int table_size = 128 + (int)internal_count;
    std::vector<int> sizes(table_size, 0);
    for(const auto &t : tokens)
    {
        const char *ops = mc_operand_pattern(t.name);
        int size = ops ? mc_operand_bytes(ops) : 0;
        if(t.name == "TOK_DATA")
            size = 0xFE;
        sizes[t.id] = size;
    }
    // Offset of the label operand within each token's operands, or $FF.
    // All MC token layouts have at most one label operand.
    std::vector<int> label_off(table_size, 0xFF);
    // Up to three varn operands per token.
    std::vector<int> varn_off0(table_size, 0xFF);
    std::vector<int> varn_off1(table_size, 0xFF);
    std::vector<int> varn_off2(table_size, 0xFF);
    for(const auto &t : tokens)
    {
        const char *ops = mc_operand_pattern(t.name);
        if(!ops)
            continue;
        int off = 0;
        int vn = 0;
        for(; *ops; ops++)
        {
            if(*ops == 'l')
                label_off[t.id] = off;
            else if(*ops == 'v')
            {
                if(vn == 0)
                    varn_off0[t.id] = off;
                else if(vn == 1)
                    varn_off1[t.id] = off;
                else if(vn == 2)
                    varn_off2[t.id] = off;
                vn++;
            }
            if(*ops == 'b' || *ops == 'v')
                off += 1;
            else if(*ops == 'w' || *ops == 'l')
                off += 2;
            else if(*ops == 'f')
                off += 6;
        }
    }

    // Token tables stay after CODE, outside the generated-code staging area.
    // Only a handful of distinct operand layouts exist, so the per-token data
    // is one class byte indexing small per-class tables.
    struct layout_t
    {
        int size, label, v0, v1, v2;
        bool operator<(const layout_t &o) const
        {
            return std::tie(size, label, v0, v1, v2) <
                   std::tie(o.size, o.label, o.v0, o.v1, o.v2);
        }
    };
    std::vector<layout_t> classes;
    std::vector<int> tok_class(table_size, 0);
    for(int i = 0; i < table_size; i++)
    {
        layout_t l{sizes[i], label_off[i], varn_off0[i], varn_off1[i],
                   varn_off2[i]};
        size_t c = 0;
        while(c < classes.size() && (classes[c] < l || l < classes[c]))
            c++;
        if(c == classes.size())
            classes.push_back(l);
        tok_class[i] = (int)c;
    }
    if(classes.size() > 16)
    {
        std::cerr << "mc-dump-tokens: too many operand layout classes\n";
        return 1;
    }
    auto emit_list = [&](const char *name, const std::vector<int> &v) {
        out << "\n" << name << ":\n";
        for(size_t i = 0; i < v.size(); i++)
        {
            if(i % 16 == 0)
                out << (i ? "\n" : "") << ".byte ";
            else
                out << ", ";
            out << v[i];
        }
        out << "\n.export " << name << "\n";
    };
    out << "\n.segment \"MCTOK\"";
    std::vector<int> packed_class;
    for(size_t i = 0; i < tok_class.size(); i += 2)
        packed_class.push_back(tok_class[i] |
                               (i + 1 < tok_class.size()
                                    ? tok_class[i + 1] << 4
                                    : 0));
    emit_list("mc_tok_class_packed", packed_class);
    std::vector<int> col;
    for(int f = 0; f < 5; f++)
    {
        static const char *names[5] = {"mc_lay_size", "mc_lay_label",
                                       "mc_lay_varn0", "mc_lay_varn1",
                                       "mc_lay_varn2"};
        col.clear();
        for(auto &c : classes)
            col.push_back(f == 0 ? (c.size >= 0xFE ? c.size : c.size + 1)
                          : f == 1 ? c.label
                          : f == 2 ? c.v0
                          : f == 3 ? c.v1
                          : c.v2);
        emit_list(names[f], col);
    }
    return 0;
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
