function report = inspectModel(model, opts)
%INSPECTMODEL Read-only structural report of a Simulink model.
%   REPORT = INSPECTMODEL(MODEL) inspects a model name or .slx/.mdl path.
%   REPORT = INSPECTMODEL(MODEL, OPTS) accepts a struct with the fields:
%     OutputFile  JSON file to write ('' = do not write)          default ''
%     Compile     compile the model to resolve types and rates    default false
%
%   The model is never modified or saved. A model that was not loaded before
%   the call is closed again.
%
%   REPORT.status is 'OK', or 'PARTIAL' when a section could not be read; the
%   reason is then in REPORT.sectionErrors and the section must not be treated
%   as empty.
%
%   Example:
%     r = inspectModel('SpdCtrl.slx', struct('OutputFile', 'SpdCtrl.json'));
%
%   Requires Simulink. The AUTOSAR section requires AUTOSAR Blockset.

    if nargin < 2
        opts = struct();
    end
    opts = applyDefaults(opts, struct('OutputFile', '', 'Compile', false));

    [name, file, closeModel] = loadModel(char(model)); %#ok<ASGLU> closes on exit

    report = struct();
    report.schemaVersion = 1;
    report.status = 'OK';
    report.sectionErrors = {};

    sections = { ...
        'model',        @() readModelInfo(name, file); ...
        'config',       @() readConfig(name); ...
        'inports',      @() readPorts(name, 'Inport'); ...
        'outports',     @() readPorts(name, 'Outport'); ...
        'compiled',     @() readCompiled(name, opts.Compile); ...
        'subsystems',   @() readSubsystems(name); ...
        'blockCounts',  @() readBlockCounts(name); ...
        'dependencies', @() readDependencies(name); ...
        'dataStores',   @() readDataStores(name); ...
        'autosar',      @() readAutosar(name)};

    for k = 1:size(sections, 1)
        key = sections{k, 1};
        try
            report.(key) = sections{k, 2}();
        catch err
            report.(key) = [];
            report.sectionErrors{end + 1} = struct( ...
                'section', key, 'identifier', err.identifier, ...
                'message', err.message);
            report.status = 'PARTIAL';
        end
    end

    if ~isempty(opts.OutputFile)
        writeJson(opts.OutputFile, report);
    end
    fprintf('inspectModel: %s status=%s\n', name, report.status);
end

function info = readModelInfo(name, file)
    info = struct( ...
        'name', name, ...
        'file', file, ...
        'modelVersion', get_param(name, 'ModelVersion'), ...
        'savedInRelease', '', ...
        'currentRelease', ['R' version('-release')], ...
        'dirty', strcmp(get_param(name, 'Dirty'), 'on'));
    if ~isempty(file)
        mdl = Simulink.MDLInfo(file);
        info.savedInRelease = mdl.ReleaseName;
    end
end

function cfg = readConfig(name)
    params = {'SystemTargetFile', 'SolverType', 'Solver', 'FixedStep', ...
              'EnableMultiTasking', 'ProdHWDeviceType', 'TargetLang'};
    cfg = struct();
    for k = 1:numel(params)
        cfg.(params{k}) = get_param(name, params{k});
    end
end

function ports = readPorts(name, blockType)
    blocks = find_system(name, 'SearchDepth', 1, 'BlockType', blockType);
    ports = cell(1, numel(blocks));
    for k = 1:numel(blocks)
        b = blocks{k};
        p = struct( ...
            'block', get_param(b, 'Name'), ...
            'port', str2double(get_param(b, 'Port')), ...
            'isBusElement', strcmp(get_param(b, 'IsBusElementPort'), 'on'), ...
            'dataType', get_param(b, 'OutDataTypeStr'), ...
            'dimensions', get_param(b, 'PortDimensions'), ...
            'sampleTime', get_param(b, 'SampleTime'), ...
            'min', get_param(b, 'OutMin'), ...
            'max', get_param(b, 'OutMax'), ...
            'unit', get_param(b, 'Unit'));
        if strcmp(blockType, 'Inport')
            p.functionCall = strcmp(get_param(b, 'OutputFunctionCall'), 'on');
        end
        if p.isBusElement
            p.portName = get_param(b, 'PortName');
            p.element = get_param(b, 'Element');
        end
        ports{k} = p;
    end
end

