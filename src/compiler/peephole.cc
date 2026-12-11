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

static std::vector<peep_rule> make_common_peephole_rules(bool mc)
{
    auto cmp_repl = [mc](const char *op) {
        return std::string("TOK_BYTE_PEEK $b ") +
               (mc ? "TOK_PUSH TOK_VAR_LOAD" : "TOK_PUSH_VAR_LOAD") +
               " $x " + op;
    };
    return {
        {"TOK_NUM %w:x TOK_NEG",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", -m.word("x"));
            }},
        {"TOK_NUM %w:x TOK_USHL",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", 2 * m.word("x"));
            }},
        {"TOK_NUM %w:x TOK_SHL8",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", 256 * m.word("x"));
            }},
        {"TOK_PUSH TOK_NUM %w:x TOK_MUL", "TOK_SHL8",
            [](const peep_match &m) { return m.word("x") == 256; }},
        {"TOK_PUSH TOK_NUM %w:x TOK_MUL", "TOK_USHL TOK_USHL",
            [](const peep_match &m) { return m.word("x") == 4; }},
        {"TOK_PUSH TOK_NUM %w:x TOK_MUL", "TOK_USHL",
            [](const peep_match &m) { return m.word("x") == 2; }},
        {"TOK_PUSH TOK_NUM %w:x TOK_MUL", "",
            [](const peep_match &m) { return m.word("x") == 1; }},
        {"TOK_PUSH TOK_NUM %w:x TOK_DIV", "",
            [](const peep_match &m) { return m.word("x") == 1; }},
        {"TOK_PUSH TOK_NUM %w:x TOK_ADD", "",
            [](const peep_match &m) { return m.word("x") == 0; }},
        {"TOK_PUSH TOK_NUM %w:x TOK_SUB", "",
            [](const peep_match &m) { return m.word("x") == 0; }},
        {"TOK_PUSH TOK_NUM %w:x TOK_NEQ", "TOK_COMP_0",
            [](const peep_match &m) { return m.word("x") == 0; }},
        {"TOK_PUSH TOK_NUM %w:x TOK_EQ", "TOK_COMP_0 TOK_L_NOT",
            [](const peep_match &m) { return m.word("x") == 0; }},
        {"TOK_NUM %w:x TOK_ADD_VAR %v:v",
                       "TOK_VAR_LOAD $v",
                       [](const peep_match &m) { return m.word("x") == 0; }},
        {"TOK_NUM %w:x TOK_PUSH TOK_NUM %w:y TOK_ADD",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", m.word("x") + m.word("y"));
            }},
        {"TOK_NUM %w:x TOK_PUSH TOK_NUM %w:y TOK_SUB",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", m.word("x") - m.word("y"));
            }},
        // Memory and I/O.
        {"TOK_NUM %w:x TOK_VAR_STORE %v:v",
                       "TOK_VAR_STORE_0 $v",
                       [](const peep_match &m) { return m.word("x") == 0; }},
        {"TOK_VAR_ADDR %v:v TOK_SADDR TOK_GET TOK_DPOKE",
                       "TOK_GET TOK_VAR_STORE $v"},
        {"TOK_VAR_ADDR %v:v TOK_SADDR TOK_GETKEY TOK_DPOKE",
                       "TOK_GETKEY TOK_VAR_STORE $v"},
        {"TOK_VAR_ADDR %v:v TOK_SADDR TOK_INPUT_STR TOK_VAL TOK_DPOKE",
                       "TOK_INPUT_STR TOK_VAL TOK_VAR_STORE $v"},
        {"TOK_NUM %w:x TOK_PUT",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_BYTE_PUT %b", m.word("x"));
            }},
        {"TOK_BYTE %B:x TOK_PUT", "TOK_BYTE_PUT $x"},
        // A constant byte poke preserves A.  If two consecutive NUM_POKEs use
        // the same low byte, the second value load is redundant.
        {"TOK_NUM %w:x TOK_NUM_POKE %W:a TOK_NUM %w:y TOK_NUM_POKE %W:b",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", m.word("x"));
                b.tok("TOK_NUM_POKE");
                b.raw(m, "a");
                b.tok("TOK_NUM_POKE");
                b.raw(m, "b");
            },
            [](const peep_match &m) {
                return (m.word("x") & 0xFF) == (m.word("y") & 0xFF);
            }},
        // Track PRINT_COLOR and remove redundant color changes.
        {"TOK_NUM %w:x TOK_BYTE_POKE %B:color",
            [](const peep_match &m, peep_builder &b) {
                int x = m.word("x");
                if(x == m.state.print_color)
                    return;
                m.state.print_color = x;
                m.state.color_pending = true;
                b.keep();
            },
            [](const peep_match &m) {
                return m.text("color") == "PRINT_COLOR";
            }},
        // A color change from a non-constant expression is unknown.
        {"TOK_BYTE_POKE %B:color",
            [](const peep_match &m, peep_builder &b) {
                if(m.state.color_pending)
                    m.state.color_pending = false;
                else
                    m.state.print_color = -1;
                b.keep();
            },
            [](const peep_match &m) {
                return m.text("color") == "PRINT_COLOR";
            }},
        {"TOK_NUM %c:x TOK_PEEK",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_BYTE_PEEK %b", m.word("x"));
            }},
        {"TOK_BYTE %B:x TOK_PEEK", "TOK_BYTE_PEEK $x"},
        // Constant-address POKE variants.
        // Constant byte address with an arbitrary value expression.
        {"TOK_NUM %c:a TOK_SADDR %e:value:TOK_POKE TOK_POKE",
            [](const peep_match &m, peep_builder &b) {
                b.raw(m, "value");
                b.write("TOK_BYTE_POKE %b", m.word("a"));
            }},
        // Symbolic byte address with an arbitrary value expression.
        {"TOK_BYTE %B:a TOK_SADDR %e:value:TOK_POKE TOK_POKE",
            [](const peep_match &m, peep_builder &b) {
                b.raw(m, "value");
                b.write("TOK_BYTE_POKE $a", m);
            }},
        // Constant word address with an arbitrary value expression.
        {"TOK_NUM %W:a TOK_SADDR %e:value:TOK_POKE TOK_POKE",
            [](const peep_match &m, peep_builder &b) {
                b.raw(m, "value");
                b.write("TOK_NUM_POKE $a", m);
            }},
        // Constant arithmetic operations.
        {"TOK_NUM %w:x TOK_PUSH TOK_NUM %w:y TOK_MUL",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", m.word("x") * m.word("y"));
            }},
        {"TOK_NUM %w:x TOK_PUSH TOK_NUM %w:y TOK_DIV",
            [](const peep_match &m, peep_builder &b) {
                int y = m.word("y");
                int v = y ? m.word("x") / y : (m.word("x") < 0 ? 1 : -1);
                b.write("TOK_NUM %w", v);
            }},
        {"TOK_NUM %w:x TOK_PUSH TOK_NUM %w:y TOK_MOD",
            [](const peep_match &m, peep_builder &b) {
                int y = m.word("y");
                int v = y ? m.word("x") % y : m.word("x");
                b.write("TOK_NUM %w", v);
            }},
        {"TOK_NUM %w:x TOK_PUSH TOK_NUM %w:y TOK_BIT_AND",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", m.word("x") & m.word("y"));
            }},
        {"TOK_NUM %w:x TOK_PUSH TOK_NUM %w:y TOK_BIT_OR",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", m.word("x") | m.word("y"));
            }},
        {"TOK_NUM %w:x TOK_PUSH TOK_NUM %w:y TOK_BIT_EXOR",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", m.word("x") ^ m.word("y"));
            }},
        // Variable updates.
        {"TOK_PUSH TOK_VAR_LOAD %v:x TOK_ADD",
                       "TOK_ADD_VAR $x"},
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_NUM %w:y TOK_ADD",
                       "TOK_NUM $y:w TOK_ADD_VAR $x"},
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_VAR_LOAD %v:y TOK_ADD",
                       "TOK_VAR_LOAD $x TOK_USHL",
                       [](const peep_match &m) { return m.varn("x") == m.varn("y"); }},
        // The accumulator already holds the variable: VAR_STORE (and
        // VAR_STORE_0) preserve AX.  Note that PUSH does *not* preserve A.
        {"TOK_VAR_STORE %v:x TOK_VAR_LOAD %v:y",
                       "TOK_VAR_STORE $x",
                       [](const peep_match &m) { return m.varn("x") == m.varn("y"); }},
        {"TOK_VAR_STORE_0 %v:x TOK_VAR_LOAD %v:y",
                       "TOK_VAR_STORE_0 $x",
                       [](const peep_match &m) { return m.varn("x") == m.varn("y"); }},
        {"TOK_NUM %w:one TOK_ADD_VAR %v:x TOK_VAR_STORE %v:y",
                       "TOK_INCVAR $x",
                       [](const peep_match &m) {
                           return m.word("one") == 1 && m.varn("x") == m.varn("y");
                       }},
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_NUM %w:one TOK_SUB "
                       "TOK_VAR_STORE %v:y",
                       "TOK_DECVAR $x",
                       [](const peep_match &m) {
                           return m.word("one") == 1 && m.varn("x") == m.varn("y");
                       }},
        {"TOK_VAR_ADDR %v:x TOK_INC", "TOK_INCVAR $x"},
        {"TOK_SADDR TOK_INC", "TOK_INC"},
        {"TOK_VAR_ADDR %v:x TOK_DEC", "TOK_DECVAR $x"},
        {"TOK_SADDR TOK_DEC", "TOK_DEC"},
        // Boolean and branch simplifications.
        {"TOK_L_NOT TOK_L_NOT", "TOK_COMP_0"},
        {"TOK_EQ TOK_L_NOT", "TOK_NEQ"},
        {"TOK_NEQ TOK_L_NOT", "TOK_EQ"},
        {"TOK_CALL %l:target TOK_RET", "TOK_JUMP $target"},
        {"TOK_L_NOT TOK_CJUMP", "TOK_CNJUMP"},
        // De Morgan: NOT A AND B  ->  NOT (A OR NOT B).
        // The RHS must be a plain variable comparison: this guarantees the
        // PUSH after L_NOT is the AND left-operand push, not, for example, a
        // call-argument or arithmetic push inside the left expression.
        {"TOK_L_NOT TOK_PUSH TOK_VAR_LOAD %v:r1 TOK_PUSH TOK_VAR_LOAD %v:r2 "
         "TOK_EQ TOK_L_AND TOK_CJUMP %l:target",
            "TOK_PUSH TOK_VAR_LOAD $r1 TOK_PUSH TOK_VAR_LOAD $r2 "
            "TOK_NEQ TOK_L_OR TOK_CNJUMP $target"},
        {"TOK_L_NOT TOK_PUSH TOK_VAR_LOAD %v:r1 TOK_PUSH TOK_VAR_LOAD %v:r2 "
         "TOK_NEQ TOK_L_AND TOK_CJUMP %l:target",
            "TOK_PUSH TOK_VAR_LOAD $r1 TOK_PUSH TOK_VAR_LOAD $r2 "
            "TOK_EQ TOK_L_OR TOK_CNJUMP $target"},
        {"TOK_CJUMP %l:from TOK_JUMP %l:to %L:end",
                       "TOK_CNJUMP $to $end",
                       [](const peep_match &m) {
                           return m.text("from") == m.text("end");
                       }},
        {"TOK_CJUMP %l:from TOK_RET %L:end",
                       "TOK_CNRET $end",
                       [](const peep_match &m) {
                           return m.text("from") == m.text("end");
                       }},
        {"TOK_CJUMP %l:from TOK_NUM %w:v TOK_RET %L:end",
                       "TOK_CNRET $end",
                       [](const peep_match &m) {
                           return m.word("v") == 0 && m.text("from") == m.text("end");
                       }},
        {"TOK_CNJUMP %l:from TOK_JUMP %l:to %L:end",
                       "TOK_CJUMP $to $end",
                       [](const peep_match &m) {
                           return m.text("from") == m.text("end");
                       }},
        {"TOK_CNJUMP %l:from TOK_RET %L:end",
                       "TOK_CRET $end",
                       [](const peep_match &m) {
                           return m.text("from") == m.text("end");
                       }},
        {"TOK_CNJUMP %l:from TOK_NUM %w:v TOK_RET %L:end",
                       "TOK_CRET $end",
                       [](const peep_match &m) {
                           return m.word("v") == 0 && m.text("from") == m.text("end");
                       }},
        {"TOK_NUM %w:x TOK_COMP_0",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", m.word("x") ? 1 : 0);
            }},
        {"TOK_NUM %w:x TOK_CNJUMP %l:target",
            [](const peep_match &m, peep_builder &b) {
                if(m.word("x"))
                {
                    b.write("TOK_JUMP $target", m);
                }
            }},
        {"TOK_NUM %w:x TOK_CJUMP %l:target",
            [](const peep_match &m, peep_builder &b) {
                if(!m.word("x"))
                {
                    b.write("TOK_JUMP $target", m);
                }
            }},
        // Transform multiple subtractions to addition:
        //   PUSH a SUB PUSH b SUB  ->  PUSH a PUSH b ADD SUB
        {"TOK_PUSH TOK_VAR_LOAD %v:a TOK_SUB TOK_PUSH TOK_VAR_LOAD %v:b TOK_SUB",
            "TOK_PUSH TOK_VAR_LOAD $a TOK_PUSH TOK_VAR_LOAD $b TOK_ADD TOK_SUB"},
        {"TOK_PUSH TOK_VAR_LOAD %v:a TOK_SUB TOK_PUSH TOK_NUM %w:b TOK_SUB",
            "TOK_PUSH TOK_VAR_LOAD $a TOK_PUSH TOK_NUM $b TOK_ADD TOK_SUB"},
        {"TOK_PUSH TOK_NUM %w:a TOK_SUB TOK_PUSH TOK_VAR_LOAD %v:b TOK_SUB",
            "TOK_PUSH TOK_NUM $a TOK_PUSH TOK_VAR_LOAD $b TOK_ADD TOK_SUB"},
        {"TOK_PUSH TOK_NUM %w:a TOK_SUB TOK_PUSH TOK_NUM %w:b TOK_SUB",
            "TOK_PUSH TOK_NUM $a TOK_PUSH TOK_NUM $b TOK_ADD TOK_SUB"},
        // (A - B) + C  ->  (A + C) - B: adding the constant to A first folds
        // the separate PUSH/CONST/ADD into one NUM+ADD_VAR.
        {"TOK_VAR_LOAD %v:a TOK_PUSH TOK_VAR_LOAD %v:b TOK_SUB "
         "TOK_PUSH TOK_NUM %w:c TOK_ADD",
            "TOK_NUM $c TOK_ADD_VAR $a TOK_PUSH TOK_VAR_LOAD $b TOK_SUB"},
        // (A + B) + C  ->  (C + A) + B
        {"TOK_VAR_LOAD %v:x TOK_ADD_VAR %v:a TOK_PUSH TOK_NUM %w:c TOK_ADD",
            "TOK_NUM $c TOK_ADD_VAR $x TOK_ADD_VAR $a"},
        // VAR + VAR * 2  ->  VAR * 2 + VAR
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_VAR_LOAD %v:y TOK_USHL TOK_ADD",
            "TOK_VAR_LOAD $y TOK_USHL TOK_ADD_VAR $x"},
        // Array indexing: ARR(VAR + X) with a word index.
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_NUM %w:n TOK_ADD_VAR %v:y TOK_USHL TOK_ADD",
            "TOK_NUM $n TOK_ADD_VAR $y TOK_USHL TOK_ADD_VAR $x"},
        // Compare a variable with a constant byte read, reversing the
        // comparison.  Bytecode fuses the push into PUSH_VAR_LOAD; MC keeps
        // the expanded PUSH+VAR_LOAD because it has no fused template.
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_BYTE_PEEK %B:b TOK_LT",
            cmp_repl("TOK_GT")},
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_BYTE_PEEK %B:b TOK_GT",
            cmp_repl("TOK_LT")},
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_BYTE_PEEK %B:b TOK_EQ",
            cmp_repl("TOK_EQ")},
        {"TOK_VAR_LOAD %v:x TOK_PUSH TOK_BYTE_PEEK %B:b TOK_NEQ",
            cmp_repl("TOK_NEQ")},
        // VAR = VAR +/- 1 through the address/DPOKE sequence.
        {"TOK_VAR_ADDR %v:x TOK_SADDR TOK_VAR_LOAD %v:y TOK_PUSH TOK_NUM %w:one "
         "TOK_ADD TOK_DPOKE",
            "TOK_INCVAR $x",
            [](const peep_match &m) {
                return m.word("one") == 1 && m.varn("x") == m.varn("y");
            }},
        {"TOK_VAR_ADDR %v:x TOK_SADDR TOK_VAR_LOAD %v:y TOK_PUSH TOK_NUM %w:one "
         "TOK_SUB TOK_DPOKE",
            "TOK_DECVAR $x",
            [](const peep_match &m) {
                return m.word("one") == 1 && m.varn("x") == m.varn("y");
            }},
        // Boolean results already normalized by COMP_0 need no second test.
        {"TOK_NEQ TOK_COMP_0", "TOK_NEQ"},
        {"TOK_L_AND TOK_COMP_0", "TOK_L_AND"},
        {"TOK_L_OR TOK_COMP_0", "TOK_L_OR"},
        {"TOK_L_NOT TOK_COMP_0", "TOK_L_NOT"},
        {"TOK_COMP_0 TOK_COMP_0", "TOK_COMP_0"},
        {"TOK_EQ TOK_COMP_0", "TOK_EQ"},
        {"TOK_LT TOK_COMP_0", "TOK_LT"},
        {"TOK_GT TOK_COMP_0", "TOK_GT"},
        // NOT (A > x)  ==  A <= x  ->  A < x+1
        {"TOK_NUM %w:x TOK_GT TOK_L_NOT",
            [](const peep_match &m, peep_builder &b) {
                int x = m.word("x");
                if(x == 32637)
                    b.write("TOK_NUM %w TOK_BIT_OR TOK_COMP_0", 1);
                else
                    b.write("TOK_NUM %w TOK_LT", (x + 1) & 0xFFFF);
            }},
        // STRING[i, n>255] -> STRING[i, 255]
        {"TOK_NUM %w:x TOK_STR_IDX",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w TOK_STR_IDX", 255);
            },
            [](const peep_match &m) { return m.word("x") > 255; }},
        // NOT (A < x)  ==  A >= x  ->  A > x-1
        {"TOK_NUM %w:x TOK_LT TOK_L_NOT",
            [](const peep_match &m, peep_builder &b) {
                int x = m.word("x");
                if(x == -32768)
                    b.write("TOK_NUM %w TOK_BIT_OR TOK_COMP_0", 1);
                else
                    b.write("TOK_NUM %w TOK_GT", (x - 1) & 0xFFFF);
            }},
        // JUMP to the immediately following label.
        {"TOK_JUMP %l:target %L:label",
            "$label",
            [](const peep_match &m) {
                return m.text("target") == m.text("label");
            }},
        // Drop one dead item after an unconditional JUMP.
        {"TOK_JUMP %l:target %a:dead",
            "TOK_JUMP $target",
            [](const peep_match &m) { return !m.is_label("dead"); }},
        // Drop dead code after RET or END.
        {"TOK_RET %a:dead", "TOK_RET",
            [](const peep_match &m) { return !m.is_label("dead"); }},
        {"TOK_END %a:dead", "TOK_END",
            [](const peep_match &m) { return !m.is_label("dead"); }},
        // PRINT CHR$(X) is the same as PUT X.
        {"TOK_CHR TOK_PRINT_STR", "TOK_PUT"},
        // Join a constant string with a known-color PUT.
        {"TOK_CSTRING %s:s TOK_PRINT_STR TOK_NUM %w:x TOK_PUT",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_CSTRING %s TOK_PRINT_STR",
                        m.text("s") + char(m.word("x") ^ m.state.print_color));
            },
            [](const peep_match &m) {
                return m.text("s").size() < 255 && m.state.print_color >= 0;
            }},
        {"TOK_CSTRING %s:s TOK_PRINT_STR TOK_BYTE_PUT %a:x",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_CSTRING %s TOK_PRINT_STR",
                        m.text("s") + char(m.word("x") ^ m.state.print_color));
            },
            [](const peep_match &m) {
                return m.numeric("x") && m.text("s").size() < 255 &&
                       m.state.print_color >= 0;
            }},
        // Join two adjacent constant strings.
        {"TOK_CSTRING %s:s1 TOK_PRINT_STR TOK_CSTRING %s:s2 TOK_PRINT_STR",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_CSTRING %s TOK_PRINT_STR",
                        m.text("s1") + m.text("s2"));
            },
            [](const peep_match &m) {
                return m.text("s1").size() + m.text("s2").size() < 256;
            }},
    };
}

