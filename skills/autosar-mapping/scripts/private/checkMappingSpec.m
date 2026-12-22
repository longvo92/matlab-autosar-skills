function issues = checkMappingSpec(spec, rules)
%CHECKMAPPINGSPEC Check a specification without looking at the model.
    issues = [checkPorts(spec.ports, rules), ...
              checkRunnables(spec.runnables, rules), ...
              checkTransfers(spec.dataTransfers, rules), ...
              checkCalls(spec.functionCalls, rules), ...
              checkParameters(spec.parameters, rules), ...
              checkMemory(spec, rules), ...
              checkConvention(spec, rules), ...
              checkCode(spec), ...
              checkSharedPorts(spec)];
end

function issues = checkPorts(ports, rules)
    issues = {};
    for k = 1:numel(ports)
        p = ports(k);
        id = p.block;
        if ~any(strcmp(p.direction, {'in', 'out'}))
            issues{end + 1} = makeIssue('error', 'BAD_DIRECTION', id, ...
                'direction must be ''in'' or ''out''.'); %#ok<*AGROW>
            continue
        end
        if strcmp(p.direction, 'in')
            pattern = rules.receiverPortPattern;
            modes = rules.receiverAccessModes;
        else
            pattern = rules.senderPortPattern;
            modes = rules.senderAccessModes;
        end
        issues = [issues, checkShortName(id, 'port', p.port), ...
                  checkShortName(id, 'element', p.element), ...
                  checkPath(id, p.interface), ...
                  checkPattern(rules, id, 'port', p.port, pattern), ...
                  checkPattern(rules, id, 'interface', p.interface, rules.interfacePattern), ...
                  checkChoice(id, 'accessMode', p.accessMode, modes, 'BAD_ACCESS_MODE')];
    end
    if ~isempty(ports)
        key = strcat({ports.direction}, ':', {ports.block});
        issues = [issues, checkUnique(key, 'DUPLICATE_BLOCK')];
        key = strcat({ports.direction}, ':', {ports.port}, '.', ...
                     {ports.element}, ':', {ports.accessMode});
        issues = [issues, checkUnique(key, 'DUPLICATE_TARGET')];
    end
end

function issues = checkRunnables(runnables, rules)
    issues = {};
    for k = 1:numel(runnables)
        r = runnables(k);
        issues = [issues, checkShortName(r.functionName, 'name', r.name), ...
                  checkShortName(r.functionName, 'symbol', r.symbol), ...
                  checkPattern(rules, r.functionName, 'runnable', r.name, rules.runnablePattern)];
    end
    if ~isempty(runnables)
        issues = [issues, checkUnique({runnables.functionName}, 'DUPLICATE_FUNCTION'), ...
                  checkUnique({runnables.name}, 'DUPLICATE_RUNNABLE'), ...
                  checkUnique({runnables.symbol}, 'DUPLICATE_SYMBOL')];
    end
end

function issues = checkTransfers(transfers, rules)
    issues = {};
    for k = 1:numel(transfers)
        d = transfers(k);
        issues = [issues, checkShortName(d.source, 'irv', d.irv), ...
                  checkPattern(rules, d.source, 'irv', d.irv, rules.irvPattern), ...
                  checkChoice(d.source, 'accessMode', d.accessMode, ...
                              {'Implicit', 'Explicit'}, 'BAD_ACCESS_MODE')];
    end
    if ~isempty(transfers)
        issues = [issues, checkUnique({transfers.source}, 'DUPLICATE_TRANSFER'), ...
                  checkUnique({transfers.irv}, 'DUPLICATE_IRV')];
    end
end

