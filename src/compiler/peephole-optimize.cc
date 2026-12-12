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

// peephole-optimize.cc: Analyze and optimize the loaded peephole rules.
#include "peephole-optimize.h"
#include "mc-handler-ids.h"
#include "peephole-dsl.h"
#include "peephole-patterns.h"
#include <algorithm>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace
{
using rule = peephole_dsl::rule;
using phase = peephole_dsl::phase;

std::string replacement_key(const rule &r)
{
    if(r.value.action)
        return "action:" + r.action_name;

    std::string out = "=>";
    for(auto &i : r.value.replacement)
    {
        if(i.capture)
        {
            if(i.mode == 'n')
            {
                out += " #" + i.value;
                continue;
            }
            out += " $" + i.value;
            if(i.mode)
            {
                out += ":";
                out += i.mode;
            }
        }
        else
            out += " " + i.value;
    }
    return out;
}

std::string guard_key(const rule &r)
{
    if(!r.when_text.empty())
        return "when " + r.when_text;
    if(!r.guard_name.empty())
        return "guard " + r.guard_name;
    return std::string();
}

std::string semantic_key(const phase &ph, const rule &r)
{
    return ph.name + '\x1f' + r.value.pattern.source_text() + '\x1f' +
           replacement_key(r) + '\x1f' + guard_key(r);
}

std::string pattern_key(const phase &ph, const rule &r)
{
    return ph.name + '\x1f' + r.value.pattern.source_text();
}

std::string location(const rule &r)
{
    return r.source + ":" + std::to_string(r.line);
}

std::string describe_rule(const rule &r)
{
    std::ostringstream out;
    if(r.value.action)
        out << "action " << r.action_name;
    else
    {
        auto repl = replacement_key(r);
        if(repl == "=>")
            out << "=> (empty)";
        else
            out << repl;
    }
    if(!r.when_text.empty())
        out << " when " << r.when_text;
    else if(!r.guard_name.empty())
        out << " guard " << r.guard_name;

    if(!r.native_supported)
        out << (r.native_mode == 2 ? " [native no]" : " [host-only]");
    else if(r.native_mode == 0)
        out << " [native auto]";
    return out.str();
}

bool has_label(const char *const *labels, size_t count,
               const std::string &name)
{
    for(size_t i = 0; i < count; i++)
        if(name == labels[i])
            return true;
    return false;
}

// Return why the native generator cannot encode this rule, or an empty string
// when it can.  This repeats the checks done by the native table generator so
// the report can point at rules that would fail there.
std::string native_unsupported_reason(const phase &ph, const rule &r)
{
    auto items = r.value.pattern.describe();
    if(items.empty() || items[0].type != 't')
        return "pattern does not start with a literal token";

    bool allow_string = r.action_name == "action_print_char_string";
    for(auto &i : items)
    {
        if(i.type == 'a')
            return "uses %a captures";
        if(i.type == 's' && !allow_string)
            return "uses %s captures";
        if(i.type == 't' && i.value == "TOK_END")
            return "matches the TOK_END sentinel";
    }

    if(ph.name == "main" && (r.value.pattern.source_text() ==
                                 "TOK_CJUMP %l:from TOK_JUMP %l:to %L:end" ||
                             r.value.pattern.source_text() ==
                                 "TOK_CNJUMP %l:from TOK_JUMP %l:to %L:end"))
        return "native matcher cannot encode this label guard";

    std::map<std::string, int> slots;
    int slot_count = 0;
    for(auto &i : items)
        if(i.type != 't' && !i.name.empty() && slots.find(i.name) == slots.end())
            slots[i.name] = slot_count++;
    if(slot_count > 8)
        return "more than eight capture slots";

    int pattern_bytes = 0;
    for(auto &i : items)
    {
        switch(i.type)
        {
        case 't':
        case 'w':
        case 'W':
        case 'v':
            pattern_bytes += 1;
            break;
        case 'l':
            pattern_bytes += slots[i.name] < 3 ? 1 : 2;
            break;
        case 'c':
        case 'b':
        case 'B':
        case 'L':
        case 's':
            pattern_bytes += 2;
            break;
        case 'e':
            pattern_bytes += 3;
            break;
        default:
            break;
        }
    }

    int replacement_bytes = 0;
    if(!r.value.action)
        for(auto &i : r.value.replacement)
            replacement_bytes += i.capture ? 2 : 1;

    int total_bytes = pattern_bytes + replacement_bytes +
                      (r.value.condition ? 2 : 0) + (r.value.action ? 2 : 0) +
                      (ph.name == "main" ? 0 : 1);
    if(total_bytes > 31)
        return "rule does not fit in 31 bytes";

    if(r.value.action &&
       !has_label(mc_action_labels,
                  sizeof(mc_action_labels) / sizeof(mc_action_labels[0]),
                  r.action_name))
        return "unknown native action '" + r.action_name + "'";
    if(r.value.condition &&
       (r.guard_name.empty() ||
        !has_label(mc_guard_labels,
                   sizeof(mc_guard_labels) / sizeof(mc_guard_labels[0]),
                   r.guard_name)))
        return r.guard_name.empty() ? "guard has no native handler"
                                    : "unknown native guard '" + r.guard_name + "'";
    return std::string();
}
} // namespace

