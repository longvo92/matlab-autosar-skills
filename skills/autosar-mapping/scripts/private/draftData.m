function [spec, skipped] = draftData(name, map, rules)
%DRAFTDATA Calibrations and measurement points found by their names.
    [parameters, skipped1] = draftParameters(map, rules);
    [signals, skipped2] = draftSignals(name, map, rules);
    states = draftStates(name, map, rules);
    spec = struct('schemaVersion', 1, 'parameters', {parameters}, ...
        'measurements', {[signals, states]}, ...
        'dataStores', {draftStores(name, map, rules)});
    skipped = [skipped1, skipped2];
end

function [items, skipped] = draftParameters(map, rules)
    items = {};
    skipped = {};
    plain = reshape(cellstr(map.find('ModelParameters')), 1, []);
    instance = reshape(cellstr(map.find('ModelParameterArguments')), 1, []);
    for p = sort([plain, instance])
        if ~matches(p{1}, rules.calibrationPattern)
            continue
        end
        fallback = 'SharedParameter';
        if any(strcmp(instance, p{1}))
            fallback = 'PerInstanceParameter';
        end
        role = keepRole(map.getParameter(p{1}), fallback);
        if strcmp(role, 'PortParameter')
            skipped{end + 1} = makeSkip(p{1}, 'parameter', ...
                'Already a PortParameter; the providing component owns the access.'); %#ok<*AGROW>
            continue
        end
        items{end + 1} = struct('parameter', p{1}, 'role', role, ...
                                'swCalibrationAccess', 'ReadWrite');
    end
end

function [items, skipped] = draftSignals(name, map, rules)
    items = {};
    skipped = {};
    lines = find_system(name, 'FindAll', 'on', 'LookUnderMasks', 'all', ...
        'MatchFilter', @Simulink.match.activeVariants, 'Type', 'line');
    ports = arrayfun(@(l) get_param(l, 'SrcPortHandle'), lines);
    ports = unique(ports(ports > 0), 'stable');
    mapped = map.find('Signals');
    used = [];
    names = {};
    for port = reshape(ports, 1, [])
        signal = get_param(port, 'Name');
        if ~matches(signal, rules.measurementPattern)
            continue
        end
        [source, reason] = traceSource(port);
        id = sourceId(name, source);
        if isempty(reason) && any(used == source)
            if strcmp(names{used == source}, signal)
                continue  % the same signal, named again further along
            end
            reason = sprintf('Same signal as ''%s''; one memory has one name.', ...
                             names{used == source});
        elseif isempty(reason) && any(strcmp(names, signal))
            reason = 'Another signal already uses this name.';
        end
        if ~isempty(reason)
            skipped{end + 1} = makeSkip(signal, id, reason);
            continue
        end
        used(end + 1) = source;
        names{end + 1} = signal;
        role = rules.measurementRole;
        if any(mapped == source)
            role = keepRole(map.getSignal(source), role);
        end
        items{end + 1} = struct('kind', 'signal', 'source', id, 'state', '', ...
            'role', role, 'shortName', signal, 'swCalibrationAccess', 'ReadOnly');
    end
end

function [port, reason] = traceSource(port)
    % Virtual subsystems have no memory: the signal belongs to the block inside
    % (or, for an Inport block, outside). Mapping both ends fails validation.
    reason = '';
    while true
        block = get_param(port, 'Parent');
        type = get_param(block, 'BlockType');
        parent = get_param(block, 'Parent');
        isVirtual = strcmp(get_param(block, 'Virtual'), 'on');
        if strcmp(type, 'Inport')
            if strcmp(parent, bdroot(block))
                reason = 'Root Inport: measure it through its AUTOSAR port.';
                return
            end
            if ~strcmp(get_param(parent, 'Virtual'), 'on')
                reason = 'Input of a non-virtual subsystem: name the source signal instead.';
                return
            end
            handles = get_param(parent, 'PortHandles');
            line = get_param(handles.Inport(str2double(get_param(block, 'Port'))), 'Line');
        elseif strcmp(type, 'SubSystem') && isVirtual
            inner = find_system(block, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
                'FollowLinks', 'on', 'BlockType', 'Outport', ...
                'Port', num2str(get_param(port, 'PortNumber')));
            handles = get_param(inner{1}, 'PortHandles');
            line = get_param(handles.Inport, 'Line');
        elseif isVirtual
            reason = sprintf(['%s is virtual: insert a Signal Conversion block ' ...
                              '(signal copy) and name its output.'], type);
            return
        else
            return
        end
        if line < 0 || get_param(line, 'SrcPortHandle') < 0
            reason = 'The signal has no source.';
            return
        end
        port = get_param(line, 'SrcPortHandle');
    end
end

function items = draftStates(name, map, rules)
    items = {};
    for b = reshape(cellstr(map.find('States')), 1, [])
        parameters = get_param(b{1}, 'ObjectParameters');
        if ~isfield(parameters, 'StateName')
            continue
        end
        state = get_param(b{1}, 'StateName');
        if matches(state, rules.measurementPattern)
            items{end + 1} = struct('kind', 'state', 'source', relative(name, b{1}), ...
                'state', '', 'role', keepRole(map.getState(b{1}), rules.measurementRole), ...
                'shortName', state, 'swCalibrationAccess', 'ReadOnly');
        end
    end
end

function items = draftStores(name, map, rules)
    items = {};
    for b = reshape(cellstr(map.find('DataStores')), 1, [])
        store = get_param(b{1}, 'DataStoreName');
        if matches(store, rules.measurementPattern)
            items{end + 1} = struct('block', relative(name, b{1}), ...
                'role', keepRole(map.getDataStore(b{1}), rules.measurementRole), ...
                'shortName', store, 'swCalibrationAccess', 'ReadOnly');
        end
    end
end

function role = keepRole(now, fallback)
    role = char(now);
    if strcmp(role, 'Auto')
        role = fallback;
    end
end

function id = sourceId(name, port)
    id = sprintf('%s:%d', relative(name, get_param(port, 'Parent')), ...
                 get_param(port, 'PortNumber'));
end

function path = relative(name, path)
    path = path(numel(name) + 2:end);
end

function yes = matches(name, pattern)
    yes = ~isempty(pattern) && ~isempty(regexp(name, pattern, 'once'));
end
