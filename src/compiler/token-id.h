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

// token-id.h: Host numeric token IDs for the FOR core.
//
// This is the host-only subset used by the FOR analysis/rewrite.  The Atari
// compiler will use the generated MC token enum; the name<->ID conversion
// stays at the ir_editor/token_builder boundary.
#pragma once
#include <cstdint>
#include <map>
#include <string>

enum class TokenId : uint8_t
{
    Unknown = 0,
    Tok0,
    Tok1,
    TokByte,
    TokNum,
    TokPush,
    TokPush0,
    TokPush1,
    TokPushByte,
    TokPushNum,
    TokPushVarLoad,
    TokVarLoad,
    TokVarAddr,
    TokVarStore,
    TokVarStore0,
    TokVarUsed,
    TokForVar,
    TokFor,
    TokForNext,
    TokForExit,
    TokCnJump,
    TokCJump,
    TokAddVarStore,
    TokSubVarStore,
    TokIncVar,
    TokDecVar,
    TokJump,
    TokDim,
    TokVarSaddr,
    TokCall,
    TokEnd,
    TokRet,
    TokCret,
    TokCnret,
    TokCretZ,
    TokCnretZ,
    TokCmpGtV,
    TokCmpGtW,
    TokCmpLtV,
    TokCmpLtW,
    TokVarForCmpV,
    TokVarForCmpW,
    TokBranchNv0,
    TokBranchNv1
};

inline const char *token_name(TokenId id)
{
    switch(id)
    {
    case TokenId::Tok0:
        return "TOK_0";
    case TokenId::Tok1:
        return "TOK_1";
    case TokenId::TokByte:
        return "TOK_BYTE";
    case TokenId::TokNum:
        return "TOK_NUM";
    case TokenId::TokPush:
        return "TOK_PUSH";
    case TokenId::TokPush0:
        return "TOK_PUSH_0";
    case TokenId::TokPush1:
        return "TOK_PUSH_1";
    case TokenId::TokPushByte:
        return "TOK_PUSH_BYTE";
    case TokenId::TokPushNum:
        return "TOK_PUSH_NUM";
    case TokenId::TokPushVarLoad:
        return "TOK_PUSH_VAR_LOAD";
    case TokenId::TokVarLoad:
        return "TOK_VAR_LOAD";
    case TokenId::TokVarAddr:
        return "TOK_VAR_ADDR";
    case TokenId::TokVarStore:
        return "TOK_VAR_STORE";
    case TokenId::TokVarStore0:
        return "TOK_VAR_STORE_0";
    case TokenId::TokVarUsed:
        return "TOK_VAR_USED";
    case TokenId::TokForVar:
        return "TOK_FOR_VAR";
    case TokenId::TokFor:
        return "TOK_FOR";
    case TokenId::TokForNext:
        return "TOK_FOR_NEXT";
    case TokenId::TokForExit:
        return "TOK_FOR_EXIT";
    case TokenId::TokCnJump:
        return "TOK_CNJUMP";
    case TokenId::TokCJump:
        return "TOK_CJUMP";
    case TokenId::TokAddVarStore:
        return "TOK_ADD_VAR_STORE";
    case TokenId::TokSubVarStore:
        return "TOK_SUB_VAR_STORE";
    case TokenId::TokIncVar:
        return "TOK_INCVAR";
    case TokenId::TokDecVar:
        return "TOK_DECVAR";
    case TokenId::TokJump:
        return "TOK_JUMP";
    case TokenId::TokDim:
        return "TOK_DIM";
    case TokenId::TokVarSaddr:
        return "TOK_VAR_SADDR";
    case TokenId::TokCall:
        return "TOK_CALL";
    case TokenId::TokEnd:
        return "TOK_END";
    case TokenId::TokRet:
        return "TOK_RET";
    case TokenId::TokCret:
        return "TOK_CRET";
    case TokenId::TokCnret:
        return "TOK_CNRET";
    case TokenId::TokCretZ:
        return "TOK_CRET_Z";
    case TokenId::TokCnretZ:
        return "TOK_CNRET_Z";
    case TokenId::TokCmpGtV:
        return "TOK_CMP_GT_V";
    case TokenId::TokCmpGtW:
        return "TOK_CMP_GT_W";
    case TokenId::TokCmpLtV:
        return "TOK_CMP_LT_V";
    case TokenId::TokCmpLtW:
        return "TOK_CMP_LT_W";
    case TokenId::TokVarForCmpV:
        return "TOK_VAR_FOR_CMP_V";
    case TokenId::TokVarForCmpW:
        return "TOK_VAR_FOR_CMP_W";
    case TokenId::TokBranchNv0:
        return "TOK_BRANCH_NV0";
    case TokenId::TokBranchNv1:
        return "TOK_BRANCH_NV1";
    case TokenId::Unknown:
        break;
    }
    return "";
}

