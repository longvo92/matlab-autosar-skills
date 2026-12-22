function [plan, issues, used] = planFunctionCalls(reg, props, map, wanted)
%PLANFUNCTIONCALLS Plan client (Function Caller) and server (Simulink Function)
%   mapping. A new operation gets the arguments of the operation mapped today.
    plan = {};
    issues = {};
    current = readCalls(reg, props, map);
    for k = 1:numel(wanted)
        w = wanted(k);
        at = find(strcmp({current.role}, w.role) & strcmp({current.name}, w.functionName));
        if isempty(at)
            known = {current(strcmp({current.role}, w.role)).name};
            issues{end + 1} = makeIssue('error', 'CALL_NOT_FOUND', w.functionName, ...
                sprintf('No mapped %s function has this name. Known: %s.', ...
                        w.role, strjoin(known, ', '))); %#ok<*AGROW>
            continue
        end
        now = current(at);

        signature = cell(0, 2);
        missing = ~reg.interfaces.isKey(w.interface) || ...
            ~any(strcmp(reg.interfaces(w.interface).members, w.operation));
        if missing
            if isempty(now.operationPath)
                issues{end + 1} = makeIssue('error', 'NO_SIGNATURE', w.functionName, ...
                    'The function has no mapped operation to copy the arguments from.');
                continue
            end
            signature = readArguments(props, now.operationPath);
        end
        [a, i] = planInterface(reg, w.functionName, 'operation', ...
                               w.interface, w.operation, signature);
        plan = [plan, a];
        issues = [issues, i];
        exclusive = sum(strcmp({current.port}, now.port)) == 1;
        [a, i, reset] = planPort(reg, w.functionName, w.role, w.port, ...
                                 w.interface, now.port, exclusive);
        plan = [plan, a];
        issues = [issues, i];
        if ~isempty(i)
            continue
        end
        if any(cellfun(@(x) strcmp(x.type, 'renamePort'), a))
            current(at).port = w.port;
        end
        if reset
            for n = find(strcmp({current.port}, w.port))
                current(n).operation = '';
                if ~any(strcmp({wanted.role}, current(n).role) & ...
                        strcmp({wanted.functionName}, current(n).name))
                    issues{end + 1} = sharedPortIssue(current(n).name, w.port);
                end
            end
        end

        if ~isequal({current(at).port, current(at).operation}, {w.port, w.operation})
            from = [now.port '.' now.operation];
            to = [w.port '.' w.operation];
            if strcmp(w.role, 'client')
                plan{end + 1} = makeAction('mapFunctionCaller', w.functionName, from, to, ...
                                           {w.port, w.operation});
            else
                plan{end + 1} = makeAction('setTrigger', now.event, from, to);
            end
        end
        current(at).port = w.port;
        current(at).operation = w.operation;
    end
    used = {current.port};
end

function signature = readArguments(props, operation)
    paths = props.find(operation, 'ArgumentData', 'PathType', 'FullyQualified');
    signature = cell(numel(paths), 2);
    for k = 1:numel(paths)
        short = lastPart(paths(k));
        signature(k, :) = {short{1}, char(props.get(paths{k}, 'Direction'))};
    end
end