// Peephole rules that only apply to the machine-code target.
static std::vector<peep_rule> make_mc_peephole_rules()
{
    return {
        // FOR stores its initial value through the address left by
        // VAR_SADDR:
        //     VAR_ADDR v ; SADDR ; PUSH ; <expr> ; DPOKE
        // The PUSH is the loop-variable address kept on the stack for
        // FOR/FOR_NEXT.  In MC, the value is already in AX, so store it
        // directly instead of the larger, slower indirect DPOKE:
        //     VAR_ADDR v ; PUSH ; <expr> ; VAR_STORE v
        {"TOK_VAR_ADDR %v:v TOK_SADDR TOK_PUSH %e:init:TOK_DPOKE TOK_DPOKE",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_FOR_VAR $v", m);
                b.write("TOK_VAR_ADDR $v", m);
                b.tok("TOK_PUSH");
                b.raw(m, "init");
                b.write("TOK_VAR_STORE $v", m);
            }},
        // ADD_VAR leaves its result in AX via pha/pla.  When the next token
        // immediately stores AX to tmp1 or saddr, the low byte can be stored
        // as soon as it is computed:
        //     add; pha; ...; tax; pla; sta tmp1; stx tmp1+1
        // becomes:
        //     add; sta tmp1; ...; sta tmp1+1
        // X is dead in PEEK/DPEEK/INC/DEC/SADDR, so the final tax is not
        // needed.
        {"TOK_ADD_VAR %v:v TOK_PEEK", "TOK_ADD_VAR_PEEK $v"},
        {"TOK_ADD_VAR %v:v TOK_DPEEK", "TOK_ADD_VAR_DPEEK $v"},
        {"TOK_ADD_VAR %v:v TOK_INC", "TOK_ADD_VAR_INC $v"},
        {"TOK_ADD_VAR %v:v TOK_DEC", "TOK_ADD_VAR_DEC $v"},
        {"TOK_ADD_VAR %v:v TOK_SADDR", "TOK_ADD_VAR_SADDR $v"},
        // Signed comparison with a constant followed by a branch.  The left
        // operand is already in AX; skip the push/pop and the 0/1 result.
        // GT leaves N xor V = 1 when true; LT leaves N xor V = 0 when true.
        {"TOK_PUSH TOK_NUM %W:c TOK_GT TOK_CJUMP %l:t",
         "TOK_CMP_GT_W $c TOK_BRANCH_NV0 $t"},
        {"TOK_PUSH TOK_NUM %W:c TOK_GT TOK_CNJUMP %l:t",
         "TOK_CMP_GT_W $c TOK_BRANCH_NV1 $t"},
        {"TOK_PUSH TOK_NUM %W:c TOK_LT TOK_CJUMP %l:t",
         "TOK_CMP_LT_W $c TOK_BRANCH_NV1 $t"},
        {"TOK_PUSH TOK_NUM %W:c TOK_LT TOK_CNJUMP %l:t",
         "TOK_CMP_LT_W $c TOK_BRANCH_NV0 $t"},
        // Equality against a byte constant followed by a branch.
        {"TOK_PUSH TOK_NUM %w:c TOK_EQ TOK_CJUMP %l:t",
         "TOK_CJUMP_EQ_BYTE $c $t",
         [](const peep_match &m) {
             return m.word("c") >= 0 && m.word("c") <= 255;
         }},
        {"TOK_PUSH TOK_NUM %w:c TOK_NEQ TOK_CJUMP %l:t",
         "TOK_CJUMP_NE_BYTE $c $t",
         [](const peep_match &m) {
             return m.word("c") >= 0 && m.word("c") <= 255;
         }},
        // Variable comparison followed by a branch.
        {"TOK_PUSH TOK_VAR_LOAD %v:v TOK_GT TOK_CJUMP %l:t",
         "TOK_CMP_GT_V $v TOK_BRANCH_NV0 $t"},
        {"TOK_PUSH TOK_VAR_LOAD %v:v TOK_GT TOK_CNJUMP %l:t",
         "TOK_CMP_GT_V $v TOK_BRANCH_NV1 $t"},
        {"TOK_PUSH TOK_VAR_LOAD %v:v TOK_LT TOK_CJUMP %l:t",
         "TOK_CMP_LT_V $v TOK_BRANCH_NV1 $t"},
        {"TOK_PUSH TOK_VAR_LOAD %v:v TOK_LT TOK_CNJUMP %l:t",
         "TOK_CMP_LT_V $v TOK_BRANCH_NV0 $t"},
        {"TOK_PUSH TOK_VAR_LOAD %v:v TOK_EQ TOK_CJUMP %l:t",
         "TOK_CJUMP_EQ_V $v $t"},
        {"TOK_PUSH TOK_VAR_LOAD %v:v TOK_NEQ TOK_CJUMP %l:t",
         "TOK_CJUMP_NE_V $v $t"},
        // Direct variable subtraction: the left operand is already in AX.
        {"TOK_PUSH TOK_VAR_LOAD %v:v TOK_SUB", "TOK_SUB_VAR $v"},
        {"TOK_ADD_VAR %v:v TOK_VAR_STORE %v:w", "TOK_ADD_VAR_STORE $v $w"},
        {"TOK_SUB_VAR %v:v TOK_VAR_STORE %v:w", "TOK_SUB_VAR_STORE $v $w"},
        // PEEK and ADD_VAR_PEEK leave X = 0, so COMP_0 only needs to test A.
        {"TOK_PEEK TOK_COMP_0", "TOK_PEEK TOK_COMP_0_BYTE"},
        {"TOK_ADD_VAR_PEEK %v:v TOK_COMP_0",
         "TOK_ADD_VAR_PEEK $v TOK_COMP_0_BYTE"},
        {"TOK_BYTE_PEEK %B:b TOK_COMP_0",
         "TOK_BYTE_PEEK $b TOK_COMP_0_BYTE"},
        // COMP_0 followed by a branch: test AX directly.
        // Form the conditional return before the generic branch fusion, so
        // the common CJUMP/CNJUMP + RET rules remain available for branches
        // that are not preceded by COMP_0.
        {"TOK_COMP_0 TOK_CJUMP %l:t TOK_RET %L:end",
            "TOK_COMP_0 TOK_CNRET $end",
            [](const peep_match &m) {
                return m.text("t") == m.text("end");
            }},
        {"TOK_COMP_0 TOK_CJUMP %l:t TOK_NUM %w:v TOK_RET %L:end",
            [](const peep_match &, peep_builder &b) { b.keep(); },
            [](const peep_match &m) {
                return m.word("v") == 0 && m.text("t") == m.text("end");
            }},
        {"TOK_COMP_0 TOK_CJUMP %l:t", "TOK_CJUMP_Z $t"},
        {"TOK_COMP_0 TOK_CNJUMP %l:t", "TOK_CJUMP_NZ $t"},
        {"TOK_COMP_0_BYTE TOK_CJUMP %l:t", "TOK_CJUMP_BYTE_Z $t"},
        {"TOK_COMP_0_BYTE TOK_CNJUMP %l:t", "TOK_CJUMP_BYTE_NZ $t"},
        {"TOK_COMP_0 TOK_CRET", "TOK_CRET_Z"},
        {"TOK_COMP_0 TOK_CNRET", "TOK_CNRET_Z"},
        // Direct constant addition: the left operand is already in AX.
        {"TOK_PUSH TOK_NUM %W:c TOK_ADD", "TOK_ADD_CONST $c"},
        // A - c == A + (65536 - c).  This lets ADD_CONST handle subtraction.
        {"TOK_NUM %w:x TOK_SUB",
            [](const peep_match &m, peep_builder &b) {
                b.write("TOK_NUM %w", (0x10000 - m.word("x")) & 0xFFFF);
                b.tok("TOK_ADD");
            },
            [](const peep_match &m) { return m.word("x") != 0; }},
    };
}

