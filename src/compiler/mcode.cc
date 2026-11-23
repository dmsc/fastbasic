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
#include "mc-tokens.h"
#include "parser.h"
#include "vartype.h"
#include <map>
#include <ostream>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>

namespace
{
struct mc_template
{
    const char *name;    // token name without TOK_
    const char *text;    // assembly lines, %1 is the first operand
    const char *imports; // absolute imports, space separated
    const char *imports_zp;
};

// Minimal template set for Stage 3.  Tokens without an entry use jsr EXE_x
// (no operands) or the MC_CALL shim (with operands).
const mc_template templates[] = {
    {"END", "jmp\tEXE_END", "EXE_END", ""},
    {"NUM", "lda\t#<%1\n\tldx\t#>%1", "", ""},
    {"BYTE", "lda\t#%1\n\tldx\t#0", "", ""},
    {"0", "lda\t#0\n\ttax", "", ""},
    {"1", "lda\t#1\n\tldx\t#0", "", ""},
    {"PUSH", "jsr\tpushAX\n\tldy\tsptr", "pushAX", "sptr"},
    {"PUSH_0", "jsr\tpushAX\n\tldy\tsptr\n\tlda\t#0\n\ttax", "pushAX", "sptr"},
    {"PUSH_1", "jsr\tpushAX\n\tldy\tsptr\n\tlda\t#1\n\tldx\t#0", "pushAX",
     "sptr"},
    {"PUSH_NUM", "jsr\tpushAX\n\tldy\tsptr\n\tlda\t#<%1\n\tldx\t#>%1",
     "pushAX", "sptr"},
    {"PUSH_BYTE", "jsr\tpushAX\n\tldy\tsptr\n\tlda\t#%1\n\tldx\t#0", "pushAX",
     "sptr"},
    {"JUMP", "jmp\t%1", "", ""},
    {"CALL", "jsr\t%1", "", ""},
    {"RET", "rts", "", ""},
    {"CJUMP", "lsr\n\tbcs\t:+\n\tjmp\t%1\n:", "", ""},
    {"CNJUMP", "eor\t#1\n\tlsr\n\tbcs\t:+\n\tjmp\t%1\n:", "", ""},
    {"CRET", "lsr\n\tbcs\t:+\n\trts\n:", "", ""},
    {"CNRET", "eor\t#1\n\tlsr\n\tbcs\t:+\n\trts\n:", "", ""},
    {"PUSH_SADDR", "lda\tsaddr\n\tpha\n\tlda\tsaddr+1\n\tpha", "", "saddr"},
    {"POP_SADDR", "tay\n\tpla\n\tsta\tsaddr+1\n\tpla\n\tsta\tsaddr\n\ttya", "",
     "saddr"},
    {"USR_PARAM", "pha\n\ttxa\n\tpha", "", ""},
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

std::string subst(const std::string &text, const std::string &op1)
{
    std::string ret;
    for(size_t i = 0; i < text.size(); i++)
    {
        if(text[i] == '%' && i + 1 < text.size() && text[i + 1] >= '1' &&
           text[i + 1] <= '9')
        {
            // Only %1 is used today; keep the parser simple.
            if(text[i + 1] == '1')
                ret += op1;
            i++;
        }
        else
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
    int str_num = 0, usr_num = 0;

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

        // String constants need a label, inline data and a skip target.
        if(name == "CSTRING")
        {
            int n = str_num++;
            std::string lbl = "@mc_str_" + std::to_string(n);
            std::string after = "@mc_str_after_" + std::to_string(n);
            body << "\tlda\t#<" << lbl << "\n\tldx\t#>" << lbl << "\n\tjmp\t"
                 << after << "\n";
            body << lbl << ":\n" << code[i + 1].to_asm() << "\n";
            body << after << ":\n";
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
            body << "\tjmp\t(usr_vec)\n@mc_usr_" << n << ":\n";
            imports_zp.insert("usr_vec");
            i++;
            continue;
        }

        auto t = find_template(name);
        if(t)
        {
            std::string op1;
            if(*pattern)
                op1 = template_operand(code[i + 1], *pattern);
            body << "\t" << subst(t->text, op1) << "\n";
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
