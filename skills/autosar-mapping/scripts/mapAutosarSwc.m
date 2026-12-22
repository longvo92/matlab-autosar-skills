function result = mapAutosarSwc(model, spec, opts)
%MAPAUTOSARSWC Compare or apply a Classic AUTOSAR mapping specification.
%   RESULT = MAPAUTOSARSWC(MODEL, SPEC) previews the changes needed to make
%   MODEL match SPEC. Nothing is modified. SPEC is a .json or .xlsx file, or a
%   struct (see references/mapping-spec.md).
%   RESULT = MAPAUTOSARSWC(MODEL, SPEC, OPTS) accepts a struct with the fields:
%     Mode           'preview' or 'apply'                       default 'preview'
%     Save           save the model after a successful apply     default false
%     CreateDefault  create a default mapping if the model has
%                    none; never resets an existing mapping      default false
%     RemoveUnused   delete unmapped ports and the interfaces
%                    without a port (data, client-server and
%                    parameter kinds only)                       default false
%     RequireValid   roll back when validateModel fails          default true
%     RulesFile      naming rules JSON          default ../rules/autosar_rules.json
%     BackupDir      backup folder      default <model folder>/autosar_mapping_backup
%     OutputFile     JSON file for RESULT                        default ''
%
%   RESULT.status:
%     IN_SYNC             model already matches the specification
%     CHANGES_PENDING     preview found changes; see RESULT.actions
%     BLOCKED             nothing was changed; see issues with severity error
%     APPLIED             changes applied and read back
%     FAILED_ROLLED_BACK  apply failed; the model was reloaded from disk
%   RESULT.validation.state is PASS, FAIL or NOT_RUN.
%
%   Apply refuses a model with unsaved changes, because reloading the file is
%   how a failed apply is undone.
%
%   Example:
%     r = mapAutosarSwc('SpdCtrl.slx', 'SpdCtrl_mapping.json');
%     r = mapAutosarSwc('SpdCtrl.slx', 'SpdCtrl_mapping.json', ...
%                       struct('Mode', 'apply', 'Save', true));
%
%   Requires Simulink and AUTOSAR Blockset.

    if nargin < 3
        opts = struct();
    end
    opts = applyDefaults(opts);
    spec = readMappingSpec(spec);
    rules = readRules(opts.RulesFile);

    [name, file, loadedHere] = loadModel(char(model));
    keepLoaded = false;
    result = struct( ...
        'schemaVersion', 1, 'model', name, 'file', file, ...
        'mode', opts.Mode, 'status', '', 'saved', false, 'backup', '', ...
        'actions', {{}}, 'issues', {{}}, 'unused', {{}}, ...
        'validation', struct('state', 'NOT_RUN', 'messages', {{}}));

    try
        [result, keepLoaded] = run(result, name, file, spec, rules, opts);
    catch err
        closeIfNeeded(name, loadedHere);
        rethrow(err);
    end
    if ~keepLoaded
        closeIfNeeded(name, loadedHere);
    end

    if ~isempty(opts.OutputFile)
        writeJson(opts.OutputFile, result);
    end
    fprintf('mapAutosarSwc: %s mode=%s status=%s actions=%d issues=%d validation=%s\n', ...
        name, opts.Mode, result.status, numel(result.actions), ...
        numel(result.issues), result.validation.state);
end

