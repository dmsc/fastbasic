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

// peephole.cc: Peephole optimizer

#include "peephole.h"
#include "peephole-dsl.h"
#include "mc-for.h"
#include "mc-handler-ids.h"
#include "mc-tokens.h"
#include "parser.h"
#include "peephole-patterns.h"
#include "synt-sm-list.h"
#include <algorithm>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace
{
const peephole_dsl::program *active_peephole_program = nullptr;
}

void set_peephole_program(const peephole_dsl::program *program)
{
    active_peephole_program = program;
}

// Return the rules for one loaded phase.
static std::vector<peep_rule> load_phase_rules(const std::string &name)
{
    std::vector<peep_rule> rules;
    if(!active_peephole_program)
        return rules;
    auto *phase = peephole_dsl::find_phase(*active_peephole_program, name);
    if(phase)
        for(auto &r : phase->rules)
            rules.push_back(r.value);
    return rules;
}

// Implements a simple peephole optimizer
class peephole
{
  private:
    bool changed;
    std::vector<codew> &code;
    peep_rules rules;
    peep_rules mc_pre_rules;
    peep_rules expand_push_rules;
    peep_rules expand_rules;
    peep_rules shorten_rules;
    peep_rules fold_push_rules;
    peep_rules fold_saddr_rules;
    peep_rules label_target_rules;
    peep_rules print_char_rules;
    peep_rules iochn_rules;
    void replace_range(size_t begin, size_t end, std::vector<codew> &&replacement)
    {
        changed = true;
        code.erase(code.begin() + begin, code.begin() + end);
        code.insert(code.begin() + begin, replacement.begin(), replacement.end());
    }
    void apply_rules_at(size_t &i, peep_rules &table, peep_state &state)
    {
        std::vector<codew> replacement;
        size_t begin, end;
        bool modified;
        if(!table.apply(code, i, state, replacement, begin, end, modified))
            return;
        if(modified)
        {
            replace_range(begin, end, std::move(replacement));
            i--;
        }
    }
    void run_rules(peep_rules &table, peep_state &state)
    {
        for(size_t i = 0; i < code.size(); i++)
        {
            if(!code[i].is_tok())
                continue;
            apply_rules_at(i, table, state);
        }
    }
    void run_rules(peep_rules &table)
    {
        peep_state state;
        run_rules(table, state);
    }
    // Remove SADDR save/restore pairs around calls when no lvalue address is
    // pending.  A push starts a region where SADDR is already saved, so nested
    // calls inside its arguments do not need their own save/restore.
    void remove_saddr_saves()
    {
        struct saved
        {
            size_t pos;
            bool live;
        };
        std::vector<saved> stack;
        std::vector<bool> remove(code.size(), false);
        bool live = false;
        for(size_t i = 0; i < code.size(); i++)
        {
            if(code[i].is_label())
            {
                live = false;
                continue;
            }
            if(!code[i].is_tok())
                continue;
            auto tok = code[i].get_tok();
            if(tok == "TOK_SADDR" || tok == "TOK_VAR_SADDR" ||
               tok == "TOK_ADD_VAR_SADDR")
                live = true;
            else if(tok == "TOK_POKE" || tok == "TOK_DPOKE" ||
                    tok == "TOK_NUM_POKE" || tok == "TOK_BYTE_POKE" ||
                    tok == "TOK_FP_STORE" || tok == "TOK_COPY_STR" ||
                    tok == "TOK_INC" || tok == "TOK_DEC" || tok == "TOK_END")
                live = false;
            else if(tok == "TOK_PUSH_SADDR")
            {
                stack.push_back({i, live});
                if(!live)
                    remove[i] = true;
                // Inside the saved region, nested calls do not need to save it.
                live = false;
            }
            else if(tok == "TOK_POP_SADDR")
            {
                if(stack.empty())
                    continue;
                auto saved = stack.back();
                stack.pop_back();
                if(!saved.live)
                    remove[i] = true;
                live = saved.live;
            }
        }
        for(size_t i = code.size(); i-- > 0;)
            if(remove[i])
                code.erase(code.begin() + i);
    }

    // Unused labels removal
    void remove_unused_labels()
    {
        // Go through code accumulating all label expressions
        std::set<std::string> labels;
        for(auto &c : code)
        {
            if(c.is_sword())
                labels.insert(c.get_str());
        }
        // And go through code removing labels not in the list
        for(size_t i = 0; i < code.size(); i++)
        {
            if(code[i].is_label() && !labels.count(code[i].get_str()))
            {
                changed = true;
                code.erase(code.begin() + i);
                i--;
            }
        }
    }
    // Jump threading optimization.
    // Replace JUMP to RET or another JUMP with a direct jump to target.
    void build_label_targets(peep_state &state)
    {
        state.tgt.clear();
        // Map each label to the instruction it falls through to.
        for(size_t current = 0; current < code.size(); current++)
        {
            if(code[current].is_label())
            {
                std::string l = code[current].get_str();
                size_t i = current + 1;
                // Search target - next "normal" instruction
                for(; i < code.size(); i++)
                    if(!code[i].is_label())
                        break;
                    else
                        state.tgt[l] = code[i].get_str();
                if(i < code.size())
                {
                    auto &next = code[i];
                    if(next.is_tok("TOK_RET"))
                        state.tgt[l] = "__TOK_RET__";
                    else if(next.is_tok("TOK_JUMP") && i + 1 < code.size() &&
                            code[i + 1].is_sword() &&
                            code[i + 1].get_str().find("lbl") !=
                                std::string::npos)
                        state.tgt[l] = code[i + 1].get_str();
                }
            }
        }
    }