function out = readCompiled(name, doCompile)
    if ~doCompile
        out = struct('state', 'NOT_RUN', 'ports', {{}});
        return
    end
    feval(name, [], [], [], 'compile');
    terminate = onCleanup(@() feval(name, [], [], [], 'term'));
    blocks = [find_system(name, 'SearchDepth', 1, 'BlockType', 'Inport'); ...
              find_system(name, 'SearchDepth', 1, 'BlockType', 'Outport')];
    ports = cell(1, numel(blocks));
    for k = 1:numel(blocks)
        types = get_param(blocks{k}, 'CompiledPortDataTypes');
        dims = get_param(blocks{k}, 'CompiledPortDimensions');
        if strcmp(get_param(blocks{k}, 'BlockType'), 'Inport')
            side = 'Outport';
        else
            side = 'Inport';
        end
        ports{k} = struct( ...
            'block', get_param(blocks{k}, 'Name'), ...
            'dataType', strjoin(types.(side), ','), ...
            'dimensions', dims.(side), ...
            'sampleTime', {get_param(blocks{k}, 'CompiledSampleTime')});
    end
    out = struct('state', 'OK', 'ports', {ports});
end

function subs = readSubsystems(name)
    blocks = findAll(name, 'BlockType', 'SubSystem');
    subs = cell(1, numel(blocks));
    for k = 1:numel(blocks)
        b = blocks{k};
        subs{k} = struct( ...
            'path', getfullname(b), ...
            'atomic', strcmp(get_param(b, 'TreatAsAtomicUnit'), 'on'), ...
            'stateflow', ~strcmp(get_param(b, 'SFBlockType'), 'NONE'), ...
            'libraryBlock', get_param(b, 'ReferenceBlock'));
    end
end

function counts = readBlockCounts(name)
    types = get_param(findAll(name, 'Type', 'Block'), 'BlockType');
    if isempty(types)
        counts = {};
        return
    end
    [u, ~, idx] = unique(cellstr(types));
    n = accumarray(idx, 1);
    counts = arrayfun(@(k) struct('blockType', u{k}, 'count', n(k)), ...
                      1:numel(u), 'UniformOutput', false);
end

function deps = readDependencies(name)
    refs = findAll(name, 'BlockType', 'ModelReference');
    refNames = cellfun(@(b) get_param(b, 'ModelName'), refs, ...
                       'UniformOutput', false);
    deps = struct( ...
        'dataDictionary', get_param(name, 'DataDictionary'), ...
        'usesBaseWorkspace', ...
            strcmp(get_param(name, 'EnableAccessToBaseWorkspace'), 'on'), ...
        'referencedModels', {reshape(unique(refNames), 1, [])});
end

function stores = readDataStores(name)
    blocks = findAll(name, 'BlockType', 'DataStoreMemory');
    stores = cell(1, numel(blocks));
    for k = 1:numel(blocks)
        stores{k} = struct( ...
            'path', getfullname(blocks{k}), ...
            'name', get_param(blocks{k}, 'DataStoreName'), ...
            'dataType', get_param(blocks{k}, 'OutDataTypeStr'));
    end
end

