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
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

// mc-for.cc: MC constant-limit FOR optimization

#include "mc-for.h"
#include "mc-tokens.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <map>
#include <set>
#include <string>

namespace
{
const size_t no_index = size_t(-1);

// A variable is a candidate constant only if it has a single direct constant
// store in the straight-line entry prefix and no other non-read use.
struct var_info
{
    int stores = 0;
    bool bad = false;
    bool constant = false;
    int value = 0;
    size_t store = no_index;
    size_t first_read = no_index;
};

bool is_plain_read(const std::string &tok)
{
    return tok == "TOK_VAR_LOAD" || tok == "TOK_PUSH_VAR_LOAD";
}

bool is_constant_store(const std::vector<codew> &code, size_t i, int &value)
{
    value = 0;
    if(code[i].is_tok("TOK_VAR_STORE_0"))
        return true;
    if(i && code[i - 1].is_tok("TOK_0"))
        return true;
    if(i && code[i - 1].is_tok("TOK_1"))
    {
        value = 1;
        return true;
    }
    if(i > 1 && code[i - 2].is_tok("TOK_BYTE") && code[i - 1].is_byte())
    {
        value = code[i - 1].get_val();
        return true;
    }
    if(i > 1 && code[i - 2].is_tok("TOK_NUM") && code[i - 1].is_word())
    {
        value = (int16_t)code[i - 1].get_val();
        return true;
    }
    return false;
}

// Extracts the step from the fused push immediately before TOK_FOR.  A
// constant step is PUSH_0/PUSH_1, or PUSH_BYTE/PUSH_NUM plus its operand.  A
// variable step is PUSH_VAR_LOAD plus the variable; `step_var` is then its
// number and the caller must check that the body does not write it.
bool step_value(const std::vector<codew> &code, size_t for_idx, int &step,
                int &step_var, size_t &start)
{
    step_var = -1;
    if(!for_idx)
        return false;
    size_t i = for_idx - 1;
    if(code[i].is_tok("TOK_PUSH_0"))
    {
        step = 0;
        start = i;
        return true;
    }
    if(code[i].is_tok("TOK_PUSH_1"))
    {
        step = 1;
        start = i;
        return true;
    }
    if(i && code[i - 1].is_tok("TOK_PUSH_BYTE") && code[i].is_byte())
    {
        step = code[i].get_val();
        start = i - 1;
        return true;
    }
    if(i && code[i - 1].is_tok("TOK_PUSH_NUM") && code[i].is_word())
    {
        step = (int16_t)code[i].get_val();
        start = i - 1;
        return true;
    }
    if(i && code[i - 1].is_tok("TOK_PUSH_VAR_LOAD") && code[i].is_varn())
    {
        step_var = code[i].get_varn();
        start = i - 1;
        return true;
    }
    return false;
}

// The limit is the expression immediately before the step push.  It is
// either a constant or a plain variable read; the caller must ensure that a
// variable limit is not written in the loop body.
bool limit_value(const std::vector<codew> &code, size_t push_idx, int &limit,
                 int &limit_var)
{
    limit_var = -1;
    if(!push_idx)
        return false;
    size_t i = push_idx - 1;
    if(code[i].is_tok("TOK_0"))
    {
        limit = 0;
        return true;
    }
    if(code[i].is_tok("TOK_1"))
    {
        limit = 1;
        return true;
    }
    if(i && code[i].is_byte() && code[i - 1].is_tok("TOK_BYTE"))
    {
        limit = code[i].get_val();
        return true;
    }
    if(i && code[i].is_word() && code[i - 1].is_tok("TOK_NUM"))
    {
        limit = (int16_t)code[i].get_val();
        return true;
    }
    if(i && code[i].is_varn() && code[i - 1].is_tok("TOK_VAR_LOAD"))
    {
        limit_var = code[i].get_varn();
        return true;
    }
    return false;
}

// True when code[i] is the address push emitted by the direct-variable FOR
// init rule.  The push may be fused with the first token of the init
// expression.
bool is_init_push(const std::vector<codew> &code, size_t i)
{
    if(i >= code.size())
        return false;
    return code[i].is_tok("TOK_PUSH") || code[i].is_tok("TOK_PUSH_0") ||
           code[i].is_tok("TOK_PUSH_1") || code[i].is_tok("TOK_PUSH_BYTE") ||
           code[i].is_tok("TOK_PUSH_NUM") ||
           code[i].is_tok("TOK_PUSH_VAR_LOAD");
}

// Replaces the fused address push with the equivalent value load.
codew init_push_value(const codew &push, int line)
{
    if(push.is_tok("TOK_PUSH_0"))
        return codew::ctok("TOK_0", line);
    if(push.is_tok("TOK_PUSH_1"))
        return codew::ctok("TOK_1", line);
    if(push.is_tok("TOK_PUSH_BYTE"))
        return codew::ctok("TOK_BYTE", line);
    if(push.is_tok("TOK_PUSH_NUM"))
        return codew::ctok("TOK_NUM", line);
    if(push.is_tok("TOK_PUSH_VAR_LOAD"))
        return codew::ctok("TOK_VAR_LOAD", line);
    return push;
}

// Returns true when the loop body may write `var`.  Any CALL is assumed to
// write it; address-taken uses are treated as writes because a POKE/INC/DEC
// through the address could otherwise slip through.  Plain reads and control
// flow do not write.
bool writes_var(const std::vector<codew> &code, size_t begin, size_t end,
                int var)
{
    for(size_t i = begin; i < end; i++)
    {
        if(!code[i].is_tok())
            continue;
        auto tok = code[i].get_tok();
        if(tok == "TOK_CALL")
            return true;
        auto pattern = mc_operand_pattern(tok);
        if(!pattern)
            return true;
        size_t op = i + 1;
        int vindex = 0;
        for(const char *p = pattern; *p; p++, op++)
        {
            if(op >= end)
                return true;
            if(*p != 'v')
                continue;
            bool write =
                vindex == 0 &&
                (tok == "TOK_VAR_STORE" || tok == "TOK_VAR_STORE_0" ||
                 tok == "TOK_INCVAR" || tok == "TOK_DECVAR" ||
                 tok == "TOK_DIM" || tok == "TOK_VAR_ADDR" ||
                 tok == "TOK_VAR_SADDR");
            if(vindex == 1 &&
               (tok == "TOK_ADD_VAR_STORE" || tok == "TOK_SUB_VAR_STORE"))
                write = true;
            if(write && code[op].is_varn() && code[op].get_varn() == var)
                return true;
            vindex++;
        }
        i = op - 1;
    }
    return false;
}
// Internal analysis state.  Mirrors the old for_loop_info and also keeps the
// codew indices/operands needed for byte-identical host emission.  The
// portable record is for_desc in for-desc.h.
struct for_loop_state
{
    size_t marker = no_index;
    int var = -1;
    size_t init_end = no_index;
    size_t for_idx = 0;
    size_t body_idx = no_index;
    size_t next_idx = no_index;
    size_t exit_idx = no_index;
    std::string exit_label;
    std::string body_label;
    std::vector<size_t> cleanup;
    size_t depth = 0;
    bool ok = false;
    int limit = 0;
    int limit_var = -1;
    size_t limit_idx = no_index;
    int step = 0;
    int step_var = -1;
    size_t step_idx = no_index;
};

// Number of IR bytes a codew item occupies.  Labels are zero bytes; this is
// what makes body_idx = for_idx + 4 and exit_idx = next_idx + 4 hold.
static size_t codew_bytes(const codew &c)
{
    if(c.is_label())
        return 0;
    if(c.is_fp())
        return 6;
    if(c.is_string())
        return 1 + c.get_str().size();
    if(c.is_word() || c.is_sword())
        return 2;
    return 1;
}

static uint16_t desc_offset(const std::vector<size_t> &off, size_t idx)
{
    return idx == no_index ? 0xFFFF : (uint16_t)off[idx];
}

static bool for_debug_enabled()
{
    static int enabled = -1;
    if(enabled < 0)
    {
        auto e = std::getenv("FASTBASIC_MC_FOR_DEBUG");
        enabled = e && *e && std::string(e) != "0";
    }
    return enabled;
}

static std::string hex_str(unsigned value, int digits)
{
    char buf[9];
    std::snprintf(buf, sizeof buf, "%0*x", digits, value);
    return buf;
}

// Host descriptor dump, format from MC-ATARI-PLAN.md §4.9.5.
static void dump_for_analysis(const for_analysis &a)
{
    std::cerr << "# mc-for: " << a.loops.size() << " loops\n";
    for(size_t i = 0; i < a.loops.size(); i++)
    {
        const auto &d = a.loops[i];
        const auto &h = a.host[i];
        uint16_t body = (d.flags & FOR_FLAG_HAS_BODY)
                            ? (uint16_t)(d.for_idx + 4) : (uint16_t)0xFFFF;
        uint16_t exit = (d.flags & FOR_FLAG_HAS_EXIT)
                            ? (uint16_t)(d.next_idx + 4) : (uint16_t)0xFFFF;
        std::cerr << "FOR " << i << " marker=" << hex_str(d.marker, 4)
                  << " for=" << hex_str(d.for_idx, 4)
                  << " body=" << hex_str(body, 4)
                  << " next=" << hex_str(d.next_idx, 4)
                  << " exit=" << hex_str(exit, 4) << " var=";
        if(d.var == FOR_NO_VAR)
            std::cerr << '-';
        else
            std::cerr << unsigned(d.var);
        std::cerr << " limit=";
        if(d.flags & FOR_FLAG_LIMIT_VAR)
            std::cerr << 'V' << unsigned(d.limit & 0xFF);
        else
            std::cerr << int((int16_t)d.limit);
        std::cerr << " step=";
        if(d.flags & FOR_FLAG_STEP_VAR)
            std::cerr << 'V' << unsigned(d.step & 0xFF);
        else
            std::cerr << int((int16_t)d.step);
        std::cerr << " depth=" << h.depth << " flags=0x"
                  << hex_str(d.flags, 2) << "\n";

        if(!(d.flags & FOR_FLAG_OK))
        {
            std::cerr << "REWRITE " << i
                      << " kind=keep action=FOR_ACT_KEEP_GENERIC\n";
            continue;
        }
        std::cerr << "REWRITE " << i << " kind=init action=FOR_ACT_INIT\n";
        std::cerr << "REWRITE " << i << " kind=test action="
                  << ((d.flags & (FOR_FLAG_LIMIT_VAR | FOR_FLAG_STEP_VAR))
                          ? "FOR_ACT_TEST_VAR" : "FOR_ACT_TEST_CONST")
                  << "\n";
        std::cerr << "REWRITE " << i << " kind=update action="
                  << ((d.flags & FOR_FLAG_STEP_VAR)
                          ? "FOR_ACT_UPDATE_VAR" : "FOR_ACT_UPDATE_CONST")
                  << "\n";
        std::cerr << "REWRITE " << i << " kind=next action=FOR_ACT_NEXT\n";
        if(d.flags & FOR_FLAG_RETURN_CLEANUP)
            std::cerr << "REWRITE " << i
                      << " kind=cleanup action=FOR_ACT_CLEANUP\n";
    }
}
} // namespace