  public:
    peephole(std::vector<codew> &code, bool mc)
        : code(code), rules("main", load_phase_rules("main")),
          mc_pre_rules("mc-pre", load_phase_rules("mc-pre")),
          expand_push_rules("expand-push",
                            load_phase_rules("expand-push")),
          expand_rules("expand-number",
                       load_phase_rules("expand-number")),
          shorten_rules("shorten-number",
                        load_phase_rules("shorten-number")),
          fold_push_rules("fold-push", load_phase_rules("fold-push")),
          fold_saddr_rules("fold-saddr",
                           load_phase_rules("fold-saddr")),
          label_target_rules("label-target",
                             load_phase_rules("label-target")),
          print_char_rules("print-char",
                           load_phase_rules("print-char")),
          iochn_rules("iochn", load_phase_rules("iochn"))
    {
        run_rules(expand_push_rules);
        run_rules(expand_rules);
        do
        {
            changed = false;
            remove_unused_labels();
            run_rules(mc_pre_rules);
            peep_state state;
            build_label_targets(state);
            run_rules(label_target_rules, state);
            run_rules(iochn_rules);
            run_rules(rules, state);
        } while(changed);
        run_rules(print_char_rules);
        run_rules(shorten_rules);
        run_rules(fold_push_rules);
        run_rules(fold_saddr_rules);
        remove_saddr_saves();
    }
};

// MC whole-program pass: the last argument of a PROC call is pushed by the
// caller and immediately popped by the callee.  In MC, CALL/JUMP are plain
// jsr/jmp and do not touch A/X, so the value can stay in AX and be stored
// directly by the callee's first VAR_STORE.  This removes one PUSH in every
// caller and the first POP in the callee.
//
// The first POP after a PROC label is always the last parameter (the prologue
// is emitted in reverse order).  TOK_POP is emitted only by the PROC
// parameter rule, so a POP after a label is unambiguously that prologue.
static std::map<std::string, std::vector<size_t>>
collect_call_sites(std::vector<codew> &code, parse &s)
{
    std::map<std::string, std::vector<size_t>> sites;
    const std::string prefix = parse::label_prefix;
    for(size_t i = 0; i + 1 < code.size(); i++)
    {
        if(!code[i].is_tok("TOK_CALL") && !code[i].is_tok("TOK_JUMP"))
            continue;
        if(!code[i + 1].is_sword())
            continue;
        auto name = code[i + 1].get_str();
        if(name.compare(0, prefix.size(), prefix) != 0)
            continue;
        auto it = s.labels.find(name.substr(prefix.size()));
        if(it == s.labels.end() || !it->second.is_proc() ||
           it->second.num_params() <= 0)
            continue;
        sites[name].push_back(i);
    }
    return sites;
}

static bool is_proc_label(codew &c, const std::string &name)
{
    return c.is_label() && c.get_str() == name;
}

static void remove_proc_call_args(parse &s)
{
    auto &code = s.full_code();
    auto sites = collect_call_sites(code, s);

    std::set<size_t> remove;
    for(auto &entry : sites)
    {
        auto &indices = entry.second;
        bool ok = !indices.empty();
        for(auto i : indices)
        {
            // The final argument push is immediately before the call/jump.
            if(i == 0 || !code[i - 1].is_tok("TOK_PUSH"))
            {
                ok = false;
                break;
            }
        }
        if(!ok)
            continue;

        // Find the PROC label and its first POP (the last parameter).
        size_t label = code.size();
        for(size_t j = 0; j < code.size(); j++)
            if(is_proc_label(code[j], entry.first))
            {
                label = j;
                break;
            }
        if(label == code.size() || label + 1 >= code.size() ||
           !code[label + 1].is_tok("TOK_POP"))
            continue;

        for(auto i : indices)
            remove.insert(i - 1);
        remove.insert(label + 1);
    }

    // Erase from the end so indices stay valid.
    for(auto it = remove.rbegin(); it != remove.rend(); ++it)
        code.erase(code.begin() + *it);
}

void do_peephole(std::vector<codew> &code, bool mc, parse *s)
{
    if(mc)
    {
        std::vector<std::string> var_names;
        size_t var_count = s ? s->vars.size() : 0;
        if(s)
        {
            var_names.resize(var_count);
            for(auto &v : s->vars)
                if(!v.first.empty() && v.first[0] != '-')
                {
                    size_t id = (size_t)(v.second >> 8);
                    if(id < var_count)
                        var_names[id] = v.first;
                }
        }
        mc_propagate_constants(code, var_count, s ? &var_names : nullptr);
    }
    peephole pp(code, mc);
    if(mc)
        mc_rewrite_for_loops(code);
    if(mc && s)
        remove_proc_call_args(*s);
}

