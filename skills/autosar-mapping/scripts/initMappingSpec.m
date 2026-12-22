function result = initMappingSpec(model, opts)
%INITMAPPINGSPEC Draft a complete mapping specification from a model.
%   RESULT = INITMAPPINGSPEC(MODEL) proposes ports, runnables, IRVs, function
%   calls, calibrations and measurement points. Names come from the 'draft'
%   templates in the rules file. The model file is never changed. A model
%   without a mapping gets a temporary default mapping in memory, which is
%   discarded by reloading the file.
%   RESULT = INITMAPPINGSPEC(MODEL, OPTS) accepts a struct with the fields:
%     OutputFile  .json or .xlsx to write; must not exist       default ''
%     RulesFile   rules JSON            default ../rules/autosar_rules.json
%     Keep        write down today's mapping instead of
%                 proposing new names (mapped models only)      default false
%
%   RESULT.spec           input for mapAutosarSwc
%   RESULT.needsDefault   true: pass CreateDefault = true to mapAutosarSwc
%   RESULT.review         points the user has to decide
%   RESULT.issues         conflicts inside the proposed specification
%   RESULT.skipped        items that are left out, with the reason
%
%   Example:
%     r = initMappingSpec('SpdCtrl.slx', struct('OutputFile', 'SpdCtrl.xlsx'));

    here = fileparts(mfilename('fullpath'));
    defaults = struct('OutputFile', '', 'Keep', false, ...
        'RulesFile', fullfile(here, '..', 'rules', 'autosar_rules.json'));
    if nargin < 2
        opts = struct();
    end
    unknown = setdiff(fieldnames(opts), fieldnames(defaults));
    if ~isempty(unknown)
        error('initMappingSpec:unknownOption', 'Unknown option: %s', strjoin(unknown, ', '));
    end
    for f = reshape(fieldnames(opts), 1, [])
        defaults.(f{1}) = opts.(f{1});
    end
    opts = defaults;
    if ~isempty(opts.OutputFile) && isfile(opts.OutputFile)
        error('initMappingSpec:exists', '%s already exists.', opts.OutputFile);
    end
    rules = readRules(opts.RulesFile);

    [name, file, loadedHere] = loadModel(char(model));
    closeModel = onCleanup(@() closeIfNeeded(name, loadedHere));
    if ~strcmp(get_param(name, 'SystemTargetFile'), 'autosar.tlc')
        error('initMappingSpec:target', 'SystemTargetFile of ''%s'' is not autosar.tlc.', name);
    end
    needsDefault = ~isMapped(name);
    if needsDefault
        if opts.Keep
            error('initMappingSpec:notMapped', 'Keep needs a model that is already mapped.');
        end
        if strcmp(get_param(name, 'Dirty'), 'on')
            error('initMappingSpec:unsaved', ...
                  'Save or discard the open changes of ''%s'' first.', name);
        end
        wasOpen = strcmp(get_param(name, 'Open'), 'on');
        dropMapping = onCleanup(@() discard(name, file, wasOpen));
        autosar.api.create(name, 'default');
    end

    result = struct('model', name, 'needsDefault', needsDefault, 'spec', struct(), ...
                    'review', {{}}, 'issues', {{}}, 'skipped', {{}});
    [result.spec, result.review, result.skipped] = draftAll(name, rules, opts.Keep);
    if needsDefault
        clear dropMapping  % must run before closeModel
    end
    result.issues = checkMappingSpec(readMappingSpec(result.spec), rules);
    if ~isempty(opts.OutputFile)
        writeMappingSpec(opts.OutputFile, result.spec);
    end
    printSummary(result);
end

function [spec, review, skipped] = draftAll(name, rules, keep)
    props = autosar.api.getAUTOSARProperties(name);
    map = autosar.api.getSimulinkMapping(name);
    none = struct('port', {});
    reg = createRegistry(props, struct('ports', none, 'functionCalls', none, ...
                                       'parameters', none), rules);
    names = rules.draft;
    [data, skipped] = draftData(name, map, rules);

    spec = struct('schemaVersion', 1);
    spec.ports = draftPorts(reg, currentPorts(name, map), names, keep);
    [spec.runnables, review] = draftRunnables(name, props, map, names, keep);
    spec.dataTransfers = draftTransfers(name, map, names, keep);
    [spec.functionCalls, services] = draftCalls(reg, props, map, names, keep);
    spec.parameters = data.parameters;
    spec.measurements = data.measurements;
    spec.dataStores = data.dataStores;
    skipped = [skipped, services];
end

function items = draftPorts(reg, current, names, keep)
    items = cell(1, numel(current));
    for k = 1:numel(current)
        c = current(k);
        if strcmp(c.direction, 'in')
            template = names.receiverPort;
            mode = names.receiverAccessMode;
        else
            template = names.senderPort;
            mode = names.senderAccessMode;
        end
        base = baseName(c.block, template);
        port = fill(template, base);
        element = base;
        if c.isBus  % both names belong to the block
            base = baseName(c.port, template);
            port = c.port;
            element = c.element;
        end
        interface = interfacePath(names, base);
        if keep && reg.ports.isKey(c.port) && ~isempty(c.element)
            port = c.port;
            element = c.element;
            mode = c.accessMode;
            interface = reg.ports(c.port).interface;
        end
        items{k} = struct('block', c.block, 'direction', c.direction, 'port', port, ...
            'interface', interface, 'element', element, 'accessMode', mode);
    end
