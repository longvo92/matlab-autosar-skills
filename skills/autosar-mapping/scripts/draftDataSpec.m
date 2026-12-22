function result = draftDataSpec(model, opts)
%DRAFTDATASPEC Draft the data sections of a mapping specification from names.
%   RESULT = DRAFTDATASPEC(MODEL) classifies the items of an AUTOSAR-mapped
%   model with the patterns in the rules file:
%     calibrationPattern  (*_C)   parameter: calibration, ReadWrite
%     measurementPattern  (*_MP)  signal, state or data store: ReadOnly
%   Everything else (constants, enumerations, ordinary signals) is left out and
%   therefore keeps its current mapping. The model is not modified.
%   RESULT = DRAFTDATASPEC(MODEL, OPTS) accepts a struct with the fields:
%     OutputFile  .json or .xlsx to write; must not exist       default ''
%     RulesFile   rules JSON            default ../rules/autosar_rules.json
%
%   RESULT.spec is the input for mapAutosarSwc. RESULT.skipped lists items that
%   match a pattern but cannot be mapped, with the reason. Blocks inside library
%   links and Stateflow data are not searched.
%
%   Example:
%     draftDataSpec('SpdCtrl.slx', struct('OutputFile', 'SpdCtrl_data.json'));
%     mapAutosarSwc('SpdCtrl.slx', 'SpdCtrl_data.json');

    here = fileparts(mfilename('fullpath'));
    defaults = struct('OutputFile', '', ...
        'RulesFile', fullfile(here, '..', 'rules', 'autosar_rules.json'));
    if nargin < 2
        opts = struct();
    end
    unknown = setdiff(fieldnames(opts), fieldnames(defaults));
    if ~isempty(unknown)
        error('draftDataSpec:unknownOption', 'Unknown option: %s', strjoin(unknown, ', '));
    end
    for f = reshape(fieldnames(opts), 1, [])
        defaults.(f{1}) = opts.(f{1});
    end
    opts = defaults;
    if ~isempty(opts.OutputFile) && isfile(opts.OutputFile)
        error('draftDataSpec:exists', '%s already exists.', opts.OutputFile);
    end
    rules = readRules(opts.RulesFile);

    [name, ~, loadedHere] = loadModel(char(model));
    closeModel = onCleanup(@() closeIfNeeded(name, loadedHere));
    map = autosar.api.getSimulinkMapping(name);
    map.find('Inports');  % fails here if the model has no mapping

    result = struct('model', name);
    [result.spec, result.skipped] = draftData(name, map, rules);
    parameters = result.spec.parameters;
    measurements = result.spec.measurements;
    stores = result.spec.dataStores;
    found = numel(parameters) + numel(measurements) + numel(stores);
    if ~isempty(opts.OutputFile) && found > 0
        writeMappingSpec(opts.OutputFile, result.spec);
    end
    fprintf('draftDataSpec: %s calibrations=%d measurements=%d dataStores=%d skipped=%d\n', ...
            name, numel(parameters), numel(measurements), numel(stores), ...
            numel(result.skipped));
    for k = 1:numel(result.skipped)
        fprintf('  skipped %s (%s): %s\n', result.skipped{k}.name, ...
                result.skipped{k}.source, result.skipped{k}.reason);
    end
end
