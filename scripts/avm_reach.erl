%% avm_reach: which of the block packages' modules the application reaches, for build_ex.sh.
%%   erl -noshell -pa <dir> -run avm_reach main <beam dir> <package source>...
%% The roots are the modules of <beam dir> not compiled from one of the package sources (the application's, the
%% runtime backend's, hw_kernels, elixir-hls' runtime modules, the packages' .erl NIF stubs); a package module is
%% reached when a root, or a module reached, imports it or holds its name as an atom (apply/3, a module in a term).
%% Prints the package modules not reached, one a line: the board never runs them (circuits in the FPGA, the
%% EHLS.Blocks descriptions the build reads on the host).
-module(avm_reach).
-export([main/1]).

main([Dir | Sources]) ->
    Files = filelib:wildcard(filename:join(Dir, "*.beam")),
    Mods = maps:from_list([{list_to_atom(filename:basename(F, ".beam")), F} || F <- Files]),
    Pkg = sets:from_list([filename:absname(S) || S <- Sources]),
    IsPkg = fun(M) ->
        {ok, {_, [{compile_info, Info}]}} = beam_lib:chunks(maps:get(M, Mods), [compile_info]),
        case proplists:get_value(source, Info) of
            undefined -> false;
            Source -> sets:is_element(filename:absname(Source), Pkg)
        end
    end,
    Refs = fun(M) ->
        {ok, {_, [{imports, I}, {atoms, A}]}} = beam_lib:chunks(maps:get(M, Mods), [imports, atoms]),
        [X || {X, _, _} <- I] ++ [X || {_, X} <- A]
    end,
    {Packaged, Roots} = lists:partition(IsPkg, maps:keys(Mods)),
    Reached = walk(Roots, Refs, Mods, #{}),
    [io:format("~s~n", [M]) || M <- lists:sort(Packaged), not maps:is_key(M, Reached)],
    halt().

walk([], _Refs, _Mods, Seen) -> Seen;
walk([M | T], Refs, Mods, Seen) ->
    case maps:is_key(M, Seen) orelse not maps:is_key(M, Mods) of
        true -> walk(T, Refs, Mods, Seen);
        false -> walk(Refs(M) ++ T, Refs, Mods, Seen#{M => true})
    end.