function [result, keepLoaded] = run(result, name, file, spec, rules, opts)
    keepLoaded = false;
    applying = strcmp(opts.Mode, 'apply');
    mapped = isMapped(name);

    result.issues = [checkMappingSpec(spec, rules), checkBlocks(name, spec)];
    if ~strcmp(get_param(name, 'SystemTargetFile'), 'autosar.tlc')
        result.issues{end + 1} = makeIssue('error', 'NOT_AUTOSAR_TARGET', name, ...
            'SystemTargetFile is not autosar.tlc.');
    elseif ~mapped && ~opts.CreateDefault
        result.issues{end + 1} = makeIssue('error', 'NOT_MAPPED', name, ...
            'Model has no AUTOSAR mapping; set CreateDefault to create one.');
    end
    if applying && strcmp(get_param(name, 'Dirty'), 'on')
        result.issues{end + 1} = makeIssue('error', 'UNSAVED_CHANGES', name, ...
            'Save or discard the open changes before applying.');
    end
    if hasErrors(result.issues)
        result.status = 'BLOCKED';
        return
    end

    if mapped
        [plan, planIssues, result.unused] = planChanges(name, spec, rules, opts);
        result.issues = [result.issues, planIssues];
        result.actions = plan;
        if hasErrors(result.issues)
            result.status = 'BLOCKED';
            return
        end
        if isempty(plan)
            result.status = 'IN_SYNC';
            result.validation = validateMapping(name);
            return
        end
    else
        result.actions = {makeAction('createDefaultMapping', name, '', 'default')};
        result.issues{end + 1} = makeIssue('warning', 'PLAN_INCOMPLETE', name, ...
            ['The remaining changes can only be listed after the default ' ...
             'mapping exists.']);
    end
    if ~applying
        result.status = 'CHANGES_PENDING';
        return
    end

    wasOpen = strcmp(get_param(name, 'Open'), 'on');
    try
        if ~mapped
            autosar.api.create(name, 'default');
            [plan, planIssues, result.unused] = ...
                planChanges(name, spec, rules, opts);
            result.issues = [result.issues, planIssues];
            result.actions = [result.actions, plan];
            if hasErrors(planIssues)
                error('mapAutosarSwc:blocked', ...
                    'The specification conflicts with the default mapping.');
            end
        end
        executePlan(name, plan);

        [left, leftIssues, result.unused] = planChanges(name, spec, rules, opts);
        if ~isempty(left) || hasErrors(leftIssues)
            error('mapAutosarSwc:readBack', ...
                '%d change(s) are still pending after apply.', numel(left));
        end
        result.validation = validateMapping(name);
        if opts.RequireValid && ~strcmp(result.validation.state, 'PASS')
            error('mapAutosarSwc:invalid', 'autosar.api.validateModel failed.');
        end
        if opts.Save
            result.backup = backupModel(name, file, opts.BackupDir);
            save_system(name);
            result.saved = true;
        end
    catch err
        close_system(name, 0);
        load_system(file);
        if wasOpen
            open_system(name);
        end
        result.status = 'FAILED_ROLLED_BACK';
        result.issues{end + 1} = makeIssue('error', 'APPLY_FAILED', name, err.message);
        return
    end

    result.status = 'APPLIED';
    if ~opts.Save
        keepLoaded = true;
        result.issues{end + 1} = makeIssue('warning', 'NOT_SAVED', name, ...
            'Changes exist only in this MATLAB session.');
    end
end

%% Checks that do not need a mapping

function issues = checkBlocks(name, spec)
    issues = {};
    sides = {'in', 'Inport'; 'out', 'Outport'};
    for s = 1:2
        blocks = rootBlocks(name, sides{s, 2});
        wanted = {};
        if ~isempty(spec.ports)
            wanted = {spec.ports(strcmp({spec.ports.direction}, sides{s, 1})).block};
        end
        for b = reshape(setdiff(wanted, blocks), 1, [])
            issues{end + 1} = makeIssue('error', 'BLOCK_NOT_FOUND', b{1}, ...
                sprintf('No root %s has this name.', sides{s, 2}));
        end
        for b = reshape(setdiff(blocks, wanted), 1, [])
            issues{end + 1} = makeIssue('warning', 'NOT_IN_SPEC', b{1}, ...
                sprintf('Root %s is not covered by the specification.', sides{s, 2}));
        end
    end
end

%% Planning

