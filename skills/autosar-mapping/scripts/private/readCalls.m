function current = readCalls(reg, props, map)
%READCALLS Function Callers and Simulink Functions with their mapping.
    current = [readClients(map), readServers(props, map)];
    for k = 1:numel(current)
        if reg.ports.isKey(current(k).port) && ~isempty(current(k).operation)
            current(k).operationPath = [reg.ports(current(k).port).interface '/' ...
                                        current(k).operation]; %#ok<*AGROW>
        end
    end
end

function list = emptyList()
    list = struct('role', {}, 'name', {}, 'port', {}, 'operation', {}, ...
                  'operationPath', {}, 'event', {});
end

function list = readClients(map)
    list = emptyList();
    for name = reshape(cellstr(map.find('FunctionCallers')), 1, [])
        [port, operation] = map.getFunctionCaller(name{1});
        list(end + 1) = struct('role', 'client', 'name', name{1}, 'port', char(port), ...
            'operation', char(operation), 'operationPath', '', 'event', '');
    end
end

function list = readServers(props, map)
    list = emptyList();
    events = props.find([], 'OperationInvokedEvent', 'PathType', 'FullyQualified');
    functions = listFunctions(map);
    prefix = 'SimulinkFunction:';
    for f = functions(startsWith(functions, prefix))
        runnable = map.getFunction(f{1});
        for e = reshape(events, 1, [])
            started = lastPart({props.get(e{1}, 'StartOnEvent')});
            if strcmp(started, runnable)
                trigger = strsplit([char(props.get(e{1}, 'Trigger')) '.'], '.');
                list(end + 1) = struct('role', 'server', 'name', f{1}(numel(prefix) + 1:end), ...
                    'port', trigger{1}, 'operation', trigger{2}, ...
                    'operationPath', '', 'event', e{1});
            end
        end
    end
end