// MC pre-pass: the common VAR_STORE/VAR_LOAD removal means the stored value
// is still live in AX.  Insert a no-code marker between the producer and the
// store so later peepholes do not clobber AX.
static std::vector<peep_rule> make_mc_pre_rules(bool mc)
{
    if(!mc)
        return {};
    return {
        {"TOK_VAR_STORE %v:x TOK_VAR_LOAD %v:y",
         "TOK_VAR_USED $x TOK_VAR_STORE $x",
         [](const peep_match &m) { return m.varn("x") == m.varn("y"); }},
    };
}

static std::vector<peep_rule> make_peephole_rules(bool mc)
{
    auto rules = make_common_peephole_rules(mc);
    if(mc)
    {
        auto mc_rules = make_mc_peephole_rules();
        rules.insert(rules.end(), mc_rules.begin(), mc_rules.end());
    }
    return rules;
}

static std::vector<peep_rule> make_expand_number_rules()
{
    return {
        {"TOK_BYTE %b:x", "TOK_NUM $x:w"},
        {"TOK_1", "TOK_NUM #1"},
        {"TOK_0", "TOK_NUM #0"},
    };
}

static std::vector<peep_rule> make_shorten_number_rules(bool mc)
{
    std::vector<peep_rule> rules = {
        {"TOK_NUM %w:x", "TOK_0",
            [](const peep_match &m) { return m.word("x") == 0; }},
        {"TOK_NUM %w:x", "TOK_1",
            [](const peep_match &m) { return m.word("x") == 1; }},
    };
    // TOK_1 + TOK_NEG is smaller in bytecode, but in MC it expands to the
    // full NEG template.  Keep the word constant instead.
    if(!mc)
        rules.push_back({"TOK_NUM %w:x", "TOK_1 TOK_NEG",
            [](const peep_match &m) { return m.word("x") == -1; }});
    rules.push_back({"TOK_NUM %w:x",
        [](const peep_match &m, peep_builder &b) {
            b.write("TOK_BYTE %b", m.word("x"));
        },
        [](const peep_match &m) {
            return 0 == (m.word("x") & ~0xFF);
        }});
    return rules;
}