function [plan, issues, unused] = planChanges(name, spec, rules, opts)
    props = autosar.api.getAUTOSARProperties(name);
    map = autosar.api.getSimulinkMapping(name);
    reg = createRegistry(props, spec, rules);
    [methods, code, codeIssues] = planCode(props, map, spec);
    [ports, portIssues, used1] = planDataPorts(reg, currentPorts(name, map), spec.ports);
    [calls, callIssues, used2] = planFunctionCalls(reg, props, map, spec.functionCalls);
    [data, dataIssues, used3] = planDataMapping(reg, map, name, spec);
    [runs, runIssues] = planRunnables(props, map, reg.behavior, spec.runnables);
    [irvs, irvIssues] = planTransfers(props, map, reg.behavior, name, spec.dataTransfers);
    plan = [methods, ports, calls, data, runs, irvs, code];
    issues = [codeIssues, portIssues, callIssues, dataIssues, runIssues, irvIssues];

    unused = findUnused(reg, [used1, used2, used3]);
    if opts.RemoveUnused
        for k = 1:numel(unused)
            plan{end + 1} = makeAction('delete', unused{k}, unused{k}, '');
        end
    end
end

function unused = findUnused(reg, used)
    % Ports nobody maps once the plan is applied, and interfaces without port.
    ports = {};
    live = {};
    for name = reg.ports.keys
        port = reg.ports(name{1});
        if strcmp(port.kind, 'other') || any(strcmp(used, name{1}))
            live{end + 1} = port.interface;
        else
            ports{end + 1} = [reg.component '/' name{1}];
        end
    end
    unused = [ports, reshape(setdiff(reg.interfaces.keys, live), 1, [])];
end

function [plan, issues] = planRunnables(props, map, behavior, wanted)
    plan = {};
    issues = {};
    functions = listFunctions(map);
    existing = lastPart(props.find([], 'Runnable', 'PathType', 'FullyQualified'));
    events = props.find([], 'TimingEvent', 'PathType', 'FullyQualified');
    for k = 1:numel(wanted)
        w = wanted(k);
        if ~any(strcmp(functions, w.functionName))
            issues{end + 1} = makeIssue('error', 'FUNCTION_NOT_FOUND', w.functionName, ...
                sprintf('Model functions are: %s.', strjoin(functions, ', ')));
            continue
        end
        [now, method, dataMethod] = map.getFunction(w.functionName);
        nowPath = [behavior '/' now];
        if ~strcmp(now, w.name) && any(strcmp(existing, w.name))
            issues{end + 1} = makeIssue('error', 'RUNNABLE_NAME_TAKEN', w.functionName, ...
                sprintf('Another runnable is already named ''%s''.', w.name));
            continue
        end
        symbol = props.get(nowPath, 'symbol');
        % The symbol comes first: renaming changes the runnable path.
        if ~strcmp(symbol, w.symbol)
            plan{end + 1} = makeAction('setSymbol', nowPath, symbol, w.symbol);
        end
        if ~strcmp(now, w.name)
            plan{end + 1} = makeAction('renameRunnable', nowPath, now, w.name);
        end
        args = propertyArgs(struct('swAddrMethod', w.swAddrMethod, ...
            'swAddrMethodForInternalData', w.internalDataSwAddrMethod), ...
            {'swAddrMethod', 'swAddrMethodForInternalData'});
        if (~isempty(w.swAddrMethod) && ~strcmp(w.swAddrMethod, method)) || ...
                (~isempty(w.internalDataSwAddrMethod) && ...
                 ~strcmp(w.internalDataSwAddrMethod, dataMethod))
            plan{end + 1} = makeAction('mapFunction', w.functionName, ...
                strjoin({char(method), char(dataMethod)}, '|'), w.name, args);
        end
        if ~isempty(w.periodMs)
            [a, i] = checkPeriod(props, events, now, w);
            plan = [plan, a];
            issues = [issues, i];
        end
    end
end