void mc_propagate_constants(std::vector<codew> &code)
{
    std::map<int, var_info> vars;
    size_t prefix_end = code.size();

    for(size_t i = 0; i < code.size(); i++)
    {
        if(!code[i].is_tok())
            continue;
        auto tok = code[i].get_tok();
        auto pattern = mc_operand_pattern(tok);
        if(!pattern)
            return;

        // Stop at the first control transfer, procedure return or loop.
        bool barrier = tok == "TOK_END" || tok == "TOK_RET" ||
                       tok == "TOK_CRET" || tok == "TOK_CNRET" ||
                       tok == "TOK_CRET_Z" || tok == "TOK_CNRET_Z" ||
                       tok == "TOK_FOR" || tok == "TOK_FOR_NEXT" ||
                       tok == "TOK_FOR_EXIT" || std::strchr(pattern, 'l');
        if(barrier && i < prefix_end)
            prefix_end = i;

        size_t op = i + 1;
        for(const char *p = pattern; *p; p++, op++)
        {
            if(op >= code.size() || (*p == 'v' && !code[op].is_varn()))
                return;
            if(*p != 'v')
                continue;
            auto &inf = vars[code[op].get_varn()];
            if(is_plain_read(tok))
            {
                if(i < prefix_end &&
                   (inf.first_read == no_index || i < inf.first_read))
                    inf.first_read = i;
                continue;
            }
            if(tok != "TOK_VAR_STORE" && tok != "TOK_VAR_STORE_0")
            {
                if(tok != "TOK_VAR_USED" && tok != "TOK_FOR_VAR")
                    inf.bad = true;
                continue;
            }
            inf.stores++;
            inf.store = i;
            inf.constant = is_constant_store(code, i, inf.value);
        }
        i = op - 1;
    }

    std::map<int, int> constants;
    for(auto &v : vars)
    {
        auto &inf = v.second;
        if(!inf.bad && inf.stores == 1 && inf.constant &&
           inf.store < prefix_end &&
           (inf.first_read == no_index || inf.first_read >= inf.store))
            constants[v.first] = inf.value;
    }

    for(size_t i = 0; i + 1 < code.size(); i++)
    {
        if(!code[i].is_tok() || !code[i + 1].is_varn())
            continue;
        auto tok = code[i].get_tok();
        if(!is_plain_read(tok))
            continue;
        auto it = constants.find(code[i + 1].get_varn());
        if(it == constants.end())
            continue;
        int line = code[i].linenum();
        code[i] = codew::ctok(
            tok == "TOK_VAR_LOAD" ? "TOK_NUM" : "TOK_PUSH_NUM", line);
        code[i + 1] = codew::cword(it->second, line);
    }
}