static std::vector<peep_rule> make_expand_push_rules()
{
    return {
        {"TOK_PUSH_BYTE", "TOK_PUSH TOK_BYTE"},
        {"TOK_PUSH_NUM", "TOK_PUSH TOK_NUM"},
        {"TOK_PUSH_1", "TOK_PUSH TOK_1"},
        {"TOK_VAR_SADDR %v:x", "TOK_VAR_ADDR $x TOK_SADDR"},
    };
}

static std::vector<peep_rule> make_fold_push_rules(bool mc)
{
    // Bytecode saves a token by folding PUSH+op into one token.  MC expands
    // the operation anyway, so the combined tokens only cost template space.
    // Keep the byte-constant comparison fusions: they replace a push/compare
    // sequence with the smaller EQ_BYTE template.
    if(mc)
        return {
            {"TOK_PUSH TOK_BYTE %b:x TOK_EQ", "TOK_EQ_BYTE $x"},
            {"TOK_PUSH TOK_BYTE %b:x TOK_NEQ TOK_CRET",
                           "TOK_EQ_BYTE $x TOK_CNRET"},
        };
    return {
        {"TOK_PUSH TOK_BYTE", "TOK_PUSH_BYTE"},
        {"TOK_PUSH TOK_NUM", "TOK_PUSH_NUM"},
        {"TOK_PUSH TOK_1", "TOK_PUSH_1"},
        {"TOK_PUSH TOK_0", "TOK_PUSH_0"},
        {"TOK_PUSH TOK_VAR_LOAD", "TOK_PUSH_VAR_LOAD"},
        // Fuse a byte constant compared with EQ into a single token.
        {"TOK_PUSH_BYTE %b:x TOK_EQ", "TOK_EQ_BYTE $x"},
        // NEQ+CRET returns when equal, so use EQ_BYTE+CNRET instead.
        {"TOK_PUSH_BYTE %b:x TOK_NEQ TOK_CRET",
                       "TOK_EQ_BYTE $x TOK_CNRET"},
    };
}