function [plan, issues] = checkPeriod(props, events, runnable, wanted)
    % In a rate-based model the period follows the Simulink rate, so a mismatch
    % is a model problem. In an export-function model the event owns it.
    plan = {};
    issues = {};
    periods = [];
    started = {};
    for k = 1:numel(events)
        if strcmp(lastPart({props.get(events{k}, 'StartOnEvent')}), runnable)
            started{end + 1} = events{k};
            periods(end + 1) = props.get(events{k}, 'Period') * 1000;
        end
    end
    if isempty(periods)
        issues = {makeIssue('error', 'NO_TIMING_EVENT', wanted.functionName, ...
            sprintf('Expected %g ms, but no TimingEvent starts the runnable.', ...
                    wanted.periodMs))};
        return
    end
    wrong = find(abs(periods - wanted.periodMs) > 1e-6 * max(1, wanted.periodMs));
    if startsWith(wanted.functionName, 'ExportedFunction:')
        for k = wrong
            plan{end + 1} = makeAction('setPeriod', started{k}, ...
                sprintf('%g ms', periods(k)), sprintf('%g ms', wanted.periodMs), ...
                {wanted.periodMs / 1000});
        end
    elseif ~isempty(wrong)
        issues = {makeIssue('error', 'PERIOD_MISMATCH', wanted.functionName, ...
            sprintf('Expected %g ms, model has %s ms. Fix the model rate.', ...
                    wanted.periodMs, strjoin(compose('%g', periods), ', ')))};
    end
end

function [plan, issues] = planTransfers(props, map, behavior, name, wanted)
    plan = {};
    issues = {};
    if isempty(wanted)
        return
    end
    irvs = lastPart(props.find(behavior, 'Data', 'PathType', 'FullyQualified'));
    current = cell(1, numel(wanted));
    modes = cell(1, numel(wanted));
    for k = 1:numel(wanted)
        try
            [current{k}, modes{k}] = map.getDataTransfer(transferId(name, wanted(k).source));
        catch err
            issues{end + 1} = makeIssue('error', 'TRANSFER_NOT_FOUND', ...
                                    wanted(k).source, err.message);
        end
    end
    if ~isempty(issues)
        return
    end
    for k = 1:numel(wanted)
        w = wanted(k);
        if ~any(strcmp(irvs, w.irv))
            % A leftover default IRV fails validation, so rename it if possible.
            if ~isempty(current{k}) && sum(strcmp(current, current{k})) == 1 && ...
                    ~any(strcmp({wanted.irv}, current{k}))
                plan{end + 1} = makeAction('renameIrv', [behavior '/' current{k}], ...
                                       current{k}, w.irv);
                current{k} = w.irv;
            else
                plan{end + 1} = makeAction('addIrv', behavior, '', w.irv);
            end
            irvs{end + 1} = w.irv;
        end
        if ~isequal({current{k}, modes{k}}, {w.irv, w.accessMode})
            plan{end + 1} = makeAction('mapDataTransfer', transferId(name, w.source), ...
                [current{k} '|' modes{k}], [w.irv '|' w.accessMode], ...
                {w.irv, w.accessMode});
        end
    end
end

%% Applying

function executePlan(name, plan)
    props = autosar.api.getAUTOSARProperties(name);
    map = autosar.api.getSimulinkMapping(name);
    for k = 1:numel(plan)
        a = plan{k};
        try
            executeAction(name, props, map, a);
        catch err
            error('mapAutosarSwc:action', '%s on ''%s'' failed: %s', ...
                  a.type, a.target, err.message);
        end
    end
end