function ar = readAutosar(name)
    ar = struct('state', 'NOT_AUTOSAR_TARGET');
    if ~strcmp(get_param(name, 'SystemTargetFile'), 'autosar.tlc')
        return
    end
    try
        props = autosar.api.getAUTOSARProperties(name);
        map = autosar.api.getSimulinkMapping(name);
    catch err
        if strcmp(err.identifier, ...
                  'Simulink:Engine:RTWCGAutosarEmptyConfigurationError')
            ar.state = 'NOT_MAPPED';
            return
        end
        rethrow(err);
    end

    ar.state = 'MAPPED';
    ar.component = props.get('XmlOptions', 'ComponentQualifiedName');
    ar.ports = [readPortMapping(name, map, 'Inport'), ...
                readPortMapping(name, map, 'Outport')];

    ar.functions = cellfun(@(f) struct('functionName', f, ...
        'runnable', map.getFunction(f)), listFunctions(map), 'UniformOutput', false);
    ar.functionCallers = cellfun(@(f) readCaller(map, f), ...
        toRow(map.find('FunctionCallers')), 'UniformOutput', false);
    parameters = [toRow(map.find('ModelParameters')), ...
                  toRow(map.find('ModelParameterArguments'))];
    ar.parameters = cellfun(@(p) struct('parameter', p, ...
        'role', map.getParameter(p), ...
        'swCalibrationAccess', map.getParameter(p, 'SwCalibrationAccess')), ...
        parameters, 'UniformOutput', false);
    ar.signals = arrayfun(@(h) struct( ...
        'source', sprintf('%s:%d', get_param(h, 'Parent'), get_param(h, 'PortNumber')), ...
        'role', map.getSignal(h), 'shortName', map.getSignal(h, 'ShortName')), ...
        reshape(map.find('Signals'), 1, []), 'UniformOutput', false);
    ar.states = cellfun(@(b) struct('block', b, 'role', map.getState(b)), ...
        toRow(map.find('States')), 'UniformOutput', false);
    ar.dataStores = cellfun(@(b) struct('block', b, 'role', map.getDataStore(b), ...
        'shortName', map.getDataStore(b, 'ShortName')), ...
        toRow(map.find('DataStores')), 'UniformOutput', false);

    runnables = props.find([], 'Runnable', 'PathType', 'FullyQualified');
    ar.runnables = cellfun(@(p) struct('path', p, ...
        'symbol', props.get(p, 'symbol')), runnables, 'UniformOutput', false);

    events = props.find([], 'TimingEvent', 'PathType', 'FullyQualified');
    ar.timingEvents = cellfun(@(p) struct('path', p, ...
        'periodSeconds', props.get(p, 'Period'), ...
        'runnable', props.get(p, 'StartOnEvent')), events, ...
        'UniformOutput', false);

    ar.interfaces = props.find([], 'SenderReceiverInterface', ...
                               'PathType', 'FullyQualified');
end

function caller = readCaller(map, name)
    [port, operation] = map.getFunctionCaller(name);
    caller = struct('functionName', name, 'port', port, 'operation', operation);
end

function names = listFunctions(map)
    % find lists Simulink Functions by block path; getFunction needs their name.
    names = toRow(map.find('Functions'));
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

function row = toRow(names)
    if isempty(names)
        row = {};
    else
        row = reshape(cellstr(names), 1, []);
    end
end

function ports = readPortMapping(name, map, blockType)
    blocks = find_system(name, 'SearchDepth', 1, 'BlockType', blockType);
    if strcmp(blockType, 'Inport')  % function-call triggers carry no data
        blocks = blocks(strcmp(get_param(blocks, 'OutputFunctionCall'), 'off'));
    end
    ports = cell(1, numel(blocks));
    for k = 1:numel(blocks)
        block = get_param(blocks{k}, 'Name');
        [port, element, mode] = map.(['get' blockType])(block);
        ports{k} = struct('block', block, 'direction', blockType, ...
            'port', port, 'element', element, 'accessMode', mode);
    end
end

function blocks = findAll(name, varargin)
    % Masks are searched; library links are reported, not descended into.
    blocks = find_system(name, 'LookUnderMasks', 'all', ...
        'MatchFilter', @Simulink.match.allVariants, varargin{:});
end

function [name, file, cleanup] = loadModel(model)
    [~, name] = fileparts(model);
    cleanup = [];
    if bdIsLoaded(name)
        file = get_param(name, 'FileName');
        if any(model == '/' | model == '\' | model == '.')
            wanted = dir(model);
            if isempty(wanted)
                error('inspectModel:notFound', 'Model not found: %s', model);
            end
            if ~strcmpi(fullfile(wanted(1).folder, wanted(1).name), file)
                error('inspectModel:shadowed', ...
                    ['A different model named ''%s'' is already loaded ' ...
                     'from ''%s''.'], name, file);
            end
        end
    else
        load_system(model);
        cleanup = onCleanup(@() close_system(name, 0));
        file = get_param(name, 'FileName');
    end
end

function opts = applyDefaults(opts, defaults)
    unknown = setdiff(fieldnames(opts), fieldnames(defaults));
    if ~isempty(unknown)
        error('inspectModel:unknownOption', 'Unknown option: %s', ...
              strjoin(unknown, ', '));
    end
    names = fieldnames(defaults);
    for k = 1:numel(names)
        if ~isfield(opts, names{k})
            opts.(names{k}) = defaults.(names{k});
        end
    end
end

function writeJson(file, data)
    fid = fopen(file, 'w', 'n', 'UTF-8');
    if fid < 0
        error('inspectModel:cannotWrite', 'Cannot write %s', file);
    end
    closeFile = onCleanup(@() fclose(fid));
    fprintf(fid, '%s\n', jsonencode(data, 'PrettyPrint', true));
end
