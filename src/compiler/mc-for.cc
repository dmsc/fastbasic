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
#include "for-rule.h"
#include "ir-editor.h"
#include "mc-tokens.h"
#include "token-builder.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <set>
#include <string>

namespace
{
const size_t no_index = size_t(-1);

// Explicit constant-propagation state used by the FOR pass.
// Indexed by variable ID; the host table grows on demand, while the 6502
// uses a fixed column-major table with a conservative overflow fallback.
struct const_entry
{
    uint8_t state = 0;
    int16_t value = 0;
};

enum : uint8_t
{
    CONST_NONE = 0,
    CONST_READ = 1,
    CONST_WRITTEN = 2,
    CONST_BAD = 0x80
};

class const_state
{
  private:
    std::vector<const_entry> vars;
    size_t prefix_end;

  public:
    explicit const_state(size_t code_size) : prefix_end(code_size) {}

    const_entry &entry(int var)
    {
        size_t i = (size_t)var;
        if(i >= vars.size())
            vars.resize(i + 1);
        return vars[i];
    }
    void note_barrier(size_t pos)
    {
        if(pos < prefix_end)
            prefix_end = pos;
    }
    void note_read(int var)
    {
        auto &e = entry(var);
        if(e.state == CONST_NONE)
            e.state = CONST_READ;
    }
    void note_store(int var, size_t pos, bool constant, int value)
    {
        auto &e = entry(var);
        if(e.state == CONST_NONE && pos < prefix_end && constant)
        {
            e.state = CONST_WRITTEN;
            e.value = (int16_t)value;
        }
        else
            e.state = CONST_BAD;
    }
    void note_bad(int var) { entry(var).state = CONST_BAD; }

