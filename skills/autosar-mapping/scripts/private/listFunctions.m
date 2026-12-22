function names = listFunctions(map)
%LISTFUNCTIONS Entry-point names that getFunction and mapFunction accept.
%   find('Functions') lists Simulink Functions by block path, but getFunction
%   needs the function name.
    names = reshape(cellstr(map.find('Functions')), 1, []);
    prefix = 'SimulinkFunction:';
    for k = find(startsWith(names, prefix))
        block = names{k}(numel(prefix) + 1:end);
        if contains(block, '/') && getSimulinkBlockHandle(block) > 0
            trigger = find_system(block, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
                                  'BlockType', 'TriggerPort');
            names{k} = [prefix get_param(trigger{1}, 'FunctionName')];
        end
    end
end