for_analysis analyze_for_loops(const std::vector<codew> &code)
{
    for_analysis result;
    std::vector<for_loop_state> active;
    std::set<size_t> loop_exits;
    size_t pending_marker = no_index;

    // Byte offset of every codew item.  The compact descriptor uses byte
    // offsets, matching the Atari IR walker.
    std::vector<size_t> off(code.size() + 1, 0);
    for(size_t i = 0; i < code.size(); i++)
        off[i + 1] = off[i] + codew_bytes(code[i]);
    bool ir_fits = off.back() <= 0xFFFF;

    for(size_t i = 0; i < code.size(); i++)
    {
        if(code[i].is_tok("TOK_FOR_VAR"))
        {
            pending_marker = i;
            continue;
        }
        if(code[i].is_tok("TOK_FOR"))
        {
            for_loop_state l;
            l.marker = pending_marker;
            l.for_idx = i;
            l.depth = active.size();
            pending_marker = no_index;

            if(l.marker != no_index && i + 4 < code.size() &&
               code[l.marker + 1].is_varn() &&
               code[l.marker + 2].is_tok("TOK_VAR_ADDR") &&
               code[l.marker + 3].is_varn() &&
               code[l.marker + 1].get_varn() == code[l.marker + 3].get_varn() &&
               is_init_push(code, l.marker + 4))
                l.var = code[l.marker + 1].get_varn();

            if(i + 3 < code.size() && code[i + 1].is_tok("TOK_CNJUMP") &&
               code[i + 2].is_sword() && code[i + 3].is_label())
            {
                l.exit_label = code[i + 2].get_str();
                l.body_label = code[i + 3].get_str();
                l.body_idx = i + 3;
            }

            if(l.var >= 0)
            {
                for(size_t k = l.marker + 5; k + 1 < code.size(); k++)
                {
                    if((code[k].is_tok("TOK_VAR_STORE") ||
                        code[k].is_tok("TOK_VAR_STORE_0")) &&
                       code[k + 1].is_varn() &&
                       code[k + 1].get_varn() == l.var)
                    {
                        l.init_end = k + 2;
                        break;
                    }
                    if((code[k].is_tok("TOK_ADD_VAR_STORE") ||
                        code[k].is_tok("TOK_SUB_VAR_STORE")) &&
                       k + 2 < code.size() && code[k + 2].is_varn() &&
                       code[k + 2].get_varn() == l.var)
                    {
                        l.init_end = k + 3;
                        break;
                    }
                }
            }

            size_t step_start = no_index;
            l.ok = l.var >= 0 && l.init_end != no_index &&
                   l.body_idx != no_index && l.depth < FOR_MAX_DEPTH &&
                   ir_fits;
            if(l.ok)
            {
                l.ok = step_value(code, i, l.step, l.step_var, step_start) &&
                       step_start >= l.init_end &&
                       (l.step != 0 || l.step_var >= 0) &&
                       limit_value(code, step_start, l.limit, l.limit_var);
                if(l.ok && l.step_var >= 0)
                {
                    l.step_idx = step_start + 1;
                    if(l.step_var == l.var)
                        l.ok = false;
                }
                if(l.ok && l.limit_var >= 0)
                {
                    l.limit_idx = step_start - 1;
                    if(l.limit_var == l.var)
                        l.ok = false;
                }
            }
            active.push_back(l);
            continue;
        }
        if(code[i].is_tok("TOK_FOR_NEXT"))
        {
            if(active.empty())
                continue;
            for_loop_state l = active.back();
            active.pop_back();
            l.next_idx = i;
            if(i + 2 < code.size() && code[i + 1].is_tok("TOK_CJUMP") &&
               code[i + 2].is_sword() && code[i + 2].get_str() == l.body_label)
            {
                size_t j = i + 3;
                while(j < code.size() && code[j].is_label())
                    j++;
                if(j < code.size() && code[j].is_tok("TOK_FOR_EXIT"))
                {
                    l.exit_idx = j;
                    loop_exits.insert(j);
                }
            }
            if(l.ok && l.limit_var >= 0 &&
               writes_var(code, l.body_idx, l.next_idx, l.limit_var))
                l.ok = false;
            if(l.ok && l.step_var >= 0 &&
               writes_var(code, l.body_idx, l.next_idx, l.step_var))
                l.ok = false;
            l.ok = l.ok && l.exit_idx != no_index;
            if(l.ok && off[l.body_idx] != off[l.for_idx] + 4)
                l.ok = false;
            if(l.ok && off[l.exit_idx] != off[l.next_idx] + 4)
                l.ok = false;

            if(l.depth < FOR_MAX_DEPTH)
            {
                bool cleanup_fits =
                    result.cleanup.size() + l.cleanup.size() <= 0xFF;
                if(!cleanup_fits)
                    l.ok = false;

                for_desc d;
                d.marker = desc_offset(off, l.marker);
                d.for_idx = (uint16_t)off[l.for_idx];
                d.next_idx = (uint16_t)off[l.next_idx];
                d.init_end = desc_offset(off, l.init_end);
                d.limit = l.limit_var >= 0
                              ? (uint16_t)l.limit_var
                              : (uint16_t)(int16_t)l.limit;
                d.step = l.step_var >= 0
                             ? (uint16_t)l.step_var
                             : (uint16_t)(int16_t)l.step;
                d.var = l.var >= 0 ? (uint8_t)l.var : FOR_NO_VAR;
                d.cleanup_start = 0;
                d.cleanup_count = 0;
                if(!l.cleanup.empty() && cleanup_fits)
                {
                    d.cleanup_start = (uint8_t)result.cleanup.size();
                    d.cleanup_count = (uint8_t)l.cleanup.size();
                    result.cleanup.insert(result.cleanup.end(),
                                          l.cleanup.begin(), l.cleanup.end());
                }
                d.flags = 0;
                if(l.ok)
                    d.flags |= FOR_FLAG_OK;
                if(l.body_idx != no_index)
                    d.flags |= FOR_FLAG_HAS_BODY;
                if(l.exit_idx != no_index)
                    d.flags |= FOR_FLAG_HAS_EXIT;
                if(l.limit_var >= 0)
                    d.flags |= FOR_FLAG_LIMIT_VAR;
                if(l.step_var >= 0)
                    d.flags |= FOR_FLAG_STEP_VAR;
                if(d.cleanup_count)
                    d.flags |= FOR_FLAG_RETURN_CLEANUP;
                if(l.ok && l.depth == 0 && l.limit_var < 0 &&
                   l.step_var < 0 && d.cleanup_count == 0)
                    d.flags |= FOR_FLAG_SIMPLE;

                for_host h;
                h.marker = l.marker;
                h.for_idx = l.for_idx;
                h.body_idx = l.body_idx;
                h.next_idx = l.next_idx;
                h.exit_idx = l.exit_idx;
                h.init_end = l.init_end;
                h.limit_op = l.limit_idx;
                h.step_op = l.step_idx;
                h.depth = (unsigned)l.depth;
                result.loops.push_back(d);
                result.host.push_back(h);
            }
            continue;
        }
        if(code[i].is_tok("TOK_FOR_EXIT") &&
           loop_exits.find(i) == loop_exits.end())
        {
            // RETURN cleanup.  The parser emits one FOR_EXIT per active FOR,
            // innermost first, so the run maps directly onto the active-loop
            // stack.  Keep the token only for loops that stay generic.
            size_t n = 0;
            while(i + n < code.size() && code[i + n].is_tok("TOK_FOR_EXIT") &&
                  loop_exits.find(i + n) == loop_exits.end())
                n++;
            if(n > active.size())
            {
                for(auto &l : active)
                    l.ok = false;
            }
            else
            {
                for(size_t k = 0; k < n; k++)
                    active[active.size() - 1 - k].cleanup.push_back(i + k);
            }
            i += n - 1;
        }
    }

    return result;
}