void do_peephole_rules(std::vector<codew> &code, bool mc, size_t var_count)
{
    // Debug/conformance path: include the MC whole-program passes that
    // normally run after the peephole rules.
    if(mc && std::getenv("FASTBASIC_MC_FULL_FOR"))
    {
        mc_propagate_constants(code, var_count);
        peephole pp(code, mc);
        mc_rewrite_for_loops(code);
        return;
    }
    peephole pp(code, mc);
}

int dump_code_tokens(const std::vector<codew> &code,
                     const syntax::sm_list &sl, const std::string &outfile,
                     bool operands)
{
    std::vector<mc_token_entry> tokens;
    std::string error;
    if(!mc_token_table(sl, tokens, error))
    {
        std::cerr << "dump-code-tokens: " << error << "\n";
        return 1;
    }
    std::map<std::string, int> ids;
    for(const auto &t : tokens)
        ids[t.name] = t.id;

    std::ofstream out(outfile);
    if(!out)
    {
        std::cerr << "dump-code-tokens: cannot write '" << outfile << "'\n";
        return 1;
    }
    out << std::uppercase << std::hex << std::setfill('0');
    auto emit_byte = [&](int v) {
        out << ':' << std::setw(2) << (v & 0xFF);
    };
    for(size_t i = 0; i < code.size(); i++)
    {
        auto &c = code[i];
        if(!c.is_tok())
            continue;
        auto it = ids.find(c.get_tok());
        if(it == ids.end())
        {
            std::cerr << "dump-code-tokens: unknown token " << c.get_tok()
                      << "\n";
            return 1;
        }
        out << 'T' << std::setw(2) << it->second;
        if(operands)
        {
            const char *ops = mc_operand_pattern(c.get_tok());
            if(!ops)
            {
                std::cerr << "dump-code-tokens: no layout for " << c.get_tok()
                          << "\n";
                return 1;
            }
            size_t p = i + 1;
            bool ok = true;
            for(const char *op = ops; *op && ok; op++, p++)
            {
                if(p >= code.size())
                {
                    ok = false;
                    break;
                }
                auto &o = code[p];
                switch(*op)
                {
                case 'v':
                    if(!o.is_varn())
                        ok = false;
                    else
                        emit_byte(o.get_varn());
                    break;
                case 'b':
                    if(!o.is_byte())
                        ok = false;
                    else
                        emit_byte(o.get_val());
                    break;
                case 'w':
                    if(!o.is_word())
                        ok = false;
                    else
                    {
                        int v = o.get_val();
                        emit_byte(v);
                        emit_byte(v >> 8);
                    }
                    break;
                case 'l':
                    if(!o.is_sword())
                        ok = false;
                    else
                        out << ":L";
                    break;
                case 's':
                    if(!o.is_string())
                        ok = false;
                    else
                    {
                        auto str = o.get_str();
                        emit_byte(str.size());
                        for(unsigned char ch : str)
                            emit_byte(ch);
                    }
                    break;
                default:
                    ok = false;
                    break;
                }
            }
            if(!ok)
            {
                std::cerr << "dump-code-tokens: unsupported operand for "
                          << c.get_tok() << " at item " << i << "\n";
                return 1;
            }
            i = p - 1;
        }
        out << ' ';
    }
    out << '\n';
    return 0;
}

namespace
{
std::string hex_bytes(const std::vector<int> &bytes)
{
    std::ostringstream out;
    out << std::hex << std::uppercase << std::setfill('0');
    for(size_t i = 0; i < bytes.size(); i++)
    {
        if(i)
            out << ' ';
        out << std::setw(2) << (bytes[i] & 0xFF);
    }
    return out.str();
}

// Native pattern opcodes.  Capture operators with a compact group encode
// their slot in the low three bits; the groups are eight bytes apart.
enum
{
    MC_MATCH_END = 192,
    MC_MATCH_C,
    MC_MATCH_B,
    MC_MATCH_B_LIT,
    MC_MATCH_L,
    MC_MATCH_L_MARK,
    MC_MATCH_S,
    MC_MATCH_SPAN,
    MC_MATCH_V0,
    MC_MATCH_W0 = MC_MATCH_V0 + 8,
    MC_MATCH_L0 = MC_MATCH_W0 + 8
};

// Append a capture operator and its slot.  MATCH_V/MATCH_W always have
// slots below eight; MATCH_L only compacts the slots used by the rules.
static void mc_append_capture_op(std::vector<int> &out, char kind, int slot)
{
    if(kind == 'v')
        out.push_back(MC_MATCH_V0 + slot);
    else if(kind == 'w')
        out.push_back(MC_MATCH_W0 + slot);
    else if(slot < 3)
        out.push_back(MC_MATCH_L0 + slot);
    else
    {
        out.push_back(MC_MATCH_L);
        out.push_back(slot);
    }
}

bool capture_is_operand(char kind, char cap)
{
    if(cap == 'a')
        return true;
    switch(kind)
    {
    case 'w': return cap == 'w' || cap == 'W' || cap == 'c';
    case 'l': return cap == 'l';
    case 'b': return cap == 'b' || cap == 'B' || cap == 'K';
    case 'v': return cap == 'v';
    case 's': return cap == 's';
    case 'f': return false;
    default: return false;
    }
}
} // namespace

