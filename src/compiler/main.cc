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
 * with this program.  If not, see <http://www.gnu.org/licenses/>
 */

// main.cc: Main compiler file

#include "compile.h"
#include "mc-codegen.h"
#include "mc-tokens.h"
#include "os.h"
#include "peephole.h"
#include "target.h"
#include <fstream>
#include <iostream>
#include <tuple>
#include <vector>

static int show_version()
{
    std::cerr << "FastBasic " VERSION " - (c) 2026 dmsc\n";
    return 0;
}

static int show_help()
{
    show_version();
    std::cerr << "Usage: fastbasic [options] <input.bas> [<file.asm>...]\n"
                 "\n"
                 "Options:\n"
                 " -d\t\tenable parser debug options (only useful to debug parser)\n"
                 " -n\t\tdon't run the optimizer (implies -bc)\n"
                 " -prof\t\tshow token usage statistics\n"
                 " -s:<name>\tplace code into given segment\n"
                 " -t:<target>\tselect compiler target ('atari-fp', 'atari-int', etc.)\n"
                 " -l\t\twrite a long BASIC listing of the parsed source\n"
                 " -l:<extension>\tspecify the extension of the BASIC listing\n"
                 " -ls:<num>\twrite a shortened/abbreviated BASIC listing with num columns\n"
                 " -mc\t\tcompile to machine code (default for XEX and cartridge targets)\n"
                 " -bc\t\tcompile to bytecode instead of machine code\n"
                 " -mc-check\tverify MC operand table against the token stream\n"
                 " -syntax-path:<path>\tpath to syntax files\n"
                 " -peephole-path:<path>\tpath to peephole rule files\n"
                 " -peephole-report:<file>\twrite a peephole rule analysis report\n"
                 " -target-path:<path>\tpath to target files\n"
                 " -mc-dump-peephole:<file>\tdump MC peephole tables for the Atari compiler\n"
                 " -mc-dump-rules:<file>\tdump MC peephole rules as assembly tables\n"
                 " -mc-dump-ir:<file>\tdump post-peephole MC token stream\n"
                 " -mc-dump-ir-ops:<file>\tdump MC tokens and operands\n"
                 " -mc-dump-tokens:<file>\tdump MC token enum for the Atari compiler\n"
                 " -mc-token-def:<file>\tdump canonical MC token metadata for the code generator\n"
                 " -mc-codegen:<file>\tread the MC code generator DSL\n"
                 " -mc-codegen-asm:<file>\twrite generated MC codegen assembly\n"
                 " -mc-codegen-h:<file>\twrite generated MC codegen C++ header\n"
                 " -c\t\tonly compile to assembler, don't produce binary\n"
                 " -keep\t\tkeep intermediate files on compilation\n"
                 " -g\t\tsave listing and label files after compilation\n"
                 " -C:<name>\tselect linker config file name\n"
                 " -S:<addr>\tselect binary starting address\n"
                 " -X:<opt>\tpass option to the assembler\n"
                 " -DL:<sym=val>\tdefine linker symbol with given value\n"
                 " -o <name>\tselect output file name\n"
                 " -v\t\tshow version and exit\n"
                 " -h\t\tshow this help\n"
                 "\n"
                 "You can pass multiple basic, assembly and object files to be linked "
                 "together\n";
    return 0;
}

static int show_error(std::string msg)
{
    std::cerr << "fastbasic: " << msg << "\n";
    return 1;
}

static std::string to_lower(std::string in)
{
    auto ret = in;
    for(auto &c: ret)
        c = std::tolower(c);
    return ret;
}

// Parse path list into a vector of strings
static std::vector<std::string> parse_path_list(const std::string &str)
{
    std::vector<std::string> ret;
    size_t pos = 0;
    while(1)
    {
        auto nxt = str.find(':', pos);
        if(nxt == str.npos)
        {
            ret.emplace_back(str.substr(pos));
            return ret;
        }
        ret.emplace_back(str.substr(pos, nxt - pos));
        pos = nxt + 1;
    }
}