static std::vector<peep_rule> make_fold_saddr_rules()
{
    return {
        {"TOK_VAR_ADDR %v:x TOK_SADDR", "TOK_VAR_SADDR $x"},
    };
}

static bool can_retarget(const peep_match &m)
{
    auto it = m.state.tgt.find(m.text("target"));
    return it != m.state.tgt.end() && it->second != m.text("target");
}

static void retarget(const peep_match &m, peep_builder &b,
                     const char *jump, const char *ret)
{
    auto it = m.state.tgt.find(m.text("target"));
    if(it == m.state.tgt.end())
        return;
    if(it->second == "__TOK_RET__")
        b.tok(ret);
    else
    {
        b.tok(jump);
        b.symbol(it->second);
    }
}

static std::vector<peep_rule> make_label_target_rules()
{
    return {
        {"TOK_JUMP %l:target",
            [](const peep_match &m, peep_builder &b) {
                retarget(m, b, "TOK_JUMP", "TOK_RET");
            },
            can_retarget},
        {"TOK_CJUMP %l:target",
            [](const peep_match &m, peep_builder &b) {
                retarget(m, b, "TOK_CJUMP", "TOK_CRET");
            },
            can_retarget},
        {"TOK_CNJUMP %l:target",
            [](const peep_match &m, peep_builder &b) {
                retarget(m, b, "TOK_CNJUMP", "TOK_CNRET");
            },
            can_retarget},
    };
}