end

function [items, review] = draftRunnables(name, props, map, names, keep)
    review = {};
    functions = listFunctions(map);
    events = props.find([], 'TimingEvent', 'PathType', 'FullyQualified');
    items = cell(1, numel(functions));
    for k = 1:numel(functions)
        f = functions{k};
        now = map.getFunction(f);
        period = [];
        for e = reshape(events, 1, [])
            if strcmp(lastPart({props.get(e{1}, 'StartOnEvent')}), now)
                % Rounded, because 0.01 * 1000 is not exact in every case.
                period = round(props.get(e{1}, 'Period') * 1000, 9);
            end
        end
        item = struct('functionName', f, 'name', now);
        if startsWith(f, 'Periodic') && ~isempty(period)
            item.name = fill(names.periodicRunnable, '', name, period);
            item.periodMs = period;
        elseif strcmp(f, 'Initialize')
            item.name = fill(names.initRunnable, '', name);
        else
            item.name = fill(names.otherRunnable, shortName(regexprep(f, '^.*:', '')), name);
            if startsWith(f, 'ExportedFunction:')
                review{end + 1} = periodQuestion(f, period); %#ok<AGROW>
            end
        end
        if keep
            item.name = now;
            runnable = props.find([], 'Runnable', 'Name', now, 'PathType', 'FullyQualified');
            item.symbol = props.get(runnable{1}, 'symbol');
        end
        items{k} = item;
    end
end

function text = periodQuestion(f, period)
    if isempty(period)
        text = sprintf('%s has no TimingEvent. Is it meant to be aperiodic?', f);
    else
        text = sprintf(['%s: which period? The model has %g ms, which may only be ' ...
                        'the default. Fill in periodMs.'], f, period);
    end
end

function items = draftTransfers(name, map, names, keep)
    items = {};
    transfers = map.find('DataTransfers');
    for k = 1:numel(transfers)
        if isnumeric(transfers)
            if strcmp(get_param(transfers(k), 'Type'), 'block')
                id = getfullname(transfers(k));
                source = id(numel(name) + 2:end);
            else
                id = get_param(transfers(k), 'Name');
                source = id;
            end
        else
            id = char(transfers(k));
            source = regexprep(id, ['^' name '/'], '');
        end
        [irv, mode] = map.getDataTransfer(id);
        if ~keep
            irv = fill(names.irv, baseName(regexprep(source, '^.*/', ''), names.irv), name);
        end
        items{end + 1} = struct('source', source, 'irv', char(irv), ...
                                'accessMode', char(mode)); %#ok<AGROW>
    end
end

function [items, skipped] = draftCalls(reg, props, map, names, keep)
    items = {};
    skipped = {};
    for c = readCalls(reg, props, map)
        interface = '';
        if reg.ports.isKey(c.port)
            interface = reg.ports(c.port).interface;
            if props.get(interface, 'IsService')
                skipped{end + 1} = makeSkip(c.name, c.role, ...
                    'BSW service; its library block owns the mapping.'); %#ok<*AGROW>
                continue
            end
        end
        if ~keep || isempty(interface)
            template = names.([c.role 'Port']);
            base = baseName(c.name, template);
            c.port = fill(template, base);
            c.operation = base;
            interface = interfacePath(names, base);
        end
        items{end + 1} = struct('functionName', c.name, 'role', c.role, ...
            'port', c.port, 'interface', interface, 'operation', c.operation);
    end
end

function path = interfacePath(names, base)
    path = [names.interfacePackage '/' fill(names.interface, base)];
end

function text = fill(template, base, model, period)
    text = strrep(template, '{name}', base);
    if nargin > 2
        text = strrep(text, '{model}', model);
    end
    if nargin > 3
        text = strrep(text, '{period}', strrep(sprintf('%g', period), '.', 'p'));
    end
end

function base = baseName(name, template)
    % 'Rp_Spd' with template 'Rp_{name}' gives 'Spd', not 'Rp_Rp_Spd'.
    base = shortName(name);
    prefix = extractBefore([template '{name}'], '{name}');
    if ~isempty(prefix) && startsWith(base, prefix) && numel(base) > numel(prefix)
        base = base(numel(prefix) + 1:end);
    end
end

function text = shortName(text)
    text = regexprep(text, '[^A-Za-z0-9_]', '_');
end

function discard(name, file, wasOpen)
    % Drop the temporary mapping by reloading the model from disk.
    if bdIsLoaded(name)
        close_system(name, 0);
    end
    load_system(file);
    if wasOpen
        open_system(name);
    end
end

function printSummary(result)
    fprintf('initMappingSpec: %s needsDefault=%d', result.model, result.needsDefault);
    for key = {'ports', 'runnables', 'dataTransfers', 'functionCalls', 'parameters', ...
               'measurements', 'dataStores'}
        fprintf(' %s=%d', key{1}, numel(result.spec.(key{1})));
    end
    fprintf('\n');
    for k = 1:numel(result.review)
        fprintf('  review: %s\n', result.review{k});
    end
    for k = 1:numel(result.issues)
        i = result.issues{k};
        fprintf('  %s %s %s: %s\n', i.severity, i.code, i.item, i.message);
    end
    for k = 1:numel(result.skipped)
        s = result.skipped{k};
        fprintf('  skipped %s (%s): %s\n', s.name, s.source, s.reason);
    end
end