    bool eligible(int var) const
    {
        size_t i = (size_t)var;
        if(i >= vars.size())
            return false;
        auto state = vars[i].state;
        return state == CONST_READ || state == CONST_WRITTEN;
    }
    bool read_only(int var) const
    {
        size_t i = (size_t)var;
        return i < vars.size() && vars[i].state == CONST_READ;
    }
    int value(int var) const { return vars[(size_t)var].value; }
};

bool is_plain_read(TokenId tok)
{
    return tok == TokenId::TokVarLoad || tok == TokenId::TokPushVarLoad;
}

bool is_constant_store(const ir_editor &ed, size_t i, int &value)
{
    value = 0;
    if(ed.is_token(i, TokenId::TokVarStore0))
        return true;
    if(i && ed.is_token(i - 1, TokenId::Tok0))
        return true;
    if(i && ed.is_token(i - 1, TokenId::Tok1))
    {
        value = 1;
        return true;
    }
    if(i > 1 && ed.is_token(i - 2, TokenId::TokByte) && ed.is_byte(i - 1))
    {
        value = ed.get_val(i - 1);
        return true;
    }
    if(i > 1 && ed.is_token(i - 2, TokenId::TokNum) && ed.is_word(i - 1))
    {
        value = (int16_t)ed.get_val(i - 1);
        return true;
    }
    return false;
}

// Extracts the step from the fused push immediately before TOK_FOR.  A
// constant step is PUSH_0/PUSH_1, or PUSH_BYTE/PUSH_NUM plus its operand.  A
// variable step is PUSH_VAR_LOAD plus the variable; `step_var` is then its
// number and the caller must check that the body does not write it.
bool step_value(const ir_editor &ed, size_t for_idx, int &step, int &step_var,
                size_t &start)
{
    step_var = -1;
    if(!for_idx)
        return false;
    size_t i = for_idx - 1;
    if(ed.is_token(i, TokenId::TokPush0))
    {
        step = 0;
        start = i;
        return true;
    }
    if(ed.is_token(i, TokenId::TokPush1))
    {
        step = 1;
        start = i;
        return true;
    }
    if(i && ed.is_token(i - 1, TokenId::TokPushByte) && ed.is_byte(i))
    {
        step = ed.get_val(i);
        start = i - 1;
        return true;
    }
    if(i && ed.is_token(i - 1, TokenId::TokPushNum) && ed.is_word(i))
    {
        step = (int16_t)ed.get_val(i);
        start = i - 1;
        return true;
    }
    if(i && ed.is_token(i - 1, TokenId::TokPushVarLoad) && ed.is_varn(i))
    {
        step_var = ed.get_varn(i);
        start = i - 1;
        return true;
    }
    // MC keeps the expanded PUSH + value form instead of a fused token.
    if(i && ed.is_token(i - 1, TokenId::TokPush))
    {
        if(ed.is_token(i, TokenId::Tok0))
        {
            step = 0;
            start = i - 1;
            return true;
        }
        if(ed.is_token(i, TokenId::Tok1))
        {
            step = 1;
            start = i - 1;
            return true;
        }
    }
    if(i > 1 && ed.is_token(i - 2, TokenId::TokPush))
    {
        if(ed.is_byte(i) && ed.is_token(i - 1, TokenId::TokByte))
        {
            step = ed.get_val(i);
            start = i - 2;
            return true;
        }
        if(ed.is_word(i) && ed.is_token(i - 1, TokenId::TokNum))
        {
            step = (int16_t)ed.get_val(i);
            start = i - 2;
            return true;
        }
        if(ed.is_varn(i) && ed.is_token(i - 1, TokenId::TokVarLoad))
        {
            step_var = ed.get_varn(i);
            start = i - 2;
            return true;
        }
    }
    return false;
}

// The limit is the expression immediately before the step push.  It is
// either a constant or a plain variable read; the caller must ensure that a
// variable limit is not written in the loop body.
bool limit_value(const ir_editor &ed, size_t push_idx, int &limit,
                 int &limit_var)
{
    limit_var = -1;
    if(!push_idx)
        return false;
    size_t i = push_idx - 1;
    if(ed.is_token(i, TokenId::Tok0))
    {
        limit = 0;
        return true;
    }
    if(ed.is_token(i, TokenId::Tok1))
    {
        limit = 1;
        return true;
    }
    if(i && ed.is_byte(i) && ed.is_token(i - 1, TokenId::TokByte))
    {
        limit = ed.get_val(i);
        return true;
    }
    if(i && ed.is_word(i) && ed.is_token(i - 1, TokenId::TokNum))
    {
        limit = (int16_t)ed.get_val(i);
        return true;
    }
    if(i && ed.is_varn(i) && ed.is_token(i - 1, TokenId::TokVarLoad))
    {
        limit_var = ed.get_varn(i);
        return true;
    }
    return false;
}

// True when item i is the address push emitted by the direct-variable FOR
// init rule.  The push may be one of the expanded or fused push tokens
// emitted before the init expression.
bool is_init_push(const ir_editor &ed, size_t i)
{
    if(i >= ed.size())
        return false;
    auto tok = ed.token(i);
    return tok == TokenId::TokPush || tok == TokenId::TokPush0 ||
           tok == TokenId::TokPush1 || tok == TokenId::TokPushByte ||
           tok == TokenId::TokPushNum || tok == TokenId::TokPushVarLoad;
}

// Maps the fused address push to the equivalent value load.  Unknown items
// are returned unchanged (the caller only uses this for valid init pushes).
TokenId init_push_value(TokenId push)
{
    switch(push)
    {
    case TokenId::TokPush0:
        return TokenId::Tok0;
    case TokenId::TokPush1:
        return TokenId::Tok1;
    case TokenId::TokPushByte:
        return TokenId::TokByte;
    case TokenId::TokPushNum:
        return TokenId::TokNum;
    case TokenId::TokPushVarLoad:
        return TokenId::TokVarLoad;
    default:
        return push;
    }
}

// Returns true when the loop body may write `var`.  Any CALL is assumed to
// write it; address-taken uses are treated as writes because a POKE/INC/DEC
// through the address could otherwise slip through.  Plain reads and control
// flow do not write.
bool writes_var(const ir_editor &ed, size_t begin, size_t end, int var)
{
    for(size_t i = begin; i < end; i++)
    {
        if(!ed.is_tok(i))
            continue;
        auto tok = ed.token(i);
        if(tok == TokenId::TokCall)
            return true;
        // Tokens outside the FOR ID subset still use the MC operand table;
        // the name is read here at the adapter boundary.
        auto pattern = mc_operand_pattern(ed.item(i).get_tok());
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
                (tok == TokenId::TokVarStore || tok == TokenId::TokVarStore0 ||
                 tok == TokenId::TokIncVar || tok == TokenId::TokDecVar ||
                 tok == TokenId::TokDim || tok == TokenId::TokVarAddr ||
                 tok == TokenId::TokVarSaddr);
            if(vindex == 1 &&
               (tok == TokenId::TokAddVarStore ||
                tok == TokenId::TokSubVarStore))
                write = true;
            if(write && ed.is_varn(op) && ed.get_varn(op) == var)
                return true;
            vindex++;
        }
        i = op - 1;
    }
    return false;
}
// Internal analysis state.  Keeps the codew indices/operands needed for host
// emission.  The portable record is for_desc in for-desc.h.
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

