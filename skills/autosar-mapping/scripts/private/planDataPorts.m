function [plan, issues, used] = planDataPorts(reg, current, wanted)
%PLANDATAPORTS Plan the sender-receiver mapping of root ports.
    plan = {};
    issues = {};
    initial = current;
    for k = 1:numel(wanted)
        w = wanted(k);
        at = find(strcmp({current.block}, w.block) & ...
                  strcmp({current.direction}, w.direction));
        now = current(at);
        if now.isBus && ~isequal({initial(at).port, initial(at).element}, ...
                                 {w.port, w.element})
            issues{end + 1} = makeIssue('error', 'BUS_PORT_NAME', w.block, ...
                sprintf(['Bus element block is ''%s.%s'', specification has ' ...
                         '''%s.%s''. Change the block itself.'], ...
                        initial(at).port, initial(at).element, w.port, w.element)); %#ok<*AGROW>
            continue
        end
        if strcmp(w.direction, 'in')
            kind = 'receiver';
        else
            kind = 'sender';
        end

        [a, i] = planInterface(reg, w.block, 'data', w.interface, w.element, {});
        plan = [plan, a];
        issues = [issues, i];
        exclusive = sum(strcmp({current.port}, now.port)) == 1;
        [a, i, reset] = planPort(reg, w.block, kind, w.port, w.interface, ...
                                 now.port, exclusive);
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
                current(n).element = '';
                if ~any(strcmp({wanted.block}, current(n).block) & ...
                        strcmp({wanted.direction}, current(n).direction))
                    issues{end + 1} = sharedPortIssue(current(n).block, w.port);
                end
            end
        end

        target = {w.port, w.element, w.accessMode};
        if ~isequal({current(at).port, current(at).element, now.accessMode}, target)
            type = 'mapInport';
            if strcmp(kind, 'sender')
                type = 'mapOutport';
            end
            plan{end + 1} = makeAction(type, w.block, ...
                strjoin({now.port, now.element, now.accessMode}, '|'), ...
                strjoin(target, '|'), target);
        end
        current(at).port = w.port;
        current(at).element = w.element;
    end
    used = {current.port};
end