inline TokenId token_id(const std::string &name)
{
    static const std::map<std::string, TokenId> ids = {
        {"TOK_0", TokenId::Tok0},
        {"TOK_1", TokenId::Tok1},
        {"TOK_BYTE", TokenId::TokByte},
        {"TOK_NUM", TokenId::TokNum},
        {"TOK_PUSH", TokenId::TokPush},
        {"TOK_PUSH_0", TokenId::TokPush0},
        {"TOK_PUSH_1", TokenId::TokPush1},
        {"TOK_PUSH_BYTE", TokenId::TokPushByte},
        {"TOK_PUSH_NUM", TokenId::TokPushNum},
        {"TOK_PUSH_VAR_LOAD", TokenId::TokPushVarLoad},
        {"TOK_VAR_LOAD", TokenId::TokVarLoad},
        {"TOK_VAR_ADDR", TokenId::TokVarAddr},
        {"TOK_VAR_STORE", TokenId::TokVarStore},
        {"TOK_VAR_STORE_0", TokenId::TokVarStore0},
        {"TOK_VAR_USED", TokenId::TokVarUsed},
        {"TOK_FOR_VAR", TokenId::TokForVar},
        {"TOK_FOR", TokenId::TokFor},
        {"TOK_FOR_NEXT", TokenId::TokForNext},
        {"TOK_FOR_EXIT", TokenId::TokForExit},
        {"TOK_CNJUMP", TokenId::TokCnJump},
        {"TOK_CJUMP", TokenId::TokCJump},
        {"TOK_ADD_VAR_STORE", TokenId::TokAddVarStore},
        {"TOK_SUB_VAR_STORE", TokenId::TokSubVarStore},
        {"TOK_INCVAR", TokenId::TokIncVar},
        {"TOK_DECVAR", TokenId::TokDecVar},
        {"TOK_JUMP", TokenId::TokJump},
        {"TOK_DIM", TokenId::TokDim},
        {"TOK_VAR_SADDR", TokenId::TokVarSaddr},
        {"TOK_CALL", TokenId::TokCall},
        {"TOK_END", TokenId::TokEnd},
        {"TOK_RET", TokenId::TokRet},
        {"TOK_CRET", TokenId::TokCret},
        {"TOK_CNRET", TokenId::TokCnret},
        {"TOK_CRET_Z", TokenId::TokCretZ},
        {"TOK_CNRET_Z", TokenId::TokCnretZ},
        {"TOK_CMP_GT_V", TokenId::TokCmpGtV},
        {"TOK_CMP_GT_W", TokenId::TokCmpGtW},
        {"TOK_CMP_LT_V", TokenId::TokCmpLtV},
        {"TOK_CMP_LT_W", TokenId::TokCmpLtW},
        {"TOK_VAR_FOR_CMP_V", TokenId::TokVarForCmpV},
        {"TOK_VAR_FOR_CMP_W", TokenId::TokVarForCmpW},
        {"TOK_BRANCH_NV0", TokenId::TokBranchNv0},
        {"TOK_BRANCH_NV1", TokenId::TokBranchNv1},
    };
    auto it = ids.find(name);
    return it == ids.end() ? TokenId::Unknown : it->second;
}