// Host descriptor dump consumed by tools/check-mc-for.sh.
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

void mc_propagate_constants(std::vector<codew> &code, size_t var_count,
                            const std::vector<std::string> *var_names)
{
    if(var_count > MC_CP_MAX_VARS)
        return;

    ir_editor ed(code);
    const_state state(ed.size());

    for(size_t i = 0; i < ed.size(); i++)
    {
        if(!ed.is_tok(i))
            continue;
        auto tok = ed.token(i);
        auto pattern = mc_operand_pattern(ed.item(i).get_tok());
        if(!pattern)
            return;

        // Stop at the first control transfer, procedure return or loop.
        bool barrier =
            tok == TokenId::TokEnd || tok == TokenId::TokRet ||
            tok == TokenId::TokCret || tok == TokenId::TokCnret ||
            tok == TokenId::TokCretZ || tok == TokenId::TokCnretZ ||
            tok == TokenId::TokFor || tok == TokenId::TokForNext ||
            tok == TokenId::TokForExit || std::strchr(pattern, 'l');
        if(barrier)
            state.note_barrier(i);

        size_t op = i + 1;
        for(const char *p = pattern; *p; p++, op++)
        {
            if(op >= ed.size() || (*p == 'v' && !ed.is_varn(op)))
                return;
            if(*p != 'v')
                continue;
            int var = ed.get_varn(op);
            if(is_plain_read(tok))
            {
                state.note_read(var);
                continue;
            }
            if(tok != TokenId::TokVarStore && tok != TokenId::TokVarStore0)
            {
                if(tok != TokenId::TokVarUsed && tok != TokenId::TokForVar)
                    state.note_bad(var);
                continue;
            }
            int value = 0;
            bool constant = is_constant_store(ed, i, value);
            state.note_store(var, i, constant, value);
        }
        i = op - 1;
    }

    if(var_names)
        for(size_t i = 0; i < var_names->size(); i++)
            if(state.read_only((int)i) && !(*var_names)[i].empty())
                std::cerr << "warning: variable \"" << (*var_names)[i]
                          << "\" never written, replacing with zero\n";

    for(size_t i = 0; i + 1 < ed.size(); i++)
    {
        if(!ed.is_tok(i) || !ed.is_varn(i + 1))
            continue;
        auto tok = ed.token(i);
        if(!is_plain_read(tok))
            continue;
        int var = ed.get_varn(i + 1);
        if(!state.eligible(var))
            continue;
        int line = ed.linenum(i);
        code[i] = codew::ctok(tok == TokenId::TokVarLoad
                                  ? token_name(TokenId::TokNum)
                                  : token_name(TokenId::TokPushNum),
                              line);
        code[i + 1] = codew::cword(state.value(var), line);
    }
}