static std::vector<peep_rule> make_print_char_rules()
{
    return {
        {"TOK_NUM %w:x TOK_BYTE_POKE %B:color",
            [](const peep_match &m, peep_builder &b) {
                m.state.print_color = m.word("x");
                m.state.color_pending = true;
                b.keep();
            },
            [](const peep_match &m) {
                return m.text("color") == "PRINT_COLOR";
            }},
        {"TOK_BYTE_POKE %B:color",
            [](const peep_match &m, peep_builder &b) {
                if(m.state.color_pending)
                    m.state.color_pending = false;
                else
                    m.state.print_color = -1;
                b.keep();
            },
            [](const peep_match &m) {
                return m.text("color") == "PRINT_COLOR";
            }},
        {"TOK_CSTRING %s:s TOK_PRINT_STR",
            [](const peep_match &m, peep_builder &b) {
                for(char c : m.text("s"))
                    b.write("TOK_BYTE_PUT %b", c ^ m.state.print_color);
            },
            [](const peep_match &m) {
                return m.text("s").size() < 3 && m.state.print_color >= 0;
            }},
    };
}

static std::vector<peep_rule> make_iochn_rules()
{
    return {
        {"TOK_CALL",
            [](const peep_match &m, peep_builder &b) {
                m.state.ioch = 0;
                m.state.ioch_pending = false;
                b.keep();
            }},
        {"TOK_NUM %w:x TOK_IOCHN",
            [](const peep_match &m, peep_builder &b) {
                int x = m.word("x");
                if(x == m.state.ioch)
                    return;
                m.state.ioch = x;
                m.state.ioch_pending = true;
                b.keep();
            }},
        {"TOK_IOCHN",
            [](const peep_match &m, peep_builder &b) {
                if(m.state.ioch_pending)
                    m.state.ioch_pending = false;
                else
                    m.state.ioch = -1;
                b.keep();
            }},
    };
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
        : code(code), rules("main", make_peephole_rules(mc)),
          mc_pre_rules("mc-pre", make_mc_pre_rules(mc)),
          expand_push_rules("expand-push", make_expand_push_rules()),
          expand_rules("expand-number", make_expand_number_rules()),
          shorten_rules("shorten-number", make_shorten_number_rules(mc)),
          fold_push_rules("fold-push", make_fold_push_rules(mc)),
          fold_saddr_rules("fold-saddr", make_fold_saddr_rules()),
          label_target_rules("label-target", make_label_target_rules()),
          print_char_rules("print-char", make_print_char_rules()),
          iochn_rules("iochn", make_iochn_rules())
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
    MC_MATCH_B_ANY,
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
    case 'b': return cap == 'b' || cap == 'B';
    case 'v': return cap == 'v';
    case 's': return cap == 's';
    case 'f': return false;
    default: return false;
    }
}
} // namespace