int main(int argc, char **argv)
{
    // OS specific initializations
    os::init(argv[0]);

    // Default folders for target and syntax files
    auto syntax_folder = os::get_search_path("syntax");
    auto peephole_folder = os::get_search_path("peephole");
    auto target_folder = os::get_search_path("");
    std::vector<std::string> args(argv + 1, argv + argc);
    std::string out_name;
    std::string exe_name;
    bool got_outname = false, one_step = false, next_is_output = false;
    bool mc_requested = false;
    bool keep_temps = false, do_listing = false;
    std::string target_name = "default";
    std::string cfg_file_def;
    std::string listing_ext = ".list";
    std::string peephole_report_file;
    std::string dump_peephole_file;
    std::string dump_tokens_file;
    std::string dump_token_def_file;
    std::string codegen_file, codegen_asm_file, codegen_h_file;
    std::string dump_rules_file;
    compiler comp;
    mc_codegen_table mc_codegen;
    std::vector<std::string> link_opts;
    std::vector<std::string> asm_opts = {"-g"};
    // BAS files, compile INPUT(BAS) to OUTPUT(ASM)
    std::vector<std::tuple<std::string, std::string>> bas_files;
    // ASM files, assemble INPUT(ASM) to OUTPUT(OBJ) producing a listing
    std::vector<std::tuple<std::string, std::string>> asm_files;
    // OBJ files, link INPUT(OBJ) to output executable
    std::vector<std::string> link_files;
    // Temporary files to remove
    std::vector<std::string> temp_files;

    // Process command line options
    for(auto &arg : args)
    {
        // Process delayed options
        if(next_is_output)
        {
            out_name = arg;
            if(exe_name.empty())
                exe_name = out_name;
            next_is_output = false;
            continue;
        }
        // Get possible file extension:
        auto lext = os::get_extension_lower(arg);
        // Process options
        if(arg == "-d")
            comp.do_debug = true;
        else if(arg == "-n")
        {
            comp.optimize = false;
            comp.mc = false;
        }
        else if(arg == "-prof")
            comp.show_stats = true;
        else if(arg == "-v")
            return show_version();
        else if(arg == "-c")
        {
            one_step = true;
        }
        else if(arg == "-l")
            comp.show_text = true;
        else if(arg.rfind("-l:", 0) == 0 || arg.rfind("-l=", 0) == 0)
        {
            std::string ext = arg.substr(3);
            if(!ext.size() || to_lower(ext) == "bas")
                return show_error("invalid BASIC listing extension");
            comp.show_text = true;
            listing_ext = "." + arg.substr(3);
        }
        else if(arg == "-ls")
        {
            comp.show_text = true;
            comp.short_text = 120;
        }
        else if(arg.rfind("-ls:", 0) == 0 || arg.rfind("-ls=", 0) == 0)
        {
            size_t pos = 0;
            int len = -1;
            try {
                len = std::stoi(arg.substr(4), &pos, 0);
            }
            catch(...) { }
            if(pos != arg.size() - 4 || len < 1 || len > 256)
                return show_error("'-ls' option needs line length from 1 to 256");
            comp.show_text = true;
            comp.short_text = len;
        }
        else if(arg == "-h")
            return show_help();
        else if(arg == "-keep")
        {
            keep_temps = true;
            do_listing = true;
        }
        else if(arg == "-mc-check")
        {
            comp.mc_check = true;
            one_step = true;
        }
        else if(arg == "-mc")
        {
            comp.mc = true;
            mc_requested = true;
        }
        else if(arg == "-bc")
        {
            comp.mc = false;
        }
        else if(arg.rfind("-peephole-report:", 0) == 0 ||
                arg.rfind("-peephole-report=", 0) == 0)
        {
            peephole_report_file = arg.substr(17);
        }
        else if(arg.rfind("-mc-dump-peephole:", 0) == 0 ||
                arg.rfind("-mc-dump-peephole=", 0) == 0)
        {
            dump_peephole_file = arg.substr(18);
        }
        else if(arg.rfind("-mc-dump-tokens:", 0) == 0 ||
                arg.rfind("-mc-dump-tokens=", 0) == 0)
        {
            dump_tokens_file = arg.substr(16);
        }
        else if(arg.rfind("-mc-token-def:", 0) == 0 ||
                arg.rfind("-mc-token-def=", 0) == 0)
        {
            dump_token_def_file = arg.substr(14);
        }
        else if(arg.rfind("-mc-codegen:", 0) == 0 ||
                arg.rfind("-mc-codegen=", 0) == 0)
        {
            codegen_file = arg.substr(12);
        }
        else if(arg.rfind("-mc-codegen-asm:", 0) == 0 ||
                arg.rfind("-mc-codegen-asm=", 0) == 0)
        {
            codegen_asm_file = arg.substr(16);
        }
        else if(arg.rfind("-mc-codegen-h:", 0) == 0 ||
                arg.rfind("-mc-codegen-h=", 0) == 0)
        {
            codegen_h_file = arg.substr(14);
        }
        else if(arg.rfind("-mc-dump-rules:", 0) == 0 ||
                arg.rfind("-mc-dump-rules=", 0) == 0)
        {
            dump_rules_file = arg.substr(15);
        }
        else if(arg.rfind("-mc-dump-ir:", 0) == 0 ||
                arg.rfind("-mc-dump-ir=", 0) == 0)
        {
            comp.mc = true;
            comp.mc_dump_ir_file = arg.substr(12);
        }
        else if(arg.rfind("-mc-dump-ir-ops:", 0) == 0 ||
                arg.rfind("-mc-dump-ir-ops=", 0) == 0)
        {
            comp.mc = true;
            comp.mc_dump_ir_ops_file = arg.substr(16);
        }
        else if(arg == "-g")
            do_listing = true;
        else if(arg.empty())
            return show_error("invalid argument, try -h for help");
        else if(arg.rfind("-o", 0) == 0)
        {
            if(got_outname)
                return show_error("multiple '-o' option for the same file");
            got_outname = true;
            if(arg.size() > 2)
            {
                out_name = arg.substr(2);
                if(exe_name.empty())
                    exe_name = out_name;
            }
            else
                next_is_output = true;
        }
        else if(arg.rfind("-s:", 0) == 0 || arg.rfind("-s=", 0) == 0)
        {
            auto seg = arg.substr(3);
            if(!seg.size() || (seg.find('"') != std::string::npos))
                return show_error("invalid segment name");
            comp.segname = seg;
        }
        else if(arg.rfind("-t:", 0) == 0 || arg.rfind("-t=", 0) == 0)
        {
            auto tgt = arg.substr(3);
            if(!tgt.size() || (tgt.find('"') != std::string::npos))
                return show_error("invalid compiler target name");
            target_name = tgt;
        }
        else if(arg.rfind("-C:", 0) == 0 || arg.rfind("-C=", 0) == 0)
        {
            cfg_file_def = arg.substr(3);
        }
        else if(arg.rfind("-X:", 0) == 0 || arg.rfind("-X=", 0) == 0)
        {
            asm_opts.push_back(arg.substr(3));
        }
        else if(arg.rfind("-S:", 0) == 0 || arg.rfind("-S=", 0) == 0)
        {
            link_opts.push_back("--start-addr");
            link_opts.push_back(arg.substr(3));
        }
        else if(arg.rfind("-DL:", 0) == 0 || arg.rfind("-DL=", 0) == 0)
        {
            link_opts.push_back("--define");
            link_opts.push_back(arg.substr(4));
        }
        else if(arg.rfind("-syntax-path:", 0) == 0 || arg.rfind("-syntax-path=", 0) == 0)
        {
            syntax_folder = parse_path_list(arg.substr(13));
        }
        else if(arg.rfind("-peephole-path:", 0) == 0 || arg.rfind("-peephole-path=", 0) == 0)
        {
            peephole_folder = parse_path_list(arg.substr(15));
        }
        else if(arg.rfind("-target-path:", 0) == 0 || arg.rfind("-target-path=", 0) == 0)
        {
            target_folder = parse_path_list(arg.substr(13));
        }
        else if(arg[0] == '-')
            return show_error("invalid option '" + arg + "', try -h for help");
        else if(lext == "o" || lext == "obj")
        {
            // An object file, pass to the linker
            link_files.push_back(arg);
        }
        else if(lext == "s" || lext == "asm")
        {
            // An assembly file, pass to the assembler and linker
            std::string obj_name = os::add_extension(arg, ".o");
            if(got_outname)
            {
                obj_name = os::add_extension(out_name, ".o");
                got_outname = false;
            }

            asm_files.emplace_back(arg, obj_name);
            if(!one_step)
                link_files.push_back(obj_name);
        }
        else
        {
            // Other files are assumed to be BASIC sources
            std::string asm_name = os::add_extension(arg, ".asm");
            std::string obj_name = os::add_extension(arg, ".o");
            if(got_outname)
            {
                asm_name = os::add_extension(out_name, ".asm");
                obj_name = os::add_extension(out_name, ".o");
                got_outname = false;
            }

            bas_files.emplace_back(arg, asm_name);
            if(!one_step)
            {
                asm_files.emplace_back(asm_name, obj_name);
                link_files.push_back(obj_name);
            }
        }
    }
    if(mc_requested && !comp.optimize)
        return show_error("machine code generation needs peephole optimization enabled");

    // Read the target before any dump: the token IDs come from its syntax.
    target tgt;
    try
    {
        tgt.load(target_folder, syntax_folder, peephole_folder, target_name,
                 comp.mc || comp.mc_check, !peephole_report_file.empty());
        if(tgt.peepholes().loaded)
            set_peephole_program(&tgt.peepholes());
    }
    catch(std::exception &e)
    {
        std::cerr << e.what() << "\n";
        return 1;
    }
    if(!peephole_report_file.empty())
    {
        std::ofstream out(peephole_report_file);
        if(!out)
            return show_error("can't write peephole report '" +
                              peephole_report_file + "'");
        out << tgt.peephole_report();
    }
    if(!dump_peephole_file.empty())
        return dump_mc_peephole(dump_peephole_file, tgt.sl());
    if(!dump_tokens_file.empty())
        return dump_mc_tokens(dump_tokens_file, tgt.sl());
    if(!dump_token_def_file.empty())
        return dump_mc_token_def(dump_token_def_file, tgt.sl());
    if(!codegen_file.empty() &&
       (!codegen_asm_file.empty() || !codegen_h_file.empty()))
    {
        if(codegen_asm_file.empty() || codegen_h_file.empty())
            return show_error("'-mc-codegen' needs -mc-codegen-asm and -mc-codegen-h");
        return dump_mc_codegen(codegen_file, codegen_asm_file, codegen_h_file,
                               tgt.sl());
    }
    if(comp.mc)
    {
        std::string codegen_path = codegen_file;
        if(codegen_path.empty())
        {
            codegen_path = os::search_path(target_folder, "mc-codegen.def");
            if(codegen_path.empty())
                codegen_path = "compiler/mc-codegen.def";
        }
        std::string error;
        if(!mc_codegen.load(codegen_path, tgt.sl(), error))
            return show_error("cannot load MC code generator '" + codegen_path +
                              "': " + error);
        comp.mc_codegen = &mc_codegen;
    }
    if(!dump_rules_file.empty())
        return dump_mc_rules(dump_rules_file, tgt.sl());
    if(!bas_files.size() && !asm_files.size() && !link_files.size())
        return show_error("missing input file name");
    if(next_is_output)
        return show_error("option '-o' must supply a file name");

    std::string lib_name = os::compiler_path(tgt.lib());
    std::string cfg_file =
        cfg_file_def.size() ? cfg_file_def : os::compiler_path(tgt.cfg());
    if(comp.mc)
    {
        if(tgt.lib_mc().empty())
            return show_error("target has no MC runtime; use -bc for bytecode");
        lib_name = os::compiler_path(tgt.lib_mc());
        if(cfg_file_def.empty())
        {
            if(tgt.cfg_mc().empty())
                return show_error("target has no MC linker configuration");
            cfg_file = os::compiler_path(tgt.cfg_mc());
        }
        asm_opts.push_back("-D");
        asm_opts.push_back("FB_MC");
    }
    asm_opts.insert(asm_opts.end(), tgt.ca65_args().begin(), tgt.ca65_args().end());

    // Guess final exe file name
    if(link_files.size() && exe_name.empty())
        exe_name = os::add_extension(link_files[0], tgt.bin_ext());

    for(auto &f : bas_files)
    {
        auto bas_name = std::get<0>(f), asm_name = std::get<1>(f);
        auto listing_name = os::add_extension(bas_name, listing_ext);
        std::cerr << "BAS compile '" << bas_name << "' to '" << asm_name << "'\n";
        if(comp.show_text)
            std::cerr <<"    with " << (comp.short_text ? "minimized" : "expanded")
                      << " listing to '" << listing_name << "'\n";
        auto e = comp.compile_file(bas_name, asm_name, tgt.sl(), listing_name);
        if(e)
            return e;
        if(!one_step)
            temp_files.push_back(asm_name);
    }
    for(auto &f : asm_files)
    {
        auto asm_name = std::get<0>(f), obj_name = std::get<1>(f);
        auto lst_name = os::add_extension(obj_name, ".lst");

        std::cerr << "ASM assemble '" << asm_name << "' to '" << obj_name << "'\n";
        std::vector<std::string> args{
            "ca65", "-I",    os::compiler_path("asminc"), "-o", obj_name};
        if(do_listing)
            args.insert(args.end(), {"-l",   lst_name});
        for(auto &o : asm_opts)
            args.push_back(o);
        args.push_back(asm_name);
        auto e = os::prog_exec("ca65", args);
        if(e)
            return show_error("can't assemble file\n");
        if(!one_step)
            temp_files.push_back(obj_name);
    }
    if(link_files.size())
    {
        //$LD65" -C "$CFGFILE" "$@" -o "$XEX" -Ln "$LBL" "$FB.lib"
        std::cerr << "LINK " << exe_name << "\n";
        std::vector<std::string> args{"ld65",
                                      "-C",
                                      cfg_file,
                                      "-o",
                                      exe_name};
        if(do_listing)
            args.insert(args.end(), {"-Ln", os::add_extension(exe_name, ".lbl")});
        for(auto &l : link_opts)
            args.push_back(l);
        for(auto &f : link_files)
            args.push_back(f);
        args.push_back(lib_name);
        auto e = os::prog_exec("ld65", args);
        if(e)
            return show_error("can't assemble file\n");
    }
    // Remove all intermediate files
    if(!keep_temps)
        for(auto &name: temp_files)
            os::remove_file(name);

    return 0;
}