function issues = checkCalls(calls, rules)
    issues = {};
    for k = 1:numel(calls)
        c = calls(k);
        id = c.functionName;
        if strcmp(c.role, 'server')
            pattern = rules.serverPortPattern;
        else
            pattern = rules.clientPortPattern;
        end
        issues = [issues, checkChoice(id, 'role', c.role, {'client', 'server'}, 'BAD_ROLE'), ...
                  checkShortName(id, 'port', c.port), ...
                  checkShortName(id, 'operation', c.operation), ...
                  checkPath(id, c.interface), ...
                  checkPattern(rules, id, 'port', c.port, pattern), ...
                  checkPattern(rules, id, 'interface', c.interface, rules.interfacePattern)];
    end
    if ~isempty(calls)
        issues = [issues, checkUnique(strcat({calls.role}, ':', {calls.functionName}), ...
                                      'DUPLICATE_FUNCTION')];
        servers = calls(strcmp({calls.role}, 'server'));
        if ~isempty(servers)
            issues = [issues, checkUnique(strcat({servers.port}, '.', {servers.operation}), ...
                                          'DUPLICATE_TARGET')];
        end
    end
end

function issues = checkParameters(parameters, rules)
    issues = {};
    roles = {'Auto', 'SharedParameter', 'ConstantMemory', ...
             'PerInstanceParameter', 'PortParameter'};
    for k = 1:numel(parameters)
        p = parameters(k);
        id = p.parameter;
        issues = [issues, checkChoice(id, 'role', p.role, roles, 'BAD_ROLE'), ...
                  checkPattern(rules, id, 'parameter', id, rules.parameterPattern), ...
                  checkDataProperties(id, p, {'isConst', 'isVolatile'})];
        target = {p.port, p.interface, p.element};
        if strcmp(p.role, 'PortParameter')
            if any(cellfun(@isempty, target))
                issues{end + 1} = makeIssue('error', 'INCOMPLETE_TARGET', id, ...
                    'PortParameter needs port, interface and element.');
                continue
            end
            issues = [issues, checkShortName(id, 'port', p.port), ...
                      checkShortName(id, 'element', p.element), ...
                      checkPath(id, p.interface), ...
                      checkPattern(rules, id, 'port', p.port, rules.parameterPortPattern), ...
                      checkPattern(rules, id, 'interface', p.interface, rules.interfacePattern)];
        elseif ~all(cellfun(@isempty, target))
            issues{end + 1} = makeIssue('error', 'UNEXPECTED_TARGET', id, ...
                'port, interface and element are only valid for PortParameter.');
        end
    end
    if ~isempty(parameters)
        issues = [issues, checkUnique({parameters.parameter}, 'DUPLICATE_PARAMETER')];
    end
end

function issues = checkMemory(spec, rules)
    % Measurements and data stores become variables or PIMs of the component.
    issues = {};
    names = {};
    for k = 1:numel(spec.measurements)
        m = spec.measurements(k);
        issues = [issues, checkChoice(m.source, 'kind', m.kind, {'signal', 'state'}, 'BAD_KIND'), ...
                  checkMemoryItem(m.source, m, rules)];
        if strcmp(m.kind, 'signal')
            if isempty(regexp(m.source, ':[1-9]\d*$', 'once'))
                issues{end + 1} = makeIssue('error', 'BAD_SOURCE', m.source, ...
                    'A signal source is <block path>:<output port number>.');
            end
            if ~isempty(m.state)
                issues{end + 1} = makeIssue('error', 'BAD_SOURCE', m.source, ...
                    'state is only valid for kind ''state''.');
            end
        end
        names{end + 1} = m.shortName;
    end
    for k = 1:numel(spec.dataStores)
        d = spec.dataStores(k);
        issues = [issues, checkMemoryItem(d.block, d, rules), ...
                  checkDataProperties(d.block, d, ...
                      {'needsNVRAMAccess', 'restoreAtStart', 'storeAtShutdown'})];
        nvram = strcmp({d.needsNVRAMAccess, d.restoreAtStart, d.storeAtShutdown}, 'true');
        if any(nvram) && ~strcmp(d.role, 'ArTypedPerInstanceMemory')
            issues{end + 1} = makeIssue('error', 'NVRAM_NEEDS_PIM', d.block, ...
                'NVRAM properties need role ArTypedPerInstanceMemory.');
        elseif any(nvram(2:3)) && ~nvram(1)
            issues{end + 1} = makeIssue('error', 'NVRAM_NEEDS_PIM', d.block, ...
                'restoreAtStart and storeAtShutdown need needsNVRAMAccess = true.');
        end
        names{end + 1} = d.shortName;
    end
    if ~isempty(spec.measurements)
        issues = [issues, checkUnique(strcat({spec.measurements.source}, '#', ...
                                      {spec.measurements.state}), 'DUPLICATE_SOURCE')];
    end
    if ~isempty(spec.dataStores)
        issues = [issues, checkUnique({spec.dataStores.block}, 'DUPLICATE_SOURCE')];
    end
    names(cellfun(@isempty, names)) = [];
    if ~isempty(names)
        issues = [issues, checkUnique(names, 'DUPLICATE_SHORT_NAME')];
    end
