function result = checkSummary(root, opts)
%CHECKSUMMARY Check the written summary against the models.
%   RESULT = CHECKSUMMARY(ROOT) checks the summary file of the project ROOT.
%   RESULT = CHECKSUMMARY(ROOT, OPTS) accepts the options of SCANPROJECT;
%   OutputFile then receives RESULT as JSON.
%
%   RESULT.status is 'PASS' or 'FAIL'. RESULT.issues{k} has the fields file,
%   code and detail. Codes:
%     NO_FILE                 the summary file is missing
%     NO_ENTRY, OUTDATED      entry is missing or older than the model
%     DUPLICATE_ENTRY         more than one entry for the same model
%     ORPHAN                  entry of a model that no longer exists
%     UNREADABLE              model file cannot be read
%     UNSAVED, OTHER_FILE     loaded model differs from the file on disk
%     PLACEHOLDER             template text was left in
%     NO_CITATION             the entry cites no block of its model
%     BAD_SID                 a cited block does not exist
%
%   The check proves that cited blocks exist, not that the text is right.
%   Models are loaded to resolve the citations, and closed again unless they
%   were already loaded. Nothing is changed or saved.
%
%   Example:
%     r = checkSummary('C:/work/Vehicle');
%
%   Requires Simulink. See also SCANPROJECT.

    if nargin < 2
        opts = struct();
    end
    scanOpts = opts;
    outputFile = '';
    if isfield(opts, 'OutputFile')
        outputFile = char(opts.OutputFile);
        scanOpts = rmfield(opts, 'OutputFile');
    end
    scan = scanProject(root, scanOpts);

    loadedBefore = loadedDiagrams();
    restore = onCleanup(@() closeNew(loadedBefore));

    [entries, text] = readEntries(scan.summaryFile);
    issues = checkFile(scan, entries, text);
    for k = 1:numel(scan.models)
        issues = [issues, checkModel(scan.models{k}, entries)]; %#ok<AGROW>
    end

    result = struct('schemaVersion', 2, 'status', 'PASS', ...
        'summaryFile', scan.summaryFile, 'models', numel(scan.models), ...
        'issues', {issues});
    if ~isempty(issues)
        result.status = 'FAIL';
    end
    if ~isempty(outputFile)
        writeText(outputFile, jsonencode(result, 'PrettyPrint', true));
    end
    fprintf('checkSummary: status=%s issues=%d\n', result.status, numel(issues));
    for k = 1:numel(issues)
        fprintf('  %-17s %s  %s\n', issues{k}.code, issues{k}.file, ...
            issues{k}.detail);
    end
end

function issues = checkFile(scan, entries, text)
    [~, name, extension] = fileparts(scan.summaryFile);
    name = [name extension];
    if ~isfile(scan.summaryFile)
        issues = {issue(name, 'NO_FILE', '')};
        return
    end
    issues = [checkPlaceholders(name, text), checkCitations(scan, name, text)];
    known = cellfun(@(m) m.file, scan.models, 'UniformOutput', false);
    files = unique({entries.file});
    for k = 1:numel(files)
        if ~any(strcmp(files{k}, known))
            issues{end + 1} = issue(files{k}, 'ORPHAN', ''); %#ok<AGROW>
        end
        if nnz(strcmp({entries.file}, files{k})) > 1
            issues{end + 1} = issue(files{k}, 'DUPLICATE_ENTRY', ''); %#ok<AGROW>
        end
    end
end

function issues = checkModel(m, entries)
    issues = cell(1, 0);
    switch m.state
        case 'UNREADABLE'
            issues = {issue(m.file, 'UNREADABLE', m.error)};
            return
        case 'NEW'
            issues = {issue(m.file, 'NO_ENTRY', '')};
            return
        case {'CHANGED', 'DEPENDENCY_CHANGED'}
            issues = {issue(m.file, 'OUTDATED', m.state)};
    end
    if any(strcmp(m.session, {'UNSAVED', 'OTHER_FILE'}))
        issues{end + 1} = issue(m.file, m.session, '');
    end
    entry = entries(strcmp({entries.file}, m.file));
    if ~any(startsWith(findSids(entry(1).text), [m.name ':']))
        issues{end + 1} = issue(m.file, 'NO_CITATION', '');
    end
end

function issues = checkPlaceholders(file, text)
    left = unique(regexp(text, '\{\{.*?\}\}', 'match'));
    issues = cellfun(@(t) issue(file, 'PLACEHOLDER', t), left, ...
        'UniformOutput', false);
end

function sids = findSids(text)
    sids = unique(regexp(text, '(?<=`)[A-Za-z]\w*(:\d+)+(?=`)', 'match'));
end

function issues = checkCitations(scan, file, text)
    issues = cell(1, 0);
    sids = findSids(text);
    for k = 1:numel(sids)
        reason = checkSid(scan, sids{k});
        if ~isempty(reason)
            issues{end + 1} = issue(file, 'BAD_SID', ...
                [sids{k} ': ' reason]); %#ok<AGROW>
        end
    end
end

function reason = checkSid(scan, sid)
    name = strtok(sid, ':');
    names = cellfun(@(m) m.name, scan.models, 'UniformOutput', false);
    hit = find(strcmp(names, name), 1);
    if isempty(hit)
        reason = 'no such model in the project';
        return
    end
    reason = '';
    try
        if ~bdIsLoaded(name)
            load_system(fullfile(scan.root, scan.models{hit}.file));
        end
        Simulink.ID.getHandle(sid);
    catch err
        reason = err.message;
    end
end

function item = issue(file, code, detail)
    item = struct('file', file, 'code', code, 'detail', detail);
end

function names = loadedDiagrams()
    handles = Simulink.allBlockDiagrams();
    names = arrayfun(@(h) get_param(h, 'Name'), reshape(handles, 1, []), ...
        'UniformOutput', false);
end

function closeNew(before)
    opened = reshape(setdiff(loadedDiagrams(), before), 1, []);
    for k = 1:numel(opened)
        if bdIsLoaded(opened{k})
            close_system(opened{k}, 0);
        end
    end
end
