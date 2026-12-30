%% avm_reach: which of the block packages' modules the application reaches, for build_ex.sh.
%%   erl -noshell -pa <dir> -run avm_reach main <beam dir> <start module> "<kept modules>" "<optional modules>" <package source>...
%% The roots are the start module, the kept modules (space-separated: those reached only by a name built at run time)
%% and the modules of <beam dir> not compiled from one of the package sources (the application's, the runtime
%% backend's, hw_kernels, elixir-hls' runtime modules, the packages' .erl NIF stubs); a package module is reached
%% when a root, or a module reached, imports it or holds its name as an atom: in its atom table (apply/3) or in a
%% literal term (a module in a list of handlers).
%% An optional module (space-separated: EHLS.Memory, Elixir's Agent) is treated as one of a package, whatever it was compiled from.
%% Prints the package modules not reached, one a line: the board never runs them (circuits in the FPGA, the
%% EHLS.Blocks descriptions the build reads on the host).
-module(avm_reach).
-export([main/1]).

main([Dir, Start, Kept, Optional | Sources]) ->
    Files = filelib:wildcard(filename:join(Dir, "*.beam")),
    Mods = maps:from_list([{list_to_atom(filename:basename(F, ".beam")), F} || F <- Files]),
    Pkg = sets:from_list([filename:absname(S) || S <- Sources]),
    Opt = [list_to_atom(O) || O <- string:lexemes(Optional, " ")],
    IsPkg = fun(M) -> lists:member(M, Opt) orelse begin
        {ok, {_, [{compile_info, Info}]}} = beam_lib:chunks(maps:get(M, Mods), [compile_info]),
        case proplists:get_value(source, Info) of
            undefined -> false;
            Source -> sets:is_element(filename:absname(Source), Pkg)
        end
    end end,
    Refs = fun(M) ->
        F = maps:get(M, Mods),
        {ok, {_, [{imports, I}, {atoms, A}]}} = beam_lib:chunks(F, [imports, atoms]),
        [X || {X, _, _} <- I] ++ [X || {_, X} <- A] ++ literal_atoms(F)
    end,
    {Packaged, Others} = lists:partition(IsPkg, maps:keys(Mods)),
    Roots = [list_to_atom(Start) | [list_to_atom(K) || K <- string:lexemes(Kept, " ")]] ++ Others,
    Reached = walk(Roots, Refs, Mods, #{}),
    [io:format("~s~n", [M]) || M <- lists:sort(Packaged), not maps:is_key(M, Reached)],
    halt().

walk([], _Refs, _Mods, Seen) -> Seen;
walk([M | T], Refs, Mods, Seen) ->
    case maps:is_key(M, Seen) orelse not maps:is_key(M, Mods) of
        true -> walk(T, Refs, Mods, Seen);
        false -> walk(Refs(M) ++ T, Refs, Mods, Seen#{M => true})
    end.

%% the atoms in the module's literal terms (the LitT chunk: compressed or, from OTP 28, maybe not)
literal_atoms(F) ->
    case beam_lib:chunks(F, ["LitT"], [allow_missing_chunks]) of
        {ok, {_, [{_, Bin}]}} when is_binary(Bin) ->
            <<Size:32, Rest/binary>> = Bin,
            Table = case Size of 0 -> Rest; _ -> zlib:uncompress(Rest) end,
            <<_Count:32, Terms/binary>> = Table,
            atoms_of_terms(Terms, []);
        _ -> []
    end.

atoms_of_terms(<<>>, Acc) -> Acc;
atoms_of_terms(<<N:32, T:N/binary, Rest/binary>>, Acc) ->
    atoms_of_terms(Rest, atoms(binary_to_term(T), Acc)).

atoms(A, Acc) when is_atom(A) -> [A | Acc];
atoms([H | T], Acc) -> atoms(T, atoms(H, Acc));
atoms(T, Acc) when is_tuple(T) -> atoms(tuple_to_list(T), Acc);
atoms(M, Acc) when is_map(M) -> atoms(maps:to_list(M), Acc);
atoms(_, Acc) -> Acc.