// Return the exported offset symbol for a native guard handler label.
static std::string guard_off_name(const char *label)
{
    std::string name(label);
    if(name.compare(0, 6, "guard_") == 0)
        name.erase(0, 6);
    return "guard_off_" + name;
}

// Emit the MC peephole rule tables directly from the loaded DSL program.
static int dump_mc_rules_dsl(const std::string &outfile,
                             const syntax::sm_list &sl,
                             const peephole_dsl::program &program)
{
    std::vector<mc_token_entry> token_table;
    std::string table_error;
    if(!mc_token_table(sl, token_table, table_error))
    {
        std::cerr << "mc-dump-rules: " << table_error << "\n";
        return 1;
    }
    std::map<std::string, int> token_ids;
    for(const auto &t : token_table)
        token_ids[t.name] = t.id;

    std::map<std::string, const char *> action_labels;
    for(auto label : mc_action_labels)
        action_labels.emplace(label, label);
    std::map<std::string, const char *> guard_labels;
    for(auto label : mc_guard_labels)
        guard_labels.emplace(label, label);

    struct asm_rule
    {
        int first;
        int phase;
        bool main;
        const char *action_label;
        const char *guard_label;
        std::vector<int> pattern;
        std::vector<std::string> syms;
        std::vector<int> replacement;
        std::string comment;
    };
    std::vector<asm_rule> rules;
    std::set<std::string> imports;
    std::set<std::string> zp_imports;
    int phase_number = 0;

    for(auto &phase : program.phases)
    {
        for(auto &entry : phase.rules)
        {
            auto &rule = entry.value;
            if(!entry.native_supported)
                continue;

            bool has_action = (bool)rule.action;
            bool has_guard = (bool)rule.condition;
            const char *action_label = nullptr;
            const char *guard_label = nullptr;
            if(has_action)
            {
                auto it = action_labels.find(entry.action_name);
                if(it == action_labels.end())
                {
                    std::cerr << "mc-dump-rules: " << entry.source << ":"
                              << entry.line << ": unknown native action '"
                              << entry.action_name << "'\n";
                    return 1;
                }
                action_label = it->second;
                imports.insert(action_label);
            }
            else if(!entry.action_name.empty())
            {
                std::cerr << "mc-dump-rules: " << entry.source << ":"
                          << entry.line << ": native action without action\n";
                return 1;
            }
            if(has_guard)
            {
                auto it = guard_labels.find(entry.guard_name);
                if(it == guard_labels.end())
                {
                    std::cerr << "mc-dump-rules: " << entry.source << ":"
                              << entry.line << ": unknown native guard '"
                              << entry.guard_name << "'\n";
                    return 1;
                }
                guard_label = it->second;
                zp_imports.insert(guard_off_name(guard_label));
            }
            else if(!entry.guard_name.empty())
            {
                std::cerr << "mc-dump-rules: " << entry.source << ":"
                          << entry.line << ": native guard without guard\n";
                return 1;
            }

            auto items = rule.pattern.describe();
            bool allow_string =
                entry.action_name == "action_print_char_string";
            for(auto &i : items)
            {
                if(i.type == 'a')
                {
                    std::cerr << "mc-dump-rules: " << entry.source << ":"
                              << entry.line
                              << ": native rule cannot use %a captures\n";
                    return 1;
                }
                if(i.type == 's' && !allow_string)
                {
                    std::cerr << "mc-dump-rules: " << entry.source << ":"
                              << entry.line
                              << ": native rule cannot use %s captures here; "
                                 "mark it 'native no'\n";
                    return 1;
                }
            }
            if(phase.name == "main" &&
               (rule.pattern.source_text() ==
                    "TOK_CJUMP %l:from TOK_JUMP %l:to %L:end" ||
                rule.pattern.source_text() ==
                    "TOK_CNJUMP %l:from TOK_JUMP %l:to %L:end"))
            {
                std::cerr << "mc-dump-rules: " << entry.source << ":"
                          << entry.line
                          << ": native rule needs an unsupported label guard\n";
                return 1;
            }
            std::map<std::string, int> slots;
            std::map<std::string, char> slot_kind;
            int slot_count = 0;
            for(auto &i : items)
                if(i.type != 't' && !i.name.empty() &&
                   slots.find(i.name) == slots.end())
                {
                    slots[i.name] = slot_count++;
                    slot_kind[i.name] = i.type;
                }

            for(auto &i : items)
                if(i.type == 't' && i.value == "TOK_END")
                {
                    std::cerr << "mc-dump-rules: " << entry.source << ":"
                              << entry.line
                              << ": rule cannot match the TOK_END sentinel: "
                              << rule.pattern.source_text() << "\n";
                    return 1;
                }

            std::vector<int> pattern_bytes;
            std::vector<std::string> rule_syms;
            for(auto &i : items)
            {
                switch(i.type)
                {
                case 't':
                {
                    auto it = token_ids.find(i.value);
                    if(it == token_ids.end())
                    {
                        std::cerr << "mc-dump-rules: " << entry.source << ":"
                                  << entry.line << ": unknown token "
                                  << i.value << "\n";
                        return 1;
                    }
                    pattern_bytes.push_back(it->second);
                    break;
                }
                case 'w':
                case 'W':
                    mc_append_capture_op(pattern_bytes, 'w', slots[i.name]);
                    continue;
                case 'c': pattern_bytes.push_back(MC_MATCH_C); break;
                case 'b': pattern_bytes.push_back(MC_MATCH_B); break;
                case 'B': pattern_bytes.push_back(MC_MATCH_B); break;
                case 'K':
                {
                    if(i.value.empty())
                    {
                        std::cerr << "mc-dump-rules: " << entry.source << ":"
                                  << entry.line << ": missing byte symbol\n";
                        return 1;
                    }
                    int sym_index = (int)rule_syms.size();
                    rule_syms.push_back(i.value);
                    zp_imports.insert(i.value);
                    pattern_bytes.push_back(MC_MATCH_B_LIT);
                    pattern_bytes.push_back(-1 - sym_index);
                    continue;
                }
                case 'v':
                    mc_append_capture_op(pattern_bytes, 'v', slots[i.name]);
                    continue;
                case 'l':
                    mc_append_capture_op(pattern_bytes, 'l', slots[i.name]);
                    continue;
                case 'L': pattern_bytes.push_back(MC_MATCH_L_MARK); break;
                case 's': pattern_bytes.push_back(MC_MATCH_S); break;
                case 'e':
                {
                    auto it = token_ids.find(i.value);
                    if(it == token_ids.end())
                    {
                        std::cerr << "mc-dump-rules: " << entry.source << ":"
                                  << entry.line << ": unknown span token "
                                  << i.value << "\n";
                        return 1;
                    }
                    pattern_bytes.push_back(MC_MATCH_SPAN);
                    pattern_bytes.push_back(it->second);
                    break;
                }
                default:
                    continue;
                }
                if(i.type != 't' && i.type != 'e')
                    pattern_bytes.push_back(slots[i.name]);
            }
            pattern_bytes.push_back(MC_MATCH_END);

            std::vector<int> replacement_bytes;
            std::string comment = rule.pattern.source_text();
            if(!has_action)
            {
                for(auto &r : rule.replacement)
                {
                    if(r.capture)
                    {
                        if(r.mode == 'n')
                        {
                            int value = std::stoi(r.value);
                            replacement_bytes.push_back(value & 0xFF);
                            replacement_bytes.push_back((value >> 8) & 0xFF);
                            comment += " #" + std::to_string(value);
                            continue;
                        }
                        auto it = slots.find(r.value);
                        if(it == slots.end())
                        {
                            std::cerr << "mc-dump-rules: " << entry.source << ":"
                                      << entry.line
                                      << ": replacement capture not in pattern: "
                                      << r.value << "\n";
                            return 1;
                        }
                        if(r.mode == 'w')
                        {
                            replacement_bytes.push_back(206);
                            replacement_bytes.push_back(it->second);
                        }
                        else if(r.mode == 'b')
                        {
                            replacement_bytes.push_back(207);
                            replacement_bytes.push_back(it->second);
                        }
                        else if(slot_kind[r.value] == 'e')
                        {
                            replacement_bytes.push_back(209);
                        }
                        else
                        {
                            replacement_bytes.push_back(208);
                            replacement_bytes.push_back(it->second);
                        }
                        comment += " $" + r.value;
                        if(r.mode)
                            comment += std::string(":") + r.mode;
                    }
                    else
                    {
                        auto it = token_ids.find(r.value);
                        if(it == token_ids.end())
                        {
                            std::cerr << "mc-dump-rules: " << entry.source << ":"
                                      << entry.line
                                      << ": unknown replacement token "
                                      << r.value << "\n";
                            return 1;
                        }
                        replacement_bytes.push_back(it->second);
                        comment += " " + r.value;
                    }
                }
            }
            else
                comment += " -> action";

            auto first = token_ids.find(rule.pattern.first());
            if(first == token_ids.end())
            {
                std::cerr << "mc-dump-rules: " << entry.source << ":"
                          << entry.line
                          << ": rule must start with a literal token: "
                          << rule.pattern.source_text() << "\n";
                return 1;
            }
            if(pattern_bytes.empty() || pattern_bytes[0] >= 192)
            {
                std::cerr << "mc-dump-rules: " << entry.source << ":"
                          << entry.line
                          << ": rule pattern must start with a literal token\n";
                return 1;
            }

            int data_len = (int)pattern_bytes.size() - 1 +
                           (int)replacement_bytes.size();
            int total_len = data_len + (phase_number != 5 ? 1 : 0) +
                            (guard_label ? 1 : 0) + (action_label ? 2 : 0);
            if(total_len > 31)
            {
                std::cerr << "mc-dump-rules: " << entry.source << ":"
                          << entry.line
                          << ": rule too large for native table ("
                          << total_len << " bytes)\n";
                return 1;
            }

            rules.push_back({first->second, phase_number, phase_number == 5,
                             action_label, guard_label, pattern_bytes,
                             std::move(rule_syms), replacement_bytes,
                             std::move(comment)});
        }
        phase_number++;
    }

    std::vector<size_t> rule_order(rules.size());
    for(size_t i = 0; i < rule_order.size(); i++)
        rule_order[i] = i;
    std::stable_sort(rule_order.begin(), rule_order.end(),
                     [&](size_t a, size_t b) {
                         return rules[a].first < rules[b].first;
                     });

    int last_first = 0;
    for(auto &r : rules)
        last_first = std::max(last_first, r.first);
    int token_count = last_first + 1;
    int last_token = 0;
    for(const auto &t : token_table)
        last_token = std::max(last_token, t.id);
    std::vector<int> first_rule(token_count, -1);
    for(size_t pos = 0; pos < rule_order.size(); pos++)
    {
        int first = rules[rule_order[pos]].first;
        if(first_rule[first] < 0)
            first_rule[first] = (int)pos;
    }

    std::ofstream out(outfile);
    if(!out)
    {
        std::cerr << "mc-dump-rules: cannot write '" << outfile << "'\n";
        return 1;
    }
    out << "; MC peephole rule tables for the Atari compiler\n"
        << "; generated from the peephole DSL; do not edit\n"
        << ".segment \"MCGEN\"\n";
    for(auto label : imports)
        out << ".import " << label << "\n";
    for(auto &label : zp_imports)
        out << ".importzp " << label << "\n";

    std::vector<std::pair<int, int>> buckets;
    for(int t = 0; t < token_count; t++)
        if(first_rule[t] >= 0)
            buckets.push_back({t, first_rule[t]});

    out << "mc_rule_count = " << rules.size() << "\n"
        << "mc_phase_count = " << phase_number << "\n"
        << "mc_rule_bucket_count = " << buckets.size() << "\n";

    // Split bucket tables so the matcher's linear scan advances one bucket
    // per INY instead of stepping over a token plus pointer pair.  The scan
    // has no per-page end check, so the token table ends with a sentinel
    // above every IR token id.  The address tables carry one extra sentinel
    // entry so the last bucket ends at mc_rule_end.
    out << "mc_rule_bkt_tok:\n\t.byte ";
    for(auto &b : buckets)
        out << b.first << ", ";
    out << "255\n";
    out << "mc_rule_bkt_addr_h:\n\t.byte ";
    for(auto &b : buckets)
        out << ">mc_rule_" << b.second << ", ";
    out << ">mc_rule_end\n";
    out << "mc_rule_bkt_addr_l:\n\t.byte ";
    for(auto &b : buckets)
        out << "<mc_rule_" << b.second << ", ";
    out << "<mc_rule_end\n";

    // One entry per token page; pages with no buckets point at the token
    // table sentinel.
    int pages = (last_token >> 4) + 1;
    out << "mc_rule_page_start:\n\t.byte ";
    size_t bucket_pos = 0;
    for(int p = 0; p < pages; p++)
    {
        while(bucket_pos < buckets.size() &&
              (buckets[bucket_pos].first >> 4) < p)
            bucket_pos++;
        if(p)
            out << ", ";
        out << bucket_pos;
    }
    out << "\n";

    for(size_t pos = 0; pos < rule_order.size(); pos++)
    {
        auto &r = rules[rule_order[pos]];
        int data_len = (int)r.pattern.size() - 1 +
                       (int)r.replacement.size();
        int total_len = data_len + (r.main ? 0 : 1) +
                        (r.guard_label ? 1 : 0) +
                        (r.action_label ? 2 : 0);
        int header = total_len | (r.action_label ? 0x20 : 0) |
                     (r.guard_label ? 0x40 : 0) |
                     (r.main ? 0x80 : 0);

        out << "mc_rule_" << pos << ":\n\t; " << r.comment
            << "\n\t.byte " << header << "\n";
        if(r.guard_label)
            out << "\t.byte <" << guard_off_name(r.guard_label) << "\n";
        if(r.action_label)
            out << "\t.byte <(" << r.action_label << "-1), >("
                << r.action_label << "-1)\n";
        if(!r.main)
            out << "\t.byte " << r.phase << "\n";
        out << "\t.byte ";
        for(size_t j = 1; j < r.pattern.size(); j++)
        {
            if(j > 1)
                out << ", ";
            int v = r.pattern[j];
            if(v < 0)
                out << r.syms[-1 - v];
            else
                out << v;
        }
        out << "\n";
        if(!r.replacement.empty())
        {
            out << "\t.byte ";
            for(size_t j = 0; j < r.replacement.size(); j++)
                out << (j ? ", " : "") << r.replacement[j];
            out << "\n";
        }
    }
    out << "mc_rule_end:\n";

    out << ".export mc_rule_bkt_tok, mc_rule_bkt_addr_h, "
           "mc_rule_bkt_addr_l, mc_rule_page_start\n";
    out << ".exportzp mc_rule_count, mc_phase_count, mc_rule_bucket_count\n";
    return 0;
}