end

function issues = checkMemoryItem(id, item, rules)
    issues = [checkChoice(id, 'role', item.role, ...
                  {'Auto', 'StaticMemory', 'ArTypedPerInstanceMemory'}, 'BAD_ROLE'), ...
              checkDataProperties(id, item, {'isVolatile'})];
    if ~isempty(item.shortName)
        issues = [issues, checkShortName(id, 'shortName', item.shortName), ...
                  checkPattern(rules, id, 'shortName', item.shortName, rules.variablePattern)];
    end
end

function issues = checkDataProperties(id, item, booleans)
    issues = {};
    if ~isempty(item.swCalibrationAccess)
        issues = checkChoice(id, 'swCalibrationAccess', item.swCalibrationAccess, ...
            {'ReadOnly', 'ReadWrite', 'NotAccessible'}, 'BAD_CALIBRATION_ACCESS');
    end
    for b = booleans
        if ~isempty(item.(b{1}))
            issues = [issues, checkChoice(id, b{1}, item.(b{1}), {'true', 'false'}, 'BAD_BOOLEAN')];
        end
    end
    fields = setdiff(fieldnames(item), ...
        {'parameter', 'role', 'kind', 'source', 'state', 'block', 'port', 'interface', 'element'});
    filled = fields(~cellfun(@(f) isempty(item.(f)), fields));
    if strcmp(item.role, 'Auto') && ~isempty(filled)
        issues{end + 1} = makeIssue('error', 'AUTO_HAS_NO_PROPERTIES', id, ...
            sprintf('Role Auto cannot have: %s.', strjoin(filled, ', ')));
    end
end

function issues = checkConvention(spec, rules)
    % The name says what an item is: calibration, measurement point or neither.
    issues = {};
    for p = spec.parameters
        isCalibration = matches(p.parameter, rules.calibrationPattern);
        access = p.swCalibrationAccess;
        if isCalibration && (strcmp(p.role, 'Auto') || ~any(strcmp(access, {'', 'ReadWrite'})))
            issues{end + 1} = makeIssue(rules.namingSeverity, 'CALIBRATION_RULE', p.parameter, ...
                'The name marks a calibration; it needs a role other than Auto and ReadWrite.');
        elseif ~isCalibration && ~isempty(rules.calibrationPattern) && ...
                (strcmp(access, 'ReadWrite') || strcmp(p.role, 'PortParameter'))
            issues{end + 1} = makeIssue(rules.namingSeverity, 'CALIBRATION_RULE', p.parameter, ...
                sprintf('Mapped as calibration, but the name does not match %s.', ...
                        rules.calibrationPattern));
        end
    end
    for m = spec.measurements
        if isempty(m.shortName) || isempty(rules.measurementPattern)
            continue
        end
        if ~matches(m.shortName, rules.measurementPattern)
            issues{end + 1} = makeIssue(rules.namingSeverity, 'MEASUREMENT_RULE', m.source, ...
                sprintf('shortName ''%s'' does not match %s.', m.shortName, ...
                        rules.measurementPattern));
        elseif ~any(strcmp(m.swCalibrationAccess, {'', 'ReadOnly'}))
            issues{end + 1} = makeIssue(rules.namingSeverity, 'MEASUREMENT_RULE', m.source, ...
                'A measurement point needs ReadOnly.');
        end
    end