// Emit the MC peephole rules as assembly tables for the Atari matcher.
// This intentionally mirrors the pattern/replacement construction in
// dump_mc_peephole(); keep the two paths in sync when rules change.
// Rules the native matcher cannot execute.  Unsupported captures are omitted
// from the generated table, as are the branch-to-jump rules that need a
// label-0 == label-2 guard not implemented by the 6502 dispatcher.
static bool mc_native_rule_unsupported(const std::string &phase,
                                       size_t rule_index,
                                       const peep_rule &rule)
{
    for(auto &i : rule.pattern.describe())
        if(i.type == 'a' ||
           (i.type == 's' && !(phase == "print-char" && rule_index == 2)))
            return true;
    if(phase == "main")
    {
        const auto &text = rule.pattern.source_text();
        if(text == "TOK_CJUMP %l:from TOK_JUMP %l:to %L:end" ||
           text == "TOK_CNJUMP %l:from TOK_JUMP %l:to %L:end")
            return true;
    }
    return false;
}

int dump_mc_rules(const std::string &outfile, const syntax::sm_list &sl)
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

    std::vector<peep_rules> phases;
    phases.emplace_back("expand-push", make_expand_push_rules());
    phases.emplace_back("expand-number", make_expand_number_rules());
    phases.emplace_back("mc-pre", make_mc_pre_rules(true));
    phases.emplace_back("label-target", make_label_target_rules());
    phases.emplace_back("iochn", make_iochn_rules());
    phases.emplace_back("main", make_peephole_rules(true));
    phases.emplace_back("print-char", make_print_char_rules());
    phases.emplace_back("shorten-number", make_shorten_number_rules(true));
    phases.emplace_back("fold-push", make_fold_push_rules(true));
    phases.emplace_back("fold-saddr", make_fold_saddr_rules());

    struct asm_rule
    {
        int first;
        int phase;
        bool main;
        int action_id;
        int guard_id;
        std::vector<int> pattern;
        std::vector<int> replacement;
        std::string comment;
    };
    std::vector<asm_rule> rules;
    size_t host_rule = 0;
    int phase_number = 0;

    for(auto &phase : phases)
    {
        size_t rule_index = 0;
        for(auto &rule : phase.rule_list())
        {
            auto items = rule.pattern.describe();
            std::map<std::string, int> slots;
            int slot_count = 0;
            for(auto &i : items)
                if(i.type != 't' && !i.name.empty() &&
                   slots.find(i.name) == slots.end())
                    slots[i.name] = slot_count++;

            // Omit rules the native matcher can never execute.  Keeping them
            // would only add pattern/pointer bytes to the compiler.
            if(mc_native_rule_unsupported(phase.phase_name(), rule_index,
                                          rule))
            {
                host_rule++;
                rule_index++;
                continue;
            }

            // The 6502 matcher relies on the final TOK_END sentinel remaining
            // a token item.  A supported rule must not consume or rewrite it.
            for(auto &i : items)
                if(i.type == 't' && i.value == "TOK_END")
                {
                    std::cerr << "mc-dump-rules: " << phase.phase_name()
                              << " rule " << rule_index
                              << " cannot match the TOK_END sentinel: "
                              << rule.pattern.source_text() << "\n";
                    return 1;
                }

            bool has_action = (bool)rule.action;
            bool has_guard = (bool)rule.condition;
            if(host_rule >= (size_t)mc_host_rule_count)
            {
                std::cerr << "mc-dump-rules: host rule count changed\n";
                return 1;
            }
            int action_id = mc_host_action_id[host_rule];
            int guard_id = mc_host_guard_id[host_rule];
            if((action_id >= 0) != has_action ||
               (guard_id >= 0) != has_guard)
            {
                std::cerr << "mc-dump-rules: handler map does not match "
                          << phase.phase_name() << " rule " << rule_index
                          << ": " << rule.pattern.source_text() << "\n";
                return 1;
            }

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
                case 'B': pattern_bytes.push_back(MC_MATCH_B_ANY); break;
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
                    continue;
                }
                if(i.type != 't')
                    pattern_bytes.push_back(slots[i.name]);
            }
            pattern_bytes.push_back(MC_MATCH_END);

            std::vector<int> replacement_bytes;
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
                            continue;
                        }
                        auto it = slots.find(r.value);
                        if(it == slots.end())
                            continue;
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
                        else
                        {
                            replacement_bytes.push_back(208);
                            replacement_bytes.push_back(it->second);
                        }
                    }
                    else
                    {
                        auto it = token_ids.find(r.value);
                        if(it != token_ids.end())
                            replacement_bytes.push_back(it->second);
                    }
                }
            }

            auto first = token_ids.find(rule.pattern.first());
            if(first == token_ids.end())
            {
                std::cerr << "mc-dump-rules: " << phase.phase_name()
                          << " rule " << rule_index
                          << " must start with a literal token: "
                          << rule.pattern.source_text() << "\n";
                return 1;
            }
            if(pattern_bytes.empty() || pattern_bytes[0] >= 192)
            {
                std::cerr << "mc-dump-rules: rule pattern must start with a "
                             "literal token\n";
                return 1;
            }

            int data_len = (int)pattern_bytes.size() - 1 +
                           (int)replacement_bytes.size();
            int total_len = data_len + (phase_number != 5 ? 1 : 0) +
                            (has_guard ? 2 : 0) + (has_action ? 2 : 0);
            if(total_len > 31)
            {
                std::cerr << "mc-dump-rules: rule too large for native table: "
                          << phase.phase_name() << " rule " << rule_index
                          << " (" << total_len << " bytes)\n";
                return 1;
            }

            std::string comment = rule.pattern.source_text();
            if(has_action)
                comment += " -> action";
            else if(!rule.replacement.empty())
            {
                comment += " ->";
                for(auto &r : rule.replacement)
                {
                    comment += ' ';
                    if(!r.capture)
                        comment += r.value;
                    else if(r.mode == 'n')
                        comment += "#" + r.value;
                    else
                    {
                        comment += '$' + r.value;
                        if(r.mode)
                        {
                            comment += ':';
                            comment += r.mode;
                        }
                    }
                }
            }

            rules.push_back({first->second, phase_number,
                             phase_number == 5, action_id, guard_id,
                             pattern_bytes, replacement_bytes,
                             std::move(comment)});
            host_rule++;
            rule_index++;
        }
        phase_number++;
    }

    if(host_rule != (size_t)mc_host_rule_count)
    {
        std::cerr << "mc-dump-rules: host rule count changed: "
                  << host_rule << "\n";
        return 1;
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
        << "; generated from the host rules; do not edit\n"
        << ".segment \"MCGEN\"\n";
    {
        std::vector<const char *> imported;
        auto add_imports = [&](const char *const *labels, size_t count) {
            for(size_t i = 0; i < count; i++)
                if(std::find(imported.begin(), imported.end(), labels[i]) ==
                   imported.end())
                    imported.push_back(labels[i]);
        };
        add_imports(mc_action_labels,
                    sizeof(mc_action_labels) / sizeof(mc_action_labels[0]));
        add_imports(mc_guard_labels,
                    sizeof(mc_guard_labels) / sizeof(mc_guard_labels[0]));
        for(auto label : imported)
            out << ".import " << label << "\n";
    }
    std::vector<std::pair<int, int>> buckets;
    for(int t = 0; t < token_count; t++)
        if(first_rule[t] >= 0)
            buckets.push_back({t, first_rule[t]});

    out << "mc_rule_count = " << rules.size() << "\n"
        << "mc_phase_count = " << phases.size() << "\n"
        << "mc_rule_bucket_count = " << buckets.size() << "\n";

    out << "mc_rule_buckets:\n";
    for(auto &b : buckets)
        out << "\t.byte " << b.first << ", <mc_rule_" << b.second
            << ", >mc_rule_" << b.second << "\n";
    out << "\t.byte 0, <mc_rule_end, >mc_rule_end\n";

    // Page starts into the sorted bucket table, three bytes per entry.
    int pages = (token_count + 15) / 16;
    out << "mc_rule_page_start:\n\t.byte ";
    size_t bucket_pos = 0;
    for(int p = 0; p <= pages; p++)
    {
        while(bucket_pos < buckets.size() &&
              (buckets[bucket_pos].first >> 4) < p)
            bucket_pos++;
        if(p)
            out << ", ";
        out << (bucket_pos * 3);
    }
    out << "\n";

    for(size_t pos = 0; pos < rule_order.size(); pos++)
    {
        auto &r = rules[rule_order[pos]];
        int data_len = (int)r.pattern.size() - 1 +
                       (int)r.replacement.size();
        int total_len = data_len + (r.main ? 0 : 1) +
                        (r.guard_id >= 0 ? 2 : 0) +
                        (r.action_id >= 0 ? 2 : 0);
        int header = total_len | (r.action_id >= 0 ? 0x20 : 0) |
                     (r.guard_id >= 0 ? 0x40 : 0) |
                     (r.main ? 0x80 : 0);

        out << "mc_rule_" << pos << ":\n\t; " << r.comment
            << "\n\t.byte " << header << "\n";
        if(r.guard_id >= 0)
        {
            const char *label = mc_guard_labels[r.guard_id];
            out << "\t.byte <(" << label << "-1), >(" << label << "-1)\n";
        }
        if(r.action_id >= 0)
        {
            const char *label = mc_action_labels[r.action_id];
            out << "\t.byte <(" << label << "-1), >(" << label << "-1)\n";
        }
        if(!r.main)
            out << "\t.byte " << r.phase << "\n";
        out << "\t.byte ";
        for(size_t j = 1; j < r.pattern.size(); j++)
            out << (j > 1 ? ", " : "") << r.pattern[j];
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

    out << ".export mc_rule_buckets, mc_rule_page_start\n";
    out << ".exportzp mc_rule_count, mc_phase_count, mc_rule_bucket_count\n";
    return 0;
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

    std::vector<peep_rules> phases;
    phases.emplace_back("expand-push", make_expand_push_rules());
    phases.emplace_back("expand-number", make_expand_number_rules());
    phases.emplace_back("mc-pre", make_mc_pre_rules(true));
    phases.emplace_back("label-target", make_label_target_rules());
    phases.emplace_back("iochn", make_iochn_rules());
    phases.emplace_back("main", make_peephole_rules(true));
    phases.emplace_back("print-char", make_print_char_rules());
    phases.emplace_back("shorten-number", make_shorten_number_rules(true));
    phases.emplace_back("fold-push", make_fold_push_rules(true));
    phases.emplace_back("fold-saddr", make_fold_saddr_rules());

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
        << "# phases: " << phases.size() << "\n"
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
    for(auto &phase : phases)
    {
        out << "\n[phase " << phase.phase_name() << "]\n";
        size_t rule_index = 0;
        for(auto &rule : phase.rule_list())
        {
            if(mc_native_rule_unsupported(phase.phase_name(), rule_index,
                                          rule))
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
                                     " in " + phase.phase_name() + ":" +
                                     std::to_string(rule_index));
                    continue;
                }
                auto layout = mc_operand_pattern(items[k].value);
                if(!layout)
                {
                    errors.push_back("missing layout for " +
                                     items[k].value + " in " +
                                     phase.phase_name() + ":" +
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
                                     phase.phase_name() + ":" +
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
                                     phase.phase_name() + ":" +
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
                            phase.phase_name() + ":" +
                            std::to_string(rule_index));
                k += n;
            }

            for(auto &i : items)
                if(i.type == 'e' && token_ids.find(i.value) == token_ids.end())
                    errors.push_back("unknown span terminator " + i.value +
                                     " in " + phase.phase_name() + ":" +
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
                case 'B': pattern_bytes.push_back(MC_MATCH_B_ANY); break;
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
                                     phase.phase_name() + ":" +
                                     std::to_string(rule_index));
                    continue;
                }
                if(i.type != 't' && i.type != 'e')
                    pattern_bytes.push_back(slots[i.name]);
                else if(i.type == 'e')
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
                                " not in pattern in " + phase.phase_name() +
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
                                " in " + phase.phase_name() + ":" +
                                std::to_string(rule_index));
                            continue;
                        }
                        replacement_bytes.push_back(it->second);
                    }
                }
            }

            out << "\n[rule " << phase.phase_name() << ":" << rule_index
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