peephole_dsl::optimize_result
peephole_dsl::optimize(program &rules, const optimize_options &options)
{
    optimize_result result;
    if(!rules.loaded)
    {
        if(options.report)
            result.report = "Peephole rule analysis: no rules loaded\n";
        return result;
    }

    // The analysis is currently report-only.  It does not modify the rules.
    for(auto &ph : rules.phases)
        result.rules += ph.rules.size();
    if(!options.report)
        return result;

    std::ostringstream out;
    out << "Peephole rule analysis (" << (options.mc ? "MC" : "bytecode")
        << " variant)\n";
    out << "  rules: " << result.rules << "\n";

    // Exact duplicate rules: same phase, pattern, replacement and guard.
    std::vector<std::pair<const rule *, const rule *>> duplicates;
    for(auto &ph : rules.phases)
    {
        std::map<std::string, const rule *> first;
        for(auto &r : ph.rules)
        {
            auto key = semantic_key(ph, r);
            auto it = first.find(key);
            if(it == first.end())
                first.emplace(std::move(key), &r);
            else
                duplicates.emplace_back(&r, it->second);
        }
    }
    result.exact_duplicates = duplicates.size();

    // Rules with the same pattern but different guards or replacements.
    struct pattern_group
    {
        std::string pattern;
        std::vector<const rule *> rules;
    };
    std::vector<pattern_group> pattern_groups;
    for(auto &ph : rules.phases)
    {
        std::map<std::string, size_t> index;
        for(auto &r : ph.rules)
        {
            auto key = pattern_key(ph, r);
            auto it = index.find(key);
            if(it == index.end())
            {
                index.emplace(std::move(key), pattern_groups.size());
                pattern_groups.push_back({r.value.pattern.source_text(), {&r}});
            }
            else
                pattern_groups[it->second].rules.push_back(&r);
        }
    }
    std::vector<pattern_group *> different_groups;
    for(auto &g : pattern_groups)
    {
        if(g.rules.size() < 2)
            continue;
        std::set<std::string> variants;
        for(auto *r : g.rules)
            variants.insert(replacement_key(*r) + '\x1f' + guard_key(*r));
        if(variants.size() > 1)
        {
            result.same_pattern_groups++;
            different_groups.push_back(&g);
        }
    }

    // Rules made unreachable by an earlier unconditional rule with the same
    // pattern and replacement.  Rules are tried in order, so the later rule
    // cannot run.  Require the same native support to avoid claiming that a
    // native rule is shadowed by a host-only rule.
    std::vector<std::pair<const rule *, const rule *>> shadowed;
    for(auto &ph : rules.phases)
    {
        for(size_t j = 0; j < ph.rules.size(); j++)
        {
            auto &later = ph.rules[j];
            for(size_t k = 0; k < j; k++)
            {
                auto &earlier = ph.rules[k];
                if(earlier.native_supported != later.native_supported)
                    continue;
                if(!guard_key(earlier).empty())
                    continue;
                if(earlier.value.pattern.source_text() !=
                   later.value.pattern.source_text())
                    continue;
                if(replacement_key(earlier) != replacement_key(later))
                    continue;
                if(semantic_key(ph, earlier) == semantic_key(ph, later))
                    continue; // reported as an exact duplicate
                shadowed.emplace_back(&later, &earlier);
                break;
            }
        }
    }
    result.shadowed = shadowed.size();

    // Rules that only exist in the current compiler variant.
    std::vector<const rule *> target_only;
    std::string target_error;
    if(options.other_files && !options.other_files->empty() &&
       options.search_path)
    {
        program other;
        if(load(*options.other_files, *options.search_path, !options.mc, other,
                target_error) &&
           other.loaded)
        {
            std::map<std::string, int> other_rules;
            for(auto &ph : other.phases)
                for(auto &r : ph.rules)
                    other_rules[semantic_key(ph, r)]++;
            for(auto &ph : rules.phases)
            {
                for(auto &r : ph.rules)
                {
                    auto key = semantic_key(ph, r);
                    auto it = other_rules.find(key);
                    if(it != other_rules.end() && it->second > 0)
                        it->second--;
                    else
                        target_only.push_back(&r);
                }
            }
        }
        else
            target_error =
                target_error.empty() ? "cannot load other variant" : target_error;
    }
    result.target_only = target_only.size();

    // Rules that are selected for the native table but cannot be encoded.
    std::vector<std::pair<const rule *, std::string>> unsupported;
    for(auto &ph : rules.phases)
        for(auto &r : ph.rules)
        {
            if(!r.native_supported)
                continue;
            auto reason = native_unsupported_reason(ph, r);
            if(!reason.empty())
                unsupported.emplace_back(&r, std::move(reason));
        }
    result.native_unsupported = unsupported.size();

    out << "  exact duplicate rules: " << result.exact_duplicates << "\n";
    out << "  same-pattern groups with different guards/actions: "
        << result.same_pattern_groups << "\n";
    out << "  shadowed rules: " << result.shadowed << "\n";
    out << "  target-only rules: " << result.target_only << "\n";
    out << "  native-unsupported rules without native no: "
        << result.native_unsupported << "\n";

    out << "\nExact duplicate rules:\n";
    if(duplicates.empty())
        out << "  (none)\n";
    for(auto &d : duplicates)
        out << "  " << location(*d.first) << ": duplicate of "
            << location(*d.second) << ": " << describe_rule(*d.first) << "\n";

    out << "\nSame pattern with different guards/actions:\n";
    if(different_groups.empty())
        out << "  (none)\n";
    for(auto *g : different_groups)
    {
        out << "  " << g->pattern << "\n";
        for(auto *r : g->rules)
            out << "    " << location(*r) << ": " << describe_rule(*r) << "\n";
    }

    out << "\nShadowed rules:\n";
    if(shadowed.empty())
        out << "  (none)\n";
    for(auto &s : shadowed)
        out << "  " << location(*s.first) << ": shadowed by " << location(*s.second)
            << ": " << describe_rule(*s.first) << "\n";

    out << "\nTarget-only rules (not in the " << (options.mc ? "bytecode" : "MC")
        << " variant):\n";
    if(target_only.empty())
        out << "  (none)\n";
    for(auto *r : target_only)
        out << "  " << location(*r) << ": " << describe_rule(*r) << "\n";
    if(!target_error.empty())
        out << "  (other variant unavailable: " << target_error << ")\n";

    out << "\nNative-unsupported rules without native no:\n";
    if(unsupported.empty())
        out << "  (none)\n";
    for(auto &u : unsupported)
        out << "  " << location(*u.first) << ": " << u.second << ": "
            << describe_rule(*u.first) << "\n";

    result.report = out.str();
    return result;
}
