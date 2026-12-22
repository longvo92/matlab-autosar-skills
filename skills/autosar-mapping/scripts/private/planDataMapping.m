function [plan, issues, used] = planDataMapping(reg, map, name, spec)
%PLANDATAMAPPING Plan calibration parameters, measurements and data stores.
%   Only properties filled in in the specification are compared and changed.
    [plan, issues, used] = planParameters(reg, map, spec.parameters);
    [a, i] = planMeasurements(map, name, spec.measurements);
    [b, j] = planStores(map, name, spec.dataStores);
    plan = [plan, a, b];
    issues = [issues, i, j];
end

function [plan, issues, used] = planParameters(reg, map, wanted)
    plan = {};
    issues = {};
    plain = reshape(cellstr(map.find('ModelParameters')), 1, []);
    instance = reshape(cellstr(map.find('ModelParameterArguments')), 1, []);
    names = [plain, instance];
    ports = cell(1, numel(names));
    for k = 1:numel(names)
        ports{k} = '';
        if strcmp(map.getParameter(names{k}), 'PortParameter')
            ports{k} = char(map.getParameter(names{k}, 'Port'));
        end
    end

    for k = 1:numel(wanted)
        w = wanted(k);
        at = find(strcmp(names, w.parameter));
        if isempty(at)
            issues{end + 1} = makeIssue('error', 'PARAMETER_NOT_FOUND', w.parameter, ...
                ['Not a model workspace parameter used by the model. Parameters in ' ...
                 'the base workspace or a data dictionary cannot be mapped here.']); %#ok<*AGROW>
            continue
        end
        if any(strcmp(instance, w.parameter))
            roles = {'Auto', 'PerInstanceParameter', 'PortParameter'};
        else
            roles = {'Auto', 'SharedParameter', 'ConstantMemory'};
        end
        if ~any(strcmp(roles, w.role))
            issues{end + 1} = makeIssue('error', 'ROLE_NEEDS_ARGUMENT', w.parameter, ...
                sprintf(['Role %s does not fit; this parameter allows %s. The ' ...
                         '''Argument'' setting in the model workspace decides.'], ...
                        w.role, strjoin(roles, ', ')));
            continue
        end

        reset = false;
        if strcmp(w.role, 'PortParameter')
            [a, i] = planInterface(reg, w.parameter, 'parameter', w.interface, w.element, {});
            plan = [plan, a];
            issues = [issues, i];
            exclusive = sum(strcmp(ports, ports{at})) == 1;
            [a, i, reset] = planPort(reg, w.parameter, 'parameter', w.port, ...
                                     w.interface, ports{at}, exclusive);
            plan = [plan, a];
            issues = [issues, i];
            if ~isempty(i)
                continue
            end
            if reset
                for n = find(strcmp(ports, w.port))
                    if ~any(strcmp({wanted.parameter}, names{n}))
                        issues{end + 1} = sharedPortIssue(names{n}, w.port);
                    end
                end
            end
            w.dataElement = w.element;
            fields = {'port', 'dataElement'};
        else
            fields = {};
        end
        args = propertyArgs(w, [fields, {'swCalibrationAccess', 'displayFormat', ...
            'swAddrMethod', 'longName', 'isConst', 'isVolatile'}]);
        a = compareData('mapParameter', w.parameter, w.role, args, ...
            @() map.getParameter(w.parameter), ...
            @(p) map.getParameter(w.parameter, p), reset);
        plan = [plan, a];
        ports{at} = w.port;
    end
    used = ports;
end

function [plan, issues] = planMeasurements(map, name, wanted)
    plan = {};
    issues = {};
    if isempty(wanted)
        return
    end
    mapped = map.find('Signals');
    for k = 1:numel(wanted)
        w = wanted(k);
        args = propertyArgs(w, {'shortName', 'swCalibrationAccess', 'displayFormat', ...
                                'swAddrMethod', 'longName', 'isVolatile'});
        try
            if strcmp(w.kind, 'signal')
                port = signalPort(name, w.source);
                if any(mapped == port)
                    a = compareData('mapSignal', w.source, w.role, args, ...
                        @() map.getSignal(port), @(p) map.getSignal(port, p), false);
                else
                    a = {makeAction('addSignal', w.source, '', ''), ...
                         makeAction('mapSignal', w.source, '', w.role, args)};
                end
            else
                block = [name '/' w.source];
                a = compareData('mapState', w.source, w.role, args, ...
                    @() map.getState(block, w.state), ...
                    @(p) map.getState(block, w.state, p), false);
                for n = 1:numel(a)
                    a{n}.state = w.state;
                end
            end
            plan = [plan, a];
        catch err
            issues{end + 1} = makeIssue('error', 'SOURCE_NOT_FOUND', w.source, err.message);
        end
    end
end

function [plan, issues] = planStores(map, name, wanted)
    plan = {};
    issues = {};
    for k = 1:numel(wanted)
        w = wanted(k);
        block = [name '/' w.block];
        args = propertyArgs(w, {'shortName', 'swCalibrationAccess', 'displayFormat', ...
            'swAddrMethod', 'longName', 'isVolatile', 'needsNVRAMAccess', ...
            'restoreAtStart', 'storeAtShutdown'});
        try
            plan = [plan, compareData('mapDataStore', w.block, w.role, args, ...
                @() map.getDataStore(block), @(p) map.getDataStore(block, p), false)];
        catch err
            issues{end + 1} = makeIssue('error', 'SOURCE_NOT_FOUND', w.block, err.message);
        end
    end
end

function plan = compareData(type, target, role, args, getRole, getProperty, force)
    plan = {};
    now = char(getRole());
    before = {};
    for k = 1:2:numel(args)
        before = [before, {args{k}, char(string(getProperty(args{k})))}];
    end
    if force || ~strcmp(now, role) || ~isequal(before, args)
        plan = {makeAction(type, target, now, role, args)};
        plan{1}.before = before;
    end
end