void mc_rewrite_for_loops(std::vector<codew> &code)
{
    for_analysis analysis = analyze_for_loops(code);
    if(for_debug_enabled())
        dump_for_analysis(analysis);

    std::set<size_t> skip;
    std::map<size_t, codew> replace;
    std::map<size_t, std::vector<codew>> insert_at;
    std::map<size_t, std::vector<codew>> insert_after;

    for(size_t li = 0; li < analysis.loops.size(); li++)
    {
        const for_desc &d = analysis.loops[li];
        const for_host &h = analysis.host[li];
        if(!(d.flags & FOR_FLAG_OK))
            continue;
        int line = code[h.for_idx].linenum();
        codew varn = code[h.marker + 1];

        for(size_t k = 0; k < d.cleanup_count; k++)
            skip.insert(analysis.cleanup[d.cleanup_start + k]);
        for(size_t k = h.marker; k < h.marker + 4; k++)
            skip.insert(k);
        size_t p = h.marker + 4;
        if(code[p].is_tok("TOK_PUSH"))
            skip.insert(p);
        else
            replace.emplace(p, init_push_value(code[p], line));
        for(size_t k = h.init_end; k < h.body_idx; k++)
            skip.insert(k);
        for(size_t k = h.next_idx; k <= h.next_idx + 2; k++)
            skip.insert(k);
        skip.insert(h.exit_idx);

        bool var_limit = (d.flags & FOR_FLAG_LIMIT_VAR) != 0;
        bool var_step = (d.flags & FOR_FLAG_STEP_VAR) != 0;
        auto add_limit_cmp = [&](std::vector<codew> &vec, bool gt) {
            vec.push_back(codew::ctok(
                gt ? (var_limit ? "TOK_CMP_GT_V" : "TOK_CMP_GT_W")
                   : (var_limit ? "TOK_CMP_LT_V" : "TOK_CMP_LT_W"),
                line));
            if(var_limit)
                vec.push_back(code[h.limit_op]);
            else
                vec.push_back(codew::cword((int16_t)d.limit, line));
        };

        std::string exit_label = code[h.for_idx + 2].get_str();
        std::string body_label = code[h.body_idx].get_str();

        std::vector<codew> test;
        if(var_step)
        {
            // The step sign is only known at run time.  The token emits
            // both comparisons; the positive path jumps over the negative
            // one, and the body is the end of the fragment.
            test.push_back(codew::ctok(var_limit ? "TOK_VAR_FOR_CMP_V"
                                                 : "TOK_VAR_FOR_CMP_W",
                                       line));
            test.push_back(code[h.step_op]);
            test.push_back(varn);
            if(var_limit)
                test.push_back(code[h.limit_op]);
            else
                test.push_back(codew::cword((int16_t)d.limit, line));
            test.push_back(codew::cword(exit_label, line));
        }
        else
        {
            test.push_back(codew::ctok("TOK_VAR_LOAD", line));
            test.push_back(varn);
            add_limit_cmp(test, (int16_t)d.step > 0);
            if((int16_t)d.step > 0)
            {
                test.push_back(codew::ctok("TOK_BRANCH_NV1", line));
                test.push_back(codew::cword(exit_label, line));
            }
            else
            {
                test.push_back(codew::ctok("TOK_BRANCH_NV0", line));
                test.push_back(codew::cword(exit_label, line));
            }
        }
        insert_after[h.body_idx] = std::move(test);

        int uline = code[h.next_idx].linenum();
        std::vector<codew> update;
        if(var_step)
        {
            update.push_back(codew::ctok("TOK_VAR_LOAD", uline));
            update.push_back(code[h.step_op]);
            update.push_back(codew::ctok("TOK_ADD_VAR_STORE", uline));
            update.push_back(varn);
            update.push_back(varn);
        }
        else if((int16_t)d.step == 1)
        {
            update.push_back(codew::ctok("TOK_INCVAR", uline));
            update.push_back(varn);
        }
        else if((int16_t)d.step == -1)
        {
            update.push_back(codew::ctok("TOK_DECVAR", uline));
            update.push_back(varn);
        }
        else
        {
            update.push_back(codew::ctok("TOK_NUM", uline));
            update.push_back(codew::cword((int16_t)d.step, uline));
            update.push_back(codew::ctok("TOK_ADD_VAR_STORE", uline));
            update.push_back(varn);
            update.push_back(varn);
        }
        update.push_back(codew::ctok("TOK_JUMP", uline));
        update.push_back(codew::cword(body_label, uline));
        insert_at[h.next_idx] = std::move(update);
    }

    // Drop unused markers, leaving the generic FOR initialization intact.
    // These are all TOK_FOR_VAR positions except the markers of rewritten
    // loops (the old `markers.erase` behavior).
    std::set<size_t> ok_markers;
    for(size_t li = 0; li < analysis.loops.size(); li++)
        if(analysis.loops[li].flags & FOR_FLAG_OK)
            ok_markers.insert(analysis.host[li].marker);
    for(size_t i = 0; i < code.size(); i++)
    {
        if(code[i].is_tok("TOK_FOR_VAR") && !ok_markers.count(i))
        {
            skip.insert(i);
            skip.insert(i + 1);
        }
    }

    std::vector<codew> out;
    out.reserve(code.size());
    for(size_t i = 0; i < code.size(); i++)
    {
        auto ai = insert_at.find(i);
        if(ai != insert_at.end())
            out.insert(out.end(), ai->second.begin(), ai->second.end());
        if(skip.find(i) == skip.end())
        {
            auto ri = replace.find(i);
            out.push_back(ri == replace.end() ? code[i] : ri->second);
        }
        auto af = insert_after.find(i);
        if(af != insert_after.end())
            out.insert(out.end(), af->second.begin(), af->second.end());
    }
    code.swap(out);
}
