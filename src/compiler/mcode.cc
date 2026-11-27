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
bool is_forbidden(const std::string &name)
{
    return name == "CSTRING" || name == "USR_ADDR" || name == "USR_CALL";
}

std::string strip_tok(const std::string &tok)
{
    if(tok.compare(0, 4, "TOK_") == 0)
        return tok.substr(4);
    return tok;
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

// Host-side implementations of DSL "action" targets.  The Atari compiler
// executes these as 6502 routines; the cross compiler expands the equivalent
// assembly directly into the output.
struct mc_action_context
{
    std::ostringstream &body;
    std::vector<codew> &code;
    size_t index;
    int line;
    const std::string &segname;
    std::set<std::string> &imports_zp;
    int &str_num;
    int &usr_num;
    std::vector<int> &usr_stack;
};

void mc_gen_cstring(mc_action_context &a)
{
    int n = a.str_num++;
    std::string lbl = "@mc_str_" + std::to_string(n);
    a.body << "\tlda\t#<" << lbl << "\n\tldx\t#>" << lbl << "\n";
    a.body << "\t.segment \"DATA\"\n";
    a.body << lbl << ":\n" << a.code[a.index + 1].to_asm() << "\n";
    a.body << "\t.segment \"" << a.segname << "\"\n";
}

void mc_gen_usr_addr(mc_action_context &a)
{
    if(!a.usr_stack.empty())
        throw std::runtime_error("line " + std::to_string(a.line) +
                                 ": nested USR is not supported in MC");
    int n = a.usr_num++;
    a.usr_stack.push_back(n);
    a.body << "\tsta\tusr_vec\n\tstx\tusr_vec+1\n"
           << "\tlda\t#>(@mc_usr_" << n << "-1)\n\tpha\n"
           << "\tlda\t#<(@mc_usr_" << n << "-1)\n\tpha\n";
    a.imports_zp.insert("usr_vec");
}

void mc_gen_usr_call(mc_action_context &a)
{
    if(a.usr_stack.empty())
        throw std::runtime_error("line " + std::to_string(a.line) +
                                 ": USR_CALL without USR_ADDR");
    int n = a.usr_stack.back();
    a.usr_stack.pop_back();
    a.body << "\tjmp\t(usr_vec)\n@mc_usr_" << n << ":\n\tldy\tsptr\n";
    a.imports_zp.insert("usr_vec");
    a.imports_zp.insert("sptr");
}

using mc_action_fn = void (*)(mc_action_context &);

const std::map<std::string, mc_action_fn> &mc_actions()
{
    static const std::map<std::string, mc_action_fn> actions = {
        {"mc_gen_cstring", mc_gen_cstring},
        {"mc_gen_usr_addr", mc_gen_usr_addr},
        {"mc_gen_usr_call", mc_gen_usr_call},
    };
    return actions;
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
            if(cg->kind == mc_codegen_kind::ACTION)
            {
                auto it = mc_actions().find(cg->target);
                if(it == mc_actions().end())
                    throw std::runtime_error(
                        "line " + std::to_string(c.linenum()) +
                        ": unsupported MC action '" + cg->target + "'");
                mc_action_context act{
                    body, code, i, c.linenum(), comp.segname, imports_zp,
                    str_num, usr_num, usr_stack};
                it->second(act);
                i += consumed;
                continue;
            }
        }

        // Inline FP constant: the six bytes follow the helper call.
        if(name == "FLOAT")
        {
            body << "\tjsr\tmc_fp_const\n" << code[i + 1].to_asm() << "\n";
            imports.insert("mc_fp_const");
            i += 2;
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
