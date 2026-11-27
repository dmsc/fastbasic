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

// mcode.cc: emit MC assembly
#include "mcode.h"
#include "compile.h"
#include "mc-codegen.h"
#include "mc-tokens.h"
#include "parser.h"
#include "vartype.h"
#include <cstdio>
#include <map>
#include <ostream>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace
{
struct mc_template
{
    const char *name;    // token name without TOK_
    const char *text;    // assembly lines, %1 is the first operand
    const char *imports; // absolute imports, space separated
    const char *imports_zp;
};

// Inline integer-stack push: pushes AX and leaves A = X, Y = new sptr.
#define MC_PUSH_SEQ \
    "dey\n\tsta\tstack_l,y\n\ttxa\n\tsta\tstack_h,y\n\tsty\tsptr"

// Minimal template set for Stage 3.  Tokens without an entry use jsr EXE_x
// (no operands) or the MC_CALL shim (with operands).
const mc_template templates[] = {
    {"END", "jmp\tEXE_END", "EXE_END", ""},
    {"NUM", "lda\t#<%1\n\tldx\t#>%1", "", ""},
    {"BYTE", "lda\t#%1\n\tldx\t#0", "", ""},
    {"0", "lda\t#0\n\ttax", "", ""},
    {"1", "lda\t#1\n\tldx\t#0", "", ""},
    {"PUSH", MC_PUSH_SEQ, "stack_l stack_h", "sptr"},
    {"PUSH_0", MC_PUSH_SEQ "\n\tlda\t#0\n\ttax", "stack_l stack_h", "sptr"},
    {"PUSH_1", MC_PUSH_SEQ "\n\tlda\t#1\n\tldx\t#0", "stack_l stack_h",
     "sptr"},
    {"PUSH_NUM", MC_PUSH_SEQ "\n\tlda\t#<%1\n\tldx\t#>%1",
     "stack_l stack_h", "sptr"},
    {"PUSH_BYTE", MC_PUSH_SEQ "\n\tlda\t#%1\n\tldx\t#0", "stack_l stack_h",
     "sptr"},
    {"JUMP", "jmp\t%1", "", ""},
    {"CALL", "jsr\t%1", "", ""},
    {"RET", "rts", "", ""},
    {"CJUMP", "lsr\n\tbcs\t:+\n\tjmp\t%1\n:", "", ""},
    {"CNJUMP", "lsr\n\tbcc\t:+\n\tjmp\t%1\n:", "", ""},
    // COMP_0 + CJUMP/CNJUMP fused: branch on AX == 0 / != 0.
    {"CJUMP_Z",
     "cmp\t#0\n\tbne\t:+\n\ttxa\n\tbne\t:+\n\tjmp\t%1\n:", "", ""},
    {"CJUMP_NZ",
     "cmp\t#0\n\tbne\t:+\n\ttxa\n\tbeq\t:++\n:\n\tjmp\t%1\n:", "", ""},
    {"CJUMP_BYTE_Z", "cmp\t#0\n\tbne\t:+\n\tjmp\t%1\n:", "", ""},
    {"CJUMP_BYTE_NZ", "cmp\t#0\n\tbeq\t:+\n\tjmp\t%1\n:", "", ""},
    // EQ against a byte constant followed by a branch.
    {"CJUMP_EQ_BYTE",
     "cmp\t#<%1\n\tbne\t@mc_eqj_%c\n\tcpx\t#0\n\tbeq\t@mc_eqd_%c\n"
     "@mc_eqj_%c:\n\tjmp\t%2\n@mc_eqd_%c:",
     "", ""},
    {"CJUMP_NE_BYTE",
     "cmp\t#<%1\n\tbne\t@mc_eqd_%c\n\tcpx\t#0\n\tbne\t@mc_eqd_%c\n"
     "\tjmp\t%2\n@mc_eqd_%c:",
     "", ""},
    // Equality against a variable followed by a branch.
    {"CJUMP_EQ_V",
     "cmp\t%1\n\tbne\t@mc_eqv_j_%c\n\ttxa\n\tcmp\t%1+1\n"
     "\tbeq\t@mc_eqv_d_%c\n@mc_eqv_j_%c:\n\tjmp\t%2\n@mc_eqv_d_%c:",
     "", ""},
    {"CJUMP_NE_V",
     "cmp\t%1\n\tbne\t@mc_nev_d_%c\n\ttxa\n\tcmp\t%1+1\n"
     "\tbne\t@mc_nev_d_%c\n\tjmp\t%2\n@mc_nev_d_%c:",
     "", ""},
    // Branch on the N xor V flags.  Only the target uses a long jump.
    {"BRANCH_NV0",
     "bvc\t@mc_bnv0_noov_%c\n\tbpl\t@mc_bnv0_done_%c\n"
     "@mc_bnv0_jump_%c:\n\tjmp\t%1\n@mc_bnv0_noov_%c:\n"
     "\tbpl\t@mc_bnv0_jump_%c\n@mc_bnv0_done_%c:",
     "", ""},
    {"BRANCH_NV1",
     "bvc\t@mc_bnv1_noov_%c\n\tbmi\t@mc_bnv1_done_%c\n"
     "@mc_bnv1_jump_%c:\n\tjmp\t%1\n@mc_bnv1_noov_%c:\n"
     "\tbmi\t@mc_bnv1_jump_%c\n@mc_bnv1_done_%c:",
     "", ""},
    {"CRET", "lsr\n\tbcs\t:+\n\trts\n:", "", ""},
    {"CNRET", "lsr\n\tbcc\t:+\n\trts\n:", "", ""},
    // COMP_0 + CRET/CNRET: return 0 if AX == 0 / != 0.
    {"CRET_Z",
     "cmp\t#0\n\tbne\t:+\n\ttxa\n\tbne\t:+\n\trts\n:"
     "\n\tlda\t#0\n\tldx\t#0",
     "", ""},
    {"CNRET_Z",
     "cmp\t#0\n\tbne\t@mc_cret_%c\n\ttxa\n\tbeq\t:+\n@mc_cret_%c:"
     "\n\tlda\t#0\n\tldx\t#0\n\trts\n:",
     "", ""},
    {"PUSH_SADDR", "lda\tsaddr\n\tpha\n\tlda\tsaddr+1\n\tpha", "", "saddr"},
    {"POP_SADDR",
     "sta\ttmp1\n\tpla\n\tsta\tsaddr+1\n\tpla\n\tsta\tsaddr\n\tlda\ttmp1", "",
     "saddr, tmp1"},
    {"USR_PARAM", "pha\n\ttxa\n\tpha", "", ""},
    // Variable access (standalone XEX; Stage 7 must revisit this).
    {"VAR_LOAD", "lda\t%1\n\tldx\t%1+1", "", ""},
    {"VAR_STORE", "sta\t%1\n\tstx\t%1+1", "", ""},
    {"VAR_STORE_0", "lda\t#0\n\ttax\n\tsta\t%1\n\tstx\t%1+1", "", ""},
    // No-code marker: the stored value is still live in AX.
    {"VAR_USED", "", "", ""},
    // No-code marker: this is a FOR over a direct variable.
    {"FOR_VAR", "", "", ""},
    {"VAR_ADDR", "lda\t#<%1\n\tldx\t#>%1", "", ""},
    {"VAR_SADDR",
     "lda\t#<%1\n\tldx\t#>%1\n\tsta\tsaddr\n\tstx\tsaddr+1", "", "saddr"},
    {"ADD_VAR", "clc\n\tadc\t%1\n\tpha\n\ttxa\n\tadc\t%1+1\n\ttax\n\tpla", "",
     ""},
    {"SUB_VAR",
     "sec\n\tsbc\t%1\n\tsta\ttmp1\n\ttxa\n\tsbc\t%1+1\n\ttax\n\tlda\ttmp1", "",
     "tmp1"},
    {"ADD_VAR_STORE",
     "clc\n\tadc\t%1\n\tsta\t%2\n\ttxa\n\tadc\t%1+1\n\tsta\t%2+1", "", ""},
    {"SUB_VAR_STORE",
     "sec\n\tsbc\t%1\n\tsta\t%2\n\ttxa\n\tsbc\t%1+1\n\tsta\t%2+1", "", ""},
    {"ADD_CONST",
     "clc\n\tadc\t#<%1\n\tpha\n\ttxa\n\tadc\t#>%1\n\ttax\n\tpla", "", ""},
    // ADD_VAR followed by a consumer that stores AX to tmp1/saddr.  The low
    // byte is stored as soon as it is computed, instead of preserving it
    // with pha/pla.  X is dead at each of these consumers.
    {"ADD_VAR_PEEK",
     "clc\n\tadc\t%1\n\tsta\ttmp1\n\ttxa\n\tadc\t%1+1\n\tsta\ttmp1+1\n"
     "\tldx\t#0\n\tlda\t(tmp1,x)",
     "", "tmp1"},
    {"ADD_VAR_DPEEK",
     "clc\n\tadc\t%1\n\tsta\ttmp1\n\ttxa\n\tadc\t%1+1\n\tsta\ttmp1+1\n"
     "\tldy\t#1\n\tlda\t(tmp1),y\n\ttax\n\tdey\n\tlda\t(tmp1),y\n\tldy\tsptr",
     "", "tmp1, sptr"},
    {"ADD_VAR_INC",
     "clc\n\tadc\t%1\n\tsta\ttmp1\n\ttxa\n\tadc\t%1+1\n\tsta\ttmp1+1\n"
     "\tldy\t#0\n\tlda\t(tmp1),y\n\tclc\n\tadc\t#1\n\tsta\t(tmp1),y\n"
     "\tbcc\t:+\n\tiny\n\tlda\t(tmp1),y\n\tadc\t#0\n\tsta\t(tmp1),y\n:\n"
     "\tldy\tsptr",
     "", "tmp1, sptr"},
    {"ADD_VAR_DEC",
     "clc\n\tadc\t%1\n\tsta\ttmp1\n\ttxa\n\tadc\t%1+1\n\tsta\ttmp1+1\n"
     "\tldy\t#0\n\tlda\t(tmp1),y\n\tclc\n\tadc\t#$FF\n\tsta\t(tmp1),y\n"
     "\tbcs\t:+\n\tiny\n\tlda\t(tmp1),y\n\tadc\t#$FF\n\tsta\t(tmp1),y\n:\n"
     "\tldy\tsptr",
     "", "tmp1, sptr"},
    {"ADD_VAR_SADDR",
     "clc\n\tadc\t%1\n\tsta\tsaddr\n\ttxa\n\tadc\t%1+1\n\tsta\tsaddr+1\n"
     "\ttax\n\tlda\tsaddr",
     "", "saddr"},
    {"PUSH_VAR_LOAD", MC_PUSH_SEQ "\n\tlda\t%1\n\tldx\t%1+1",
     "stack_l stack_h", "sptr"},
    {"DIM",
     "jsr\talloc_array\n\tlda\tmove_dest\n\tldx\tmove_dest+1\n\tsta\t%1\n\tstx\t%1+1\n\tldy\tsptr",
     "alloc_array", "move_dest, sptr"},
    {"INCVAR", "inc\t%1\n\tbne\t:+\n\tinc\t%1+1\n:", "", ""},
    {"DECVAR", "lda\t%1\n\tbne\t:+\n\tdec\t%1+1\n:\n\tdec\t%1", "", ""},
    {"INC",
     "sta\ttmp1\n\tstx\ttmp1+1\n\tldy\t#0\n\tlda\t(tmp1),y\n\tclc\n\tadc\t#1\n\tsta\t(tmp1),y\n\tbcc\t:+\n\tiny\n\tlda\t(tmp1),y\n\tadc\t#0\n\tsta\t(tmp1),y\n:\n\tldy\tsptr",
     "", "tmp1, sptr"},
    {"DEC",
     "sta\ttmp1\n\tstx\ttmp1+1\n\tldy\t#0\n\tlda\t(tmp1),y\n\tclc\n\tadc\t#$FF\n\tsta\t(tmp1),y\n\tbcs\t:+\n\tiny\n\tlda\t(tmp1),y\n\tadc\t#$FF\n\tsta\t(tmp1),y\n:\n\tldy\tsptr",
     "", "tmp1, sptr"},
    // Constants and pokes.
    {"BYTE_PEEK", "ldy\t#%1\n\tlda\t0,y\n\tldx\t#0\n\tldy\tsptr", "", "sptr"},
    {"BYTE_PUT", "lda\t#%1\n\tjsr\tputc\n\tldy\tsptr", "putc", "sptr"},
    {"BYTE_POKE", "sta\t%1", "", ""},
    {"NUM_POKE", "sta\t%1", "", ""},
    // Hot operand-less statements: inline the short routines.
    {"SADDR", "sta\tsaddr\n\tstx\tsaddr+1", "", "saddr"},
    {"POP", "lda\tstack_l,y\n\tldx\tstack_h,y\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    {"PEEK", "sta\ttmp1\n\tstx\ttmp1+1\n\tldx\t#0\n\tlda\t(tmp1,x)", "", "tmp1"},
    {"POKE", "ldx\t#0\n\tsta\t(saddr,x)", "", "saddr"},
    {"DPEEK",
     "sta\ttmp1\n\tstx\ttmp1+1\n\tldy\t#1\n\tlda\t(tmp1),y\n\ttax\n\tdey\n\tlda\t(tmp1),y\n\tldy\tsptr",
     "", "tmp1, sptr"},
    {"DPOKE",
     "ldy\t#0\n\tsta\t(saddr),y\n\tiny\n\ttxa\n\tsta\t(saddr),y\n\tldy\tsptr",
     "", "saddr, sptr"},
    {"FOR_EXIT", "inc\tsptr\n\tinc\tsptr\n\tinc\tsptr\n\tldy\tsptr", "", "sptr"},
    {"L_NOT", "eor\t#1", "", ""},
    {"COMP_0",
     "cmp\t#0\n\tbne\t:+\n\ttxa\n\tbeq\t:++\n:\n\tlda\t#1\n\tldx\t#0\n:",
     "", ""},
    {"COMP_0_BYTE", "cmp\t#1\n\tlda\t#0\n\tadc\t#0", "", ""},
    // Simple arithmetic and bitwise tokens.
    {"USHL", "asl\n\tsta\ttmp1\n\ttxa\n\trol\n\ttax\n\tlda\ttmp1", "", "tmp1"},
    {"SHL8", "tax\n\tlda\t#0", "", ""},
    {"NEG",
     "clc\n\teor\t#$FF\n\tadc\t#1\n\tpha\n\ttxa\n\teor\t#$FF\n\tadc\t#0\n\ttax\n\tpla",
     "", ""},
    {"ADD",
     "clc\n\tadc\tstack_l,y\n\tpha\n\ttxa\n\tadc\tstack_h,y\n\ttax\n\tpla\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    {"SUB",
     "sec\n\teor\t#$FF\n\tadc\tstack_l,y\n\tpha\n\ttxa\n\teor\t#$FF\n\tadc\tstack_h,y\n\ttax\n\tpla\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    {"BIT_AND",
     "and\tstack_l,y\n\tpha\n\ttxa\n\tand\tstack_h,y\n\ttax\n\tpla\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    {"BIT_OR",
     "ora\tstack_l,y\n\tpha\n\ttxa\n\tora\tstack_h,y\n\ttax\n\tpla\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    {"BIT_EXOR",
     "eor\tstack_l,y\n\tpha\n\ttxa\n\teor\tstack_h,y\n\ttax\n\tpla\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    {"L_AND", "and\tstack_l,y\n\tiny\n\tsty\tsptr", "stack_l", "sptr"},
    {"L_OR", "ora\tstack_l,y\n\tiny\n\tsty\tsptr", "stack_l", "sptr"},
    // Comparisons (exact copies of the runtime flag logic, no JSR/RTS).
    {"EQ",
     "cmp\tstack_l,y\n\tbne\t@mc_false_%c\n\ttxa\n\teor\tstack_h,y\n\tbne\t@mc_false_%c\n\tlda\t#1\n\tbne\t@mc_done_%c\n@mc_false_%c:\n\tlda\t#0\n@mc_done_%c:\n\tldx\t#0\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    {"NEQ",
     "cmp\tstack_l,y\n\tbne\t@mc_true_%c\n\ttxa\n\teor\tstack_h,y\n\tbeq\t@mc_done_%c\n@mc_true_%c:\n\tlda\t#1\n@mc_done_%c:\n\tldx\t#0\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    // Signed comparison against a constant, leaving only N/V for a
    // following BRANCH_NV*.  AX holds the left operand.
    {"CMP_GT_W",
     "sta\ttmp1\n\tstx\ttmp1+1\n\tlda\t#<%1\n\tldx\t#>%1\n"
     "\tcmp\ttmp1\n\ttxa\n\tsbc\ttmp1+1",
     "", "tmp1"},
    {"CMP_LT_W",
     "sta\ttmp1\n\tstx\ttmp1+1\n\tlda\t#<%1\n\tldx\t#>%1\n"
     "\tclc\n\tsbc\ttmp1\n\ttxa\n\tsbc\ttmp1+1",
     "", "tmp1"},
    {"CMP_GT_V",
     "sta\ttmp1\n\tstx\ttmp1+1\n\tlda\t%1\n\tldx\t%1+1\n"
     "\tcmp\ttmp1\n\ttxa\n\tsbc\ttmp1+1",
     "", "tmp1"},
    {"CMP_LT_V",
     "sta\ttmp1\n\tstx\ttmp1+1\n\tlda\t%1\n\tldx\t%1+1\n"
     "\tclc\n\tsbc\ttmp1\n\ttxa\n\tsbc\ttmp1+1",
     "", "tmp1"},
    {"LT",
     "clc\n\tsbc\tstack_l,y\n\ttxa\n\tsbc\tstack_h,y\n\tbvc\t@mc_noov_%c\n\tbmi\t@mc_set1_%c\n\tbpl\t@mc_set0_%c\n@mc_noov_%c:\n\tbmi\t@mc_set0_%c\n@mc_set1_%c:\n\tlda\t#1\n\tldx\t#0\n\tbeq\t@mc_done_%c\n@mc_set0_%c:\n\tlda\t#0\n\ttax\n@mc_done_%c:\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
    {"GT",
     "cmp\tstack_l,y\n\ttxa\n\tsbc\tstack_h,y\n\tbvc\t@mc_noov_%c\n\tbmi\t@mc_set0_%c\n\tbpl\t@mc_set1_%c\n@mc_noov_%c:\n\tbmi\t@mc_set1_%c\n@mc_set0_%c:\n\tlda\t#0\n\ttax\n\tbeq\t@mc_done_%c\n@mc_set1_%c:\n\tlda\t#1\n\tldx\t#0\n@mc_done_%c:\n\tiny\n\tsty\tsptr",
     "stack_l stack_h", "sptr"},
};

const mc_template *find_template(const std::string &name)
{
    for(const auto &t : templates)
        if(name == t.name)
            return &t;
    return nullptr;
}

bool is_forbidden(const std::string &name)
{
    return name == "USR_ADDR" || name == "USR_CALL" || name == "USR_PARAM" ||
           name == "PUSH_SADDR" || name == "POP_SADDR";
}

std::string strip_tok(const std::string &tok)
{
    if(tok.compare(0, 4, "TOK_") == 0)
        return tok.substr(4);
    return tok;
}

void add_imports(std::set<std::string> &set, const char *list)
{
    std::string s = list ? list : "";
    // Treat commas as separators too, so table entries stay readable.
    for(auto &ch : s)
        if(ch == ',')
            ch = ' ';
    size_t pos = 0;
    while(pos < s.size())
    {
        auto end = s.find(' ', pos);
        auto item = s.substr(pos, end == std::string::npos ? end : end - pos);
        if(!item.empty())
            set.insert(item);
        if(end == std::string::npos)
            break;
        pos = end + 1;
    }
}

// Text used for %1 in a template.  Only operand kinds used by templates are
// accepted here; strings are handled separately.
std::string template_operand(codew &c, char kind)
{
    switch(kind)
    {
    case 'w':
        if(c.is_word())
            return std::to_string(c.get_val() & 0xFFFF);
        if(c.is_sword())
            return c.get_str();
        break;
    case 'b':
        if(c.is_byte())
            return std::to_string(c.get_val() & 0xFF);
        if(c.is_sbyte())
            return c.get_str();
        break;
    case 'l':
        if(c.is_sword())
            return c.get_str();
        break;
    case 'v':
        if(c.is_varn())
            return "fb_var_" + c.get_varn_name();
        break;
    default:
        break;
    }
    throw std::runtime_error("internal error: invalid MC template operand");
}

std::string subst(const std::string &text,
                  const std::vector<std::string> &ops, int uid)
{
    std::string ret;
    for(size_t i = 0; i < text.size(); i++)
    {
        if(text[i] == '%' && i + 1 < text.size())
        {
            char kind = text[i + 1];
            if(kind >= '1' && kind <= '9')
            {
                size_t op = kind - '1';
                if(op < ops.size())
                {
                    ret += ops[op];
                    i++;
                    continue;
                }
            }
            if(kind == 'c')
            {
                ret += std::to_string(uid);
                i++;
                continue;
            }
        }
        ret += text[i];
    }
    return ret;
}

// Emits a label and switches segments exactly like the bytecode path.
// Returns true when the label starts a DATA block.
bool emit_label(std::ostringstream &out, const std::string &segname,
                const std::string &full_name, parse &s)
{
    bool data = false;
    auto pfx = std::string(parse::label_prefix);
    if(full_name.compare(0, pfx.size(), pfx) == 0)
    {
        auto it = s.labels.find(full_name.substr(pfx.size()));
        if(it != s.labels.end())
        {
            auto seg = it->second.get_segment();
            if(seg.size())
            {
                out << "\t.segment \"" << seg << "\"\n";
                data = !it->second.is_proc();
            }
            else if(it->second.is_proc())
                out << "\t.segment \"" << segname << "\"\n";
            else
            {
                out << "\t.segment \"DATA\"\n";
                data = true;
            }
            out << "\t.export\t" << full_name << "\n";
        }
    }
    out << full_name << ":\n";
    return data;
}

std::string symbol_base(const std::string &s)
{
    size_t pos = s.find_first_of("+-", 1);
    return pos == std::string::npos ? s : s.substr(0, pos);
}

std::string hex_byte(int v)
{
    char buf[8];
    std::snprintf(buf, sizeof(buf), "$%02X", v & 0xFF);
    return buf;
}

std::string byte_expr(codew &c, int line)
{
    if(c.is_byte())
        return hex_byte(c.get_val());
    if(c.is_sbyte())
        return "<(" + c.get_str() + ")";
    throw std::runtime_error("line " + std::to_string(line) +
                             ": invalid byte template operand");
}

std::string word_lo_expr(codew &c, int line)
{
    if(c.is_word())
        return hex_byte(c.get_val());
    if(c.is_sword() || c.is_label())
        return "<(" + c.get_str() + ")";
    throw std::runtime_error("line " + std::to_string(line) +
                             ": invalid word template operand");
}

std::string word_hi_expr(codew &c, int line)
{
    if(c.is_word())
        return hex_byte(c.get_val() >> 8);
    if(c.is_sword() || c.is_label())
        return ">(" + c.get_str() + ")";
    throw std::runtime_error("line " + std::to_string(line) +
                             ": invalid word template operand");
}

void emit_word(codew &c, std::ostringstream &body, int line)
{
    if(c.is_word())
        body << "\t.byte\t" << hex_byte(c.get_val()) << ", "
             << hex_byte(c.get_val() >> 8) << "\n";
    else if(c.is_sword() || c.is_label())
        body << "\t.byte\t<(" << c.get_str() << "), >(" << c.get_str()
             << ")\n";
    else
        throw std::runtime_error("line " + std::to_string(line) +
                                 ": invalid word template operand");
}

std::string var_name(codew &c, int line)
{
    if(!c.is_varn())
        throw std::runtime_error("line " + std::to_string(line) +
                                 ": invalid variable template operand");
    return "fb_var_" + c.get_varn_name();
}

void emit_cross_template(std::ostringstream &body,
                         const mc_codegen_definition &def,
                         std::vector<codew> &code, size_t tok_i,
                         std::set<std::string> &imports, int line)
{
    for(const auto &item : def.items)
    {
        if(item.kind == mc_item_kind::LIT)
        {
            body << "\t.byte\t" << hex_byte(item.value) << "\n";
            continue;
        }
        if(item.kind == mc_item_kind::LO ||
           item.kind == mc_item_kind::HI)
        {
            imports.insert(symbol_base(item.symbol));
            body << "\t.byte\t" << (item.kind == mc_item_kind::LO ? "<" : ">")
                 << item.symbol << "\n";
            continue;
        }

        size_t oi = tok_i + item.op_index;
        if(item.op_index == 0 || oi >= code.size())
            throw std::runtime_error("line " + std::to_string(line) +
                                     ": template operand out of range");
        codew &op = code[oi];
        switch(item.repl)
        {
        case REPL_BYTE:
            body << "\t.byte\t" << byte_expr(op, line) << "\n";
            break;
        case REPL_LO:
        case REPL_LO_RELOC:
            body << "\t.byte\t" << word_lo_expr(op, line) << "\n";
            break;
        case REPL_HI:
        case REPL_HI_RELOC:
            body << "\t.byte\t" << word_hi_expr(op, line) << "\n";
            break;
        case REPL_WORD:
        case REPL_WORD_RELOC:
            emit_word(op, body, line);
            break;
        case REPL_LABEL:
            if(!(op.is_sword() || op.is_label()))
                throw std::runtime_error("line " + std::to_string(line) +
                                         ": invalid label template operand");
            body << "\t.byte\t<(" << op.get_str() << "), >(" << op.get_str()
                 << ")\n";
            break;
        case REPL_VAR_LO:
        {
            std::string n = var_name(op, line);
            body << "\t.byte\t<(" << n << ")\n";
            break;
        }
        case REPL_VAR_HI:
        {
            std::string n = var_name(op, line);
            body << "\t.byte\t>(" << n << ")\n";
            break;
        }
        case REPL_VAR_LO_P1:
        {
            std::string n = var_name(op, line);
            body << "\t.byte\t<(" << n << "+1)\n";
            break;
        }
        case REPL_VAR_ADDR:
        {
            std::string n = var_name(op, line);
            body << "\t.byte\t<(" << n << "), >(" << n << ")\n";
            break;
        }
        case REPL_VAR_ADDR_P1:
        {
            std::string n = var_name(op, line);
            body << "\t.byte\t<(" << n << "+1), >(" << n << "+1)\n";
            break;
        }
        default:
            throw std::runtime_error("line " + std::to_string(line) +
                                     ": unknown template replacement");
        }
    }
}
} // namespace

void emit_mc(parse &s, std::ostream &ofile, const compiler &comp)
{
    std::vector<codew> &code = s.full_code();

    // User symbols are imported exactly as in the bytecode path.
    std::set<std::string> globals, globals_zp;
    for(auto &c : code)
    {
        if(c.is_symbol())
        {
            auto n = c.get_str();
            if(!n.empty() && n[0] >= 'A' && n[0] <= '_')
            {
                if(c.is_sword())
                    globals.insert(n);
                else if(c.is_sbyte())
                    globals_zp.insert(n);
            }
        }
    }

    std::ostringstream body;
    std::set<std::string> imports, imports_zp;
    std::map<int, int> line_labels;
    int line = -1;
    bool data_mode = false;
    std::vector<int> usr_stack;
    int str_num = 0, usr_num = 0, eq_num = 0, tmp_id = 0;

    size_t i = 0;
    while(i < code.size())
    {
        codew &c = code[i];
        if(c.linenum() != line)
        {
            line = c.linenum();
            std::string lbl = "@FastBasic_LINE_" + std::to_string(line);
            if(line_labels.find(line) != line_labels.end())
            {
                line_labels[line]++;
                lbl += "_" + std::to_string(line_labels[line]);
            }
            else
                line_labels[line] = 0;
            body << lbl << ":\t; LINE " << line << "\n";
        }
        if(c.is_label())
        {
            data_mode = emit_label(body, comp.segname, c.get_str(), s);
            i++;
            continue;
        }
        if(data_mode)
        {
            if(c.is_tok())
                throw std::runtime_error("line " + std::to_string(c.linenum()) +
                                         ": token " + c.get_tok() +
                                         " inside a DATA block");
            body << c.to_asm() << "\n";
            i++;
            continue;
        }
        if(!c.is_tok())
            throw std::runtime_error("line " + std::to_string(c.linenum()) +
                                     ": operand without a token");

        auto tok = c.get_tok();
        auto name = strip_tok(tok);
        auto pattern = mc_operand_pattern(tok);
        if(!pattern)
            throw std::runtime_error("line " + std::to_string(c.linenum()) +
                                     ": token " + tok +
                                     " is not in the MC operand table");

        const mc_codegen_definition *cg =
            comp.mc_codegen ? comp.mc_codegen->find(name) : nullptr;
        if(cg)
        {
            size_t consumed = 1 + std::string(pattern).size();
            if(cg->kind == mc_codegen_kind::TEMPLATE)
            {
                emit_cross_template(body, *cg, code, i, imports, c.linenum());
                i += consumed;
                continue;
            }
            if(cg->kind == mc_codegen_kind::RUNTIME && !*pattern)
            {
                body << "\t.byte\t$20, <" << cg->target << ", >"
                     << cg->target << "\n";
                imports.insert(cg->target);
                i += consumed;
                continue;
            }
            if(cg->kind == mc_codegen_kind::EMPTY)
            {
                i += consumed;
                continue;
            }
        }

        // String constants live in the DATA segment; the code only loads the
        // address.  This removes the inline data and the skip JMP.
        if(name == "CSTRING")
        {
            int n = str_num++;
            std::string lbl = "@mc_str_" + std::to_string(n);
            body << "\tlda\t#<" << lbl << "\n\tldx\t#>" << lbl << "\n";
            body << "\t.segment \"DATA\"\n";
            body << lbl << ":\n" << code[i + 1].to_asm() << "\n";
            body << "\t.segment \"" << comp.segname << "\"\n";
            i += 2;
            continue;
        }

        // USR parameter setup and call.
        if(name == "USR_ADDR")
        {
            if(!usr_stack.empty())
                throw std::runtime_error(
                    "line " + std::to_string(c.linenum()) +
                    ": nested USR is not supported in MC");
            int n = usr_num++;
            usr_stack.push_back(n);
            body << "\tsta\tusr_vec\n\tstx\tusr_vec+1\n"
                 << "\tlda\t#>(@mc_usr_" << n << "-1)\n\tpha\n"
                 << "\tlda\t#<(@mc_usr_" << n << "-1)\n\tpha\n";
            imports_zp.insert("usr_vec");
            i++;
            continue;
        }
        if(name == "USR_CALL")
        {
            if(usr_stack.empty())
                throw std::runtime_error("line " +
                                         std::to_string(c.linenum()) +
                                         ": USR_CALL without USR_ADDR");
            int n = usr_stack.back();
            usr_stack.pop_back();
            body << "\tjmp\t(usr_vec)\n@mc_usr_" << n << ":\n\tldy\tsptr\n";
            imports_zp.insert("usr_vec");
            imports_zp.insert("sptr");
            i++;
            continue;
        }

        // Inline FP constant: the six bytes follow the helper call.
        if(name == "FLOAT")
        {
            body << "\tjsr\tmc_fp_const\n" << code[i + 1].to_asm() << "\n";
            imports.insert("mc_fp_const");
            i += 2;
            continue;
        }

        // AX == immediate byte, result normalized to 0/1 in AX.
        if(name == "EQ_BYTE")
        {
            std::string op = template_operand(code[i + 1], 'b');
            int n = eq_num++;
            body << "\tcmp\t#" << op << "\n"
                 << "\tbne\t@mc_eq_false_" << n << "\n"
                 << "\tcpx\t#0\n"
                 << "\tbeq\t@mc_eq_true_" << n << "\n"
                 << "@mc_eq_false_" << n << ":\n"
                 << "\tlda\t#0\n\ttax\n"
                 << "\tbeq\t@mc_eq_done_" << n << "\n"
                 << "@mc_eq_true_" << n << ":\n"
                 << "\tlda\t#1\n\tldx\t#0\n"
                 << "@mc_eq_done_" << n << ":\n";
            i += 2;
            continue;
        }

        // Variable-step FOR loop test.  The step sign chooses between the
        // positive and negative limit comparisons.  The body is the end of
        // this fragment, so the positive path jumps over the negative test.
        if(name == "VAR_FOR_CMP_V" || name == "VAR_FOR_CMP_W")
        {
            bool var_limit = (name == "VAR_FOR_CMP_V");
            std::string step = template_operand(code[i + 1], 'v');
            std::string var = template_operand(code[i + 2], 'v');
            std::string limit =
                template_operand(code[i + 3], var_limit ? 'v' : 'w');
            std::string exit = template_operand(code[i + 4], 'l');
            std::string lim_lo = var_limit ? limit : ("#<" + limit);
            std::string lim_hi =
                var_limit ? (limit + "+1") : ("#>" + limit);
            int n = tmp_id++;
            body << "\tlda\t" << step << "+1\n"
                 << "\tbmi\t@mc_vfc_neg_" << n << "\n"
                 // Positive step: exit when var > limit.
                 << "\tlda\t" << lim_lo << "\n"
                 << "\tldx\t" << lim_hi << "\n"
                 << "\tcmp\t" << var << "\n"
                 << "\ttxa\n\tsbc\t" << var << "+1\n"
                 << "\tbvc\t@mc_vfc_pnoov_" << n << "\n"
                 << "\tbmi\t@mc_vfc_body_" << n << "\n"
                 << "@mc_vfc_pjump_" << n << ":\n"
                 << "\tjmp\t" << exit << "\n"
                 << "@mc_vfc_pnoov_" << n << ":\n"
                 << "\tbmi\t@mc_vfc_pjump_" << n << "\n"
                 << "\tbpl\t@mc_vfc_body_" << n << "\n"
                 // Negative step: exit when var < limit.
                 << "@mc_vfc_neg_" << n << ":\n"
                 << "\tlda\t" << lim_lo << "\n"
                 << "\tldx\t" << lim_hi << "\n"
                 << "\tclc\n\tsbc\t" << var << "\n"
                 << "\ttxa\n\tsbc\t" << var << "+1\n"
                 << "\tbvc\t@mc_vfc_nnoov_" << n << "\n"
                 << "\tbpl\t@mc_vfc_ndone_" << n << "\n"
                 << "@mc_vfc_njump_" << n << ":\n"
                 << "\tjmp\t" << exit << "\n"
                 << "@mc_vfc_nnoov_" << n << ":\n"
                 << "\tbpl\t@mc_vfc_njump_" << n << "\n"
                 << "@mc_vfc_ndone_" << n << ":\n"
                 << "@mc_vfc_body_" << n << ":\n";
            i += 5;
            continue;
        }

        auto t = find_template(name);
        if(t)
        {
            std::vector<std::string> ops;
            for(char kind : std::string(pattern))
                ops.push_back(template_operand(code[i + 1 + ops.size()], kind));
            body << "\t" << subst(t->text, ops, tmp_id++) << "\n";
            add_imports(imports, t->imports);
            add_imports(imports_zp, t->imports_zp);
            i += 1 + std::string(pattern).size();
            continue;
        }

        if(is_forbidden(name))
            throw std::runtime_error("line " + std::to_string(c.linenum()) +
                                     ": token " + tok +
                                     " needs an MC template (shim forbidden)");

        if(!*pattern)
        {
            // No operands: call the routine directly.
            body << "\tjsr\tEXE_" << name << "\n";
            imports.insert("EXE_" + name);
            i++;
        }
        else
        {
            // Generic shim: the operands stay in the instruction stream.
            body << "\tjsr\tMC_CALL\n\t.word\tEXE_" << name << "\n";
            imports.insert("MC_CALL");
            imports.insert("EXE_" + name);
            for(size_t k = 0; k < std::string(pattern).size(); k++)
                body << code[i + 1 + k].to_asm() << "\n";
            i += 1 + std::string(pattern).size();
        }
    }

    if(!usr_stack.empty())
        throw std::runtime_error("USR_ADDR without a matching USR_CALL");

    // A symbol may have been seen both as an absolute template symbol and as
    // a zero-page symbol.  Zero-page wins.
    for(auto &g : imports_zp)
        imports.erase(g);

    // Header
    ofile << "; Imported symbols\n";
    for(auto &g : globals)
        ofile << "\t.global " << g << "\n";
    for(auto &g : globals_zp)
        ofile << "\t.globalzp " << g << "\n";

    ofile << "\n"
             "; Exported symbols\n"
             "\t.export bytecode_start\n"
             "\n\t.include \"target.inc\"\n\n";

    ofile << "; MC runtime symbols\n";
    for(auto &g : imports)
        ofile << "\t.import\t" << g << "\n";
    for(auto &g : imports_zp)
        ofile << "\t.importzp\t" << g << "\n";

    ofile << ";-----------------------------\n"
             "; Macro to get variable ID from name\n"
             "\t.import __HEAP_RUN__\n"
             ".macro makevar name\n"
             "\t.byte <((.ident (.concat (\"fb_var_\", name)) - __HEAP_RUN__)/2)\n"
             ".endmacro\n"
             "; Variables\n";

    // Variables, reordered by number as in the bytecode path.
    std::map<int, std::string> vlist;
    for(auto &v : s.vars)
        if(!v.first.empty() && v.first[0] != '-')
            vlist.emplace(v.second, v.first);
    ofile << "\t.segment \"HEAP\"\n";
    for(auto &v : vlist)
    {
        auto vtype = VarType(v.first & 0xFF);
        ofile << "\t.export fb_var_" << v.second << "\n";
        ofile << "fb_var_" << v.second << ":\t.res " << get_vt_size(vtype)
              << "\t; " << get_vt_name(vtype) << " variable\n";
    }

    ofile << ";-----------------------------\n"
             "; Machine code\n"
             "\t.segment \""
          << comp.segname << "\"\n"
             "bytecode_start:\n";
    ofile << body.str();
}