for_analysis analyze_for_loops(ir_editor &ed)
{
    for_analysis result;
    std::vector<for_loop_state> active;
    std::set<size_t> loop_exits;
    size_t pending_marker = no_index;

    // Byte offset of every codew item.  The compact descriptor uses byte
    // offsets, matching the Atari IR walker.
    std::vector<size_t> off(ed.size() + 1, 0);
    for(size_t i = 0; i < ed.size(); i++)
        off[i + 1] = off[i] + codew_bytes(ed.item(i));
    bool ir_fits = off.back() <= 0xFFFF;

    for(size_t i = 0; i < ed.size(); i = ed.next_item(i))
    {
        if(ed.is_token(i, TokenId::TokForVar))
        {
            pending_marker = i;
            continue;
        }
        if(ed.is_token(i, TokenId::TokFor))
        {
            for_loop_state l;
            l.marker = pending_marker;
            l.for_idx = i;
            l.depth = active.size();
            pending_marker = no_index;

            if(l.marker != no_index && i + 4 < ed.size() &&
               ed.is_varn(l.marker + 1) &&
               ed.is_token(l.marker + 2, TokenId::TokVarAddr) &&
               ed.is_varn(l.marker + 3) &&
               ed.get_varn(l.marker + 1) == ed.get_varn(l.marker + 3) &&
               is_init_push(ed, l.marker + 4))
                l.var = ed.get_varn(l.marker + 1);

            if(i + 3 < ed.size() && ed.is_token(i + 1, TokenId::TokCnJump) &&
               ed.is_sword(i + 2) && ed.is_label(i + 3))
            {
                l.exit_label = ed.get_str(i + 2);
                l.body_label = ed.get_str(i + 3);
                l.body_idx = i + 3;
            }

            if(l.var >= 0)
            {
                for(size_t k = l.marker + 5; k + 1 < ed.size(); k++)
                {
                    if((ed.is_token(k, TokenId::TokVarStore) ||
                        ed.is_token(k, TokenId::TokVarStore0)) &&
                       ed.is_varn(k + 1) && ed.get_varn(k + 1) == l.var)
                    {
                        l.init_end = k + 2;
                        break;
                    }
                    if((ed.is_token(k, TokenId::TokAddVarStore) ||
                        ed.is_token(k, TokenId::TokSubVarStore)) &&
                       k + 2 < ed.size() && ed.is_varn(k + 2) &&
                       ed.get_varn(k + 2) == l.var)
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
                l.ok = step_value(ed, i, l.step, l.step_var, step_start) &&
                       step_start >= l.init_end &&
                       (l.step != 0 || l.step_var >= 0) &&
                       limit_value(ed, step_start, l.limit, l.limit_var);
                if(l.ok && l.step_var >= 0)
                {
                    l.step_idx = step_start +
                                 (ed.is_token(step_start, TokenId::TokPush) ? 2 : 1);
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
        if(ed.is_token(i, TokenId::TokForNext))
        {
            if(active.empty())
                continue;
            for_loop_state l = active.back();
            active.pop_back();
            l.next_idx = i;
            if(i + 2 < ed.size() && ed.is_token(i + 1, TokenId::TokCJump) &&
               ed.is_sword(i + 2) && ed.get_str(i + 2) == l.body_label)
            {
                size_t j = i + 3;
                while(j < ed.size() && ed.is_label(j))
                    j++;
                if(j < ed.size() && ed.is_token(j, TokenId::TokForExit))
                {
                    l.exit_idx = j;
                    loop_exits.insert(j);
                }
            }
            if(l.ok && l.limit_var >= 0 &&
               writes_var(ed, l.body_idx, l.next_idx, l.limit_var))
                l.ok = false;
            if(l.ok && l.step_var >= 0 &&
               writes_var(ed, l.body_idx, l.next_idx, l.step_var))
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
        if(ed.is_token(i, TokenId::TokForExit) &&
           loop_exits.find(i) == loop_exits.end())
        {
            // RETURN cleanup.  The parser emits one FOR_EXIT per active FOR,
            // innermost first, so the run maps directly onto the active-loop
            // stack.  Keep the token only for loops that stay generic.
            size_t n = 0;
            while(i + n < ed.size() &&
                  ed.is_token(i + n, TokenId::TokForExit) &&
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
namespace
{
struct for_state
{
    ir_editor &ed;
    const for_analysis &analysis;
    const for_desc &desc;
    const for_host &host;
    int line;
    int uline;
    codew varn;
    std::string exit_label;
    std::string body_label;
    std::vector<codew> next_repl;

    for_state(ir_editor &e, const for_analysis &a, const for_desc &d,
              const for_host &h)
        : ed(e), analysis(a), desc(d), host(h),
          line(e.linenum(h.for_idx)), uline(e.linenum(h.next_idx)),
          varn(e.item(h.marker + 1)),
          exit_label(e.get_str(h.for_idx + 2)),
          body_label(e.get_str(h.body_idx))
    {
    }
};

// Init: remove the marker/limit/step/FOR prefix and turn the fused address
// push into the equivalent value load.
static void for_act_init(for_state &s)
{
    ir_editor &ed = s.ed;
    const for_host &h = s.host;
    ed.replace(h.marker, h.marker + 4);
    size_t p = h.marker + 4;
    if(ed.is_token(p, TokenId::TokPush))
        ed.replace(p, p + 1);
    else
    {
        token_builder init(s.line);
        TokenId push = ed.token(p);
        TokenId value = init_push_value(push);
        if(value == push)
            init.raw(ed.item(p));
        else
            init.tok(value);
        ed.replace(p, p + 1, std::move(init.out));
    }
    ed.replace(h.init_end, h.body_idx);
}

// Test: emit the pre-test after the body label.
static void for_act_test(for_state &s)
{
    ir_editor &ed = s.ed;
    const for_desc &d = s.desc;
    const for_host &h = s.host;
    bool var_limit = (d.flags & FOR_FLAG_LIMIT_VAR) != 0;
    bool var_step = (d.flags & FOR_FLAG_STEP_VAR) != 0;

    token_builder test(s.line);
    auto add_limit_cmp = [&](bool gt) {
        test.tok(gt ? (var_limit ? TokenId::TokCmpGtV : TokenId::TokCmpGtW)
                    : (var_limit ? TokenId::TokCmpLtV : TokenId::TokCmpLtW));
        if(var_limit)
            test.raw(ed.item(h.limit_op));
        else
            test.word((int16_t)d.limit);
    };

    if(var_step)
    {
        // The step sign is only known at run time.  The token emits both
        // comparisons; the positive path jumps over the negative one, and
        // the body is the end of the fragment.
        test.tok(var_limit ? TokenId::TokVarForCmpV
                           : TokenId::TokVarForCmpW);
        test.raw(ed.item(h.step_op));
        test.raw(s.varn);
        if(var_limit)
            test.raw(ed.item(h.limit_op));
        else
            test.word((int16_t)d.limit);
        test.label(s.exit_label);
    }
    else
    {
        test.tok(TokenId::TokVarLoad);
        test.raw(s.varn);
        add_limit_cmp((int16_t)d.step > 0);
        if((int16_t)d.step > 0)
        {
            test.tok(TokenId::TokBranchNv1);
            test.label(s.exit_label);
        }
        else
        {
            test.tok(TokenId::TokBranchNv0);
            test.label(s.exit_label);
        }
    }
    ed.replace(h.body_idx + 1, h.body_idx + 1, std::move(test.out));
}

// Update: build the variable update into next_repl; the next action appends
// the back jump and replaces the TOK_FOR_NEXT/CJUMP/word sequence.
static void for_act_update(for_state &s)
{
    ir_editor &ed = s.ed;
    const for_desc &d = s.desc;
    const for_host &h = s.host;
    bool var_step = (d.flags & FOR_FLAG_STEP_VAR) != 0;

    token_builder update(s.uline);
    if(var_step)
    {
        update.tok(TokenId::TokVarLoad);
        update.raw(ed.item(h.step_op));
        update.tok(TokenId::TokAddVarStore);
        update.raw(s.varn);
        update.raw(s.varn);
    }
    else if((int16_t)d.step == 1)
    {
        update.tok(TokenId::TokIncVar);
        update.raw(s.varn);
    }
    else if((int16_t)d.step == -1)
    {
        update.tok(TokenId::TokDecVar);
        update.raw(s.varn);
    }
    else
    {
        update.tok(TokenId::TokNum);
        update.word((int16_t)d.step);
        update.tok(TokenId::TokAddVarStore);
        update.raw(s.varn);
        update.raw(s.varn);
    }
    s.next_repl = std::move(update.out);
}

// Next: finish the NEXT rewrite and remove the trailing FOR_EXIT token.
static void for_act_next(for_state &s)
{
    token_builder next(s.uline);
    next.raw(s.next_repl);
    next.tok(TokenId::TokJump);
    next.label(s.body_label);
    s.ed.replace(s.host.next_idx, s.host.next_idx + 3, std::move(next.out));
    s.ed.replace(s.host.exit_idx, s.host.exit_idx + 1);
}

// Cleanup: remove the FOR_EXIT tokens of the rewritten loop's RETURN sites.
static void for_act_cleanup(for_state &s)
{
    for(size_t k = 0; k < s.desc.cleanup_count; k++)
    {
        size_t c = s.analysis.cleanup[s.desc.cleanup_start + k];
        s.ed.replace(c, c + 1);
    }
}

static bool for_guard_ok(uint8_t guard, const for_desc &d)
{
    switch(guard)
    {
    case FOR_GUARD_NONE:
        return true;
    case FOR_GUARD_TEST_CONST:
        return !(d.flags & (FOR_FLAG_LIMIT_VAR | FOR_FLAG_STEP_VAR));
    case FOR_GUARD_TEST_VAR:
        return (d.flags & (FOR_FLAG_LIMIT_VAR | FOR_FLAG_STEP_VAR)) != 0;
    case FOR_GUARD_UPDATE_CONST:
        return !(d.flags & FOR_FLAG_STEP_VAR);
    case FOR_GUARD_UPDATE_VAR:
        return (d.flags & FOR_FLAG_STEP_VAR) != 0;
    case FOR_GUARD_CLEANUP:
        return d.cleanup_count > 0;
    case FOR_GUARD_KEEP:
        return !(d.flags & FOR_FLAG_OK);
    }
    return false;
}

static void apply_for_rules(for_state &s)
{
    for(const auto &r : for_rules)
    {
        if(!for_guard_ok(r.guard_id, s.desc))
            continue;
        switch(r.action_id)
        {
        case FOR_ACT_INIT:
            for_act_init(s);
            break;
        case FOR_ACT_TEST_CONST:
        case FOR_ACT_TEST_VAR:
            for_act_test(s);
            break;
        case FOR_ACT_UPDATE_CONST:
        case FOR_ACT_UPDATE_VAR:
            for_act_update(s);
            break;
        case FOR_ACT_NEXT:
            for_act_next(s);
            break;
        case FOR_ACT_CLEANUP:
            for_act_cleanup(s);
            break;
        case FOR_ACT_KEEP_GENERIC:
            break;
        }
    }
}
} // namespace

void mc_rewrite_for_loops(std::vector<codew> &code)
{
    ir_editor ed(code);
    for_analysis analysis = analyze_for_loops(ed);
    if(for_debug_enabled())
        dump_for_analysis(analysis);

    for(size_t li = 0; li < analysis.loops.size(); li++)
    {
        const for_desc &d = analysis.loops[li];
        if(!(d.flags & FOR_FLAG_OK))
            continue;
        for_state state(ed, analysis, d, analysis.host[li]);
        apply_for_rules(state);
    }

    // Drop unused markers, leaving the generic FOR initialization intact.
    // These are all TOK_FOR_VAR positions except the markers of rewritten
    // loops.
    std::set<size_t> ok_markers;
    for(size_t li = 0; li < analysis.loops.size(); li++)
        if(analysis.loops[li].flags & FOR_FLAG_OK)
            ok_markers.insert(analysis.host[li].marker);
    for(size_t i = 0; i < ed.size(); i++)
        if(ed.is_token(i, TokenId::TokForVar) && !ok_markers.count(i))
            ed.replace(i, i + 2);

    ed.apply();
}