int dump_mc_rules(const std::string &outfile, const syntax::sm_list &sl)
{
    if(!active_peephole_program || !active_peephole_program->loaded)
    {
        std::cerr << "mc-dump-rules: no peephole rules loaded\n";
        return 1;
    }
    return dump_mc_rules_dsl(outfile, sl, *active_peephole_program);
}

int dump_mc_peephole(const std::string &outfile, const syntax::sm_list &sl)
{
    std::vector<mc_token_entry> token_table;
    std::string table_error;
    if(!mc_token_table(sl, token_table, table_error))
    {
        std::cerr << "mc-dump-peephole: " << table_error << "\n";
        return 1;
    }
    std::map<std::string, int> token_ids;
    std::set<std::string> parser_names;
    for(const auto &t : token_table)
    {
        token_ids[t.name] = t.id;
        if(t.parser)
            parser_names.insert(t.name);
    }

    if(!active_peephole_program || !active_peephole_program->loaded)
    {
        std::cerr << "mc-dump-peephole: no peephole rules loaded\n";
        return 1;
    }

    std::sort(token_table.begin(), token_table.end(),
              [](const mc_token_entry &a, const mc_token_entry &b) {
                  return a.id < b.id;
              });

    std::ofstream out(outfile);
    if(!out)
    {
        std::cerr << "mc-dump-peephole: cannot write '" << outfile << "'\n";
        return 1;
    }

    std::vector<std::string> errors;
    out << "# MC peephole dump v2\n"
        << "# target tokens: parser " << parser_names.size() << ", internal "
        << (token_table.size() - parser_names.size()) << "\n"
        << "# phases: " << active_peephole_program->phases.size() << "\n"
        << "# token-layout: id name layout origin\n";

    out << "\n[tokens]\n";
    for(const auto &t : token_table)
    {
        auto layout = mc_operand_pattern(t.name);
        out << t.id << ' ' << t.name << ' '
            << (layout ? (layout[0] ? layout : "-") : "?") << ' '
            << (t.parser ? "parser" : "internal") << '\n';
        if(!layout)
            errors.push_back("missing layout for " + t.name);
    }

    size_t rule_count = 0;
    for(auto &phase : active_peephole_program->phases)
    {
        out << "\n[phase " << phase.name << "]\n";
        size_t rule_index = 0;
        for(auto &entry : phase.rules)
        {
            auto &rule = entry.value;
            if(!entry.native_supported)
            {
                rule_index++;
                continue;
            }
            auto items = rule.pattern.describe();
            std::map<std::string, int> slots;
            std::map<std::string, char> slot_kind;
            int slot_count = 0;
            for(auto &i : items)
                if(i.type != 't' && !i.name.empty() &&
                   slots.find(i.name) == slots.end())
                {
                    slots[i.name] = slot_count++;
                    slot_kind[i.name] = i.type;
                }

            // Validate token/capture compatibility.
            for(size_t k = 0; k < items.size(); k++)
            {
                if(items[k].type != 't')
                    continue;
                if(token_ids.find(items[k].value) == token_ids.end())
                {
                    errors.push_back("unknown token " + items[k].value +
                                     " in " + phase.name + ":" +
                                     std::to_string(rule_index));
                    continue;
                }
                auto layout = mc_operand_pattern(items[k].value);
                if(!layout)
                {
                    errors.push_back("missing layout for " +
                                     items[k].value + " in " +
                                     phase.name + ":" +
                                     std::to_string(rule_index));
                    continue;
                }
                size_t n = std::strlen(layout);
                if(n == 0)
                    continue;
                if(k + 1 == items.size())
                    continue; // intentional token-only rule
                if(k + 1 + n > items.size())
                {
                    errors.push_back("truncated operands for " +
                                     items[k].value + " in " +
                                     phase.name + ":" +
                                     std::to_string(rule_index));
                    continue;
                }
                bool all_captures = true;
                for(size_t j = 0; j < n; j++)
                    if(items[k + 1 + j].type == 't')
                        all_captures = false;
                if(!all_captures)
                {
                    errors.push_back("non-capture operand for " +
                                     items[k].value + " in " +
                                     phase.name + ":" +
                                     std::to_string(rule_index));
                    continue;
                }
                for(size_t j = 0; j < n; j++)
                    if(!capture_is_operand(layout[j], items[k + 1 + j].type))
                        errors.push_back(
                            "capture kind " +
                            std::string(1, items[k + 1 + j].type) + " for " +
                            items[k].value + " operand " + std::to_string(j) +
                            " (layout " + layout + ") in " +
                            phase.name + ":" +
                            std::to_string(rule_index));
                k += n;
            }

            for(auto &i : items)
                if(i.type == 'e' && token_ids.find(i.value) == token_ids.end())
                    errors.push_back("unknown span terminator " + i.value +
                                     " in " + phase.name + ":" +
                                     std::to_string(rule_index));

            std::vector<int> pattern_bytes;
            for(auto &i : items)
            {
                switch(i.type)
                {
                case 't':
                    pattern_bytes.push_back(token_ids[i.value]);
                    break;
                case 'w':
                case 'W':
                    mc_append_capture_op(pattern_bytes, 'w', slots[i.name]);
                    continue;
                case 'c': pattern_bytes.push_back(MC_MATCH_C); break;
                case 'b': pattern_bytes.push_back(MC_MATCH_B); break;
                case 'B': pattern_bytes.push_back(MC_MATCH_B); break;
                case 'K':
                    pattern_bytes.push_back(MC_MATCH_B_LIT);
                    pattern_bytes.push_back(0);
                    continue;
                case 'v':
                    mc_append_capture_op(pattern_bytes, 'v', slots[i.name]);
                    continue;
                case 'l':
                    mc_append_capture_op(pattern_bytes, 'l', slots[i.name]);
                    continue;
                case 'L': pattern_bytes.push_back(MC_MATCH_L_MARK); break;
                case 's': pattern_bytes.push_back(MC_MATCH_S); break;
                case 'e':
                    pattern_bytes.push_back(MC_MATCH_SPAN);
                    pattern_bytes.push_back(token_ids[i.value]);
                    break;
                default:
                    errors.push_back("unknown pattern item in " +
                                     phase.name + ":" +
                                     std::to_string(rule_index));
                    continue;
                }
                if(i.type != 't' && i.type != 'e')
                    pattern_bytes.push_back(slots[i.name]);
            }
            pattern_bytes.push_back(MC_MATCH_END);

            std::vector<int> replacement_bytes;
            std::ostringstream replacement_text;
            bool has_action = (bool)rule.action;
            if(!has_action)
            {
                for(auto &r : rule.replacement)
                {
                    if(r.capture)
                    {
                        if(r.mode == 'n')
                        {
                            int value = std::stoi(r.value);
                            replacement_text << '#' << value << ' ';
                            replacement_bytes.push_back(value & 0xFF);
                            replacement_bytes.push_back((value >> 8) & 0xFF);
                            continue;
                        }
                        if(slots.find(r.value) == slots.end())
                        {
                            errors.push_back(
                                "replacement capture " + r.value +
                                " not in pattern in " + phase.name +
                                ":" + std::to_string(rule_index));
                            continue;
                        }
                        replacement_text << '$' << r.value;
                        if(r.mode)
                            replacement_text << ':' << r.mode;
                        replacement_text << ' ';
                        if(r.mode == 'w')
                        {
                            replacement_bytes.push_back(206);
                            replacement_bytes.push_back(slots[r.value]);
                        }
                        else if(r.mode == 'b')
                        {
                            replacement_bytes.push_back(207);
                            replacement_bytes.push_back(slots[r.value]);
                        }
                        else if(slot_kind[r.value] == 'e')
                        {
                            replacement_bytes.push_back(209);
                        }
                        else
                        {
                            replacement_bytes.push_back(208);
                            replacement_bytes.push_back(slots[r.value]);
                        }
                    }
                    else
                    {
                        replacement_text << r.value << ' ';
                        auto it = token_ids.find(r.value);
                        if(it == token_ids.end())
                        {
                            errors.push_back(
                                "unknown replacement token " + r.value +
                                " in " + phase.name + ":" +
                                std::to_string(rule_index));
                            continue;
                        }
                        replacement_bytes.push_back(it->second);
                    }
                }
            }

            out << "\n[rule " << phase.name << ":" << rule_index
                << "]\n";
            out << "pattern: " << rule.pattern.source_text() << '\n';
            out << "first: " << rule.pattern.first() << '\n';
            auto first_it = token_ids.find(rule.pattern.first());
            out << "first-id: "
                << (first_it == token_ids.end() ? -1 : first_it->second)
                << '\n';
            out << "slots:";
            for(auto &s : slots)
                out << ' ' << s.first << '=' << s.second << ':'
                    << slot_kind[s.first];
            out << '\n';
            out << "action: " << (has_action ? 1 : 0) << '\n';
            out << "guard: " << (rule.condition ? 1 : 0) << '\n';
            out << "pattern-bytes: " << hex_bytes(pattern_bytes) << '\n';
            out << "replacement: " << replacement_text.str() << '\n';
            out << "replacement-bytes: " << hex_bytes(replacement_bytes)
                << '\n';
            rule_count++;
            rule_index++;
        }
    }

    out << "\n# rules: " << rule_count << "\n";
    out << "# validator-errors: " << errors.size() << "\n";
    for(auto &e : errors)
        out << "# ERROR: " << e << '\n';

    if(!errors.empty())
        std::cerr << "mc-dump-peephole: " << errors.size()
                  << " pattern validation error(s), see " << outfile
                  << "\n";
    return errors.empty() ? 0 : 1;
}