function executeAction(name, props, map, a)
    [package, short] = splitPath(a.target);
    switch a.type
        case 'addInterface'
            category = struct('data', 'SenderReceiverInterface', ...
                'operation', 'ClientServerInterface', 'parameter', 'ParameterInterface');
            props.addPackageableElement(category.(a.to), package, short, 'IsService', false);
        case 'addElement'
            props.add(a.target, 'DataElements', a.to);
        case 'addOperation'
            props.add(a.target, 'Operations', a.to);
            for k = 1:2:numel(a.args)
                props.add([a.target '/' a.to], 'Arguments', a.args{k}, ...
                          'Direction', a.args{k + 1});
            end
        case 'addPort'
            collection = struct('receiver', 'ReceiverPorts', 'sender', 'SenderPorts', ...
                'client', 'ClientPorts', 'server', 'ServerPorts', ...
                'parameter', 'ParameterReceiverPorts');
            props.add(package, collection.(a.from), short, 'Interface', a.to);
        case 'addSwAddrMethod'
            props.addPackageableElement('SwAddrMethod', package, short, 'SectionType', a.to);
        case 'addIrv'
            props.add(a.target, 'IRV', a.to);
        case {'renamePort', 'renameRunnable', 'renameIrv'}
            props.set(a.target, 'Name', a.to);
        case 'setInterface'
            props.set(a.target, 'Interface', a.to);
        case 'setSymbol'
            props.set(a.target, 'symbol', a.to);
        case 'setTrigger'
            props.set(a.target, 'Trigger', a.to);
        case 'setPeriod'
            props.set(a.target, 'Period', a.args{1});
        case 'setInternalDataPackaging'
            map.setInternalDataPackaging(a.to);
        case {'mapInport', 'mapOutport', 'mapFunctionCaller', 'mapDataTransfer'}
            map.(a.type)(a.target, a.args{:});
        case {'mapFunction', 'mapParameter'}
            map.(a.type)(a.target, a.to, a.args{:});
        case 'addSignal'
            map.addSignal(signalPort(name, a.target));
        case 'mapSignal'
            map.mapSignal(signalPort(name, a.target), a.to, a.args{:});
        case 'mapState'
            map.mapState([name '/' a.target], a.state, a.to, a.args{:});
        case 'mapDataStore'
            map.mapDataStore([name '/' a.target], a.to, a.args{:});
        case 'delete'
            props.delete(a.target);
        otherwise
            error('mapAutosarSwc:unknownAction', 'Unknown action %s.', a.type);
    end
end

function out = validateMapping(name)
    out = struct('state', 'PASS', 'messages', {{}});
    try
        autosar.api.validateModel(name);
    catch err
        out.state = 'FAIL';
        out.messages = collectMessages(err);
    end
end

function messages = collectMessages(err)
    messages = {err.message};
    for k = 1:numel(err.cause)
        messages = [messages, collectMessages(err.cause{k})];
    end
end

function target = backupModel(name, file, folder)
    if isempty(folder)
        folder = fullfile(fileparts(file), 'autosar_mapping_backup');
    end
    if ~isfolder(folder)
        mkdir(folder);
    end
    [~, ~, ext] = fileparts(file);
    stamp = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss_SSS'));
    target = fullfile(folder, [name '_' stamp ext]);
    copyfile(file, target);
end

%% Helpers

function [package, short] = splitPath(path)
    cut = find(path == '/', 1, 'last');
    package = path(1:cut - 1);
    short = path(cut + 1:end);
end

function id = transferId(name, source)
    % Rate Transition blocks are given relative to the model; lines by name.
    id = source;
    if getSimulinkBlockHandle([name '/' source]) > 0
        id = [name '/' source];
    end
end

function yes = hasErrors(issues)
    yes = any(cellfun(@(i) strcmp(i.severity, 'error'), issues));
end

function opts = applyDefaults(opts)
    here = fileparts(mfilename('fullpath'));
    defaults = struct('Mode', 'preview', 'Save', false, 'CreateDefault', false, ...
        'RemoveUnused', false, 'RequireValid', true, ...
        'RulesFile', fullfile(here, '..', 'rules', 'autosar_rules.json'), ...
        'BackupDir', '', 'OutputFile', '');
    unknown = setdiff(fieldnames(opts), fieldnames(defaults));
    if ~isempty(unknown)
        error('mapAutosarSwc:unknownOption', 'Unknown option: %s', ...
              strjoin(unknown, ', '));
    end
    names = fieldnames(defaults);
    for k = 1:numel(names)
        if ~isfield(opts, names{k})
            opts.(names{k}) = defaults.(names{k});
        end
    end
    if ~any(strcmp(opts.Mode, {'preview', 'apply'}))
        error('mapAutosarSwc:badMode', 'Mode must be ''preview'' or ''apply''.');
    end
end