end

function yes = matches(name, pattern)
    yes = ~isempty(pattern) && ~isempty(regexp(name, pattern, 'once'));
end

function issues = checkCode(spec)
    issues = {};
    for k = 1:numel(spec.swAddrMethods)
        issues = [issues, checkPath(spec.swAddrMethods(k).path, spec.swAddrMethods(k).path)];
    end
    if ~isempty(spec.swAddrMethods)
        issues = [issues, checkUnique(lastPart({spec.swAddrMethods.path}), ...
                                      'DUPLICATE_SHORT_NAME')];
    end
    for k = 1:numel(spec.code)
        c = spec.code(k);
        issues = [issues, checkChoice(c.setting, 'setting', c.setting, ...
                      {'internalDataPackaging'}, 'BAD_SETTING'), ...
                  checkChoice(c.setting, 'value', c.value, {'Default', 'PrivateGlobal', ...
                      'PrivateStructure', 'PublicGlobal', 'PublicStructure'}, 'BAD_SETTING')];
    end
    if ~isempty(spec.code)
        issues = [issues, checkUnique({spec.code.setting}, 'DUPLICATE_SETTING')];
    end
end

function issues = checkSharedPorts(spec)
    % A port has one kind and one interface across all sections.
    issues = {};
    rows = cell(0, 3);
    for p = spec.ports
        rows(end + 1, :) = {p.port, p.direction, p.interface};
    end
    for c = spec.functionCalls
        rows(end + 1, :) = {c.port, c.role, c.interface};
    end
    for p = spec.parameters
        if ~isempty(p.port)
            rows(end + 1, :) = {p.port, 'parameter', p.interface};
        end
    end
    kinds = strcat(rows(:, 2), '|', rows(:, 3));
    for name = reshape(unique(rows(:, 1)), 1, [])
        if numel(unique(kinds(strcmp(rows(:, 1), name{1})))) > 1
            issues{end + 1} = makeIssue('error', 'PORT_CONFLICT', name{1}, ...
                'One AUTOSAR port needs one kind, one direction and one interface.');
        end
    end
end

function issues = checkShortName(id, what, value)
    issues = {};
    if isempty(regexp(value, '^[A-Za-z][A-Za-z0-9_]{0,127}$', 'once'))
        issues = {makeIssue('error', 'BAD_SHORT_NAME', id, ...
            sprintf('%s ''%s'' is not a valid AUTOSAR short name.', what, value))};
    end
end

function issues = checkPath(id, value)
    issues = {};
    if isempty(regexp(value, '^(/[A-Za-z][A-Za-z0-9_]{0,127}){2,}$', 'once'))
        issues = {makeIssue('error', 'BAD_PATH', id, ...
            sprintf('''%s'' is not a path such as /Package/Name.', value))};
    end
end

function issues = checkChoice(id, what, value, choices, code)
    issues = {};
    if ~any(strcmp(value, choices))
        issues = {makeIssue('error', code, id, sprintf('%s ''%s'' is not allowed; use one of: %s.', ...
                            what, value, strjoin(choices, ', ')))};
    end
end

function issues = checkPattern(rules, id, what, value, pattern)
    issues = {};
    if ~isempty(pattern) && isempty(regexp(value, pattern, 'once'))
        issues = {makeIssue(rules.namingSeverity, 'NAMING_RULE', id, ...
            sprintf('%s ''%s'' does not match %s', what, value, pattern))};
    end
end

function issues = checkUnique(values, code)
    issues = {};
    [u, ~, idx] = unique(values);
    counts = accumarray(idx(:), 1);
    for k = find(counts(:)' > 1)
        issues{end + 1} = makeIssue('error', code, u{k}, ...
            sprintf('Appears %d times in the specification.', counts(k)));
    end
end
