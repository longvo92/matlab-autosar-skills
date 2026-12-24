function result = checkSummary(root, opts)
%CHECKSUMMARY Check the written summaries against the models.
%   RESULT = CHECKSUMMARY(ROOT) checks every summary of the project ROOT.
%   RESULT = CHECKSUMMARY(ROOT, OPTS) accepts the options of SCANPROJECT;
%   OutputFile then receives RESULT as JSON.
%
%   RESULT.status is 'PASS' or 'FAIL'. RESULT.issues{k} has the fields file,
%   code and detail. Codes:
%     NO_SUMMARY, OUTDATED    summary is missing or older than the model
%     UNREADABLE              model file cannot be read
%     UNSAVED, OTHER_FILE     loaded model differs from the file on disk
%     PLACEHOLDER             template text was left in
%     NO_CITATION             the summary cites no block at all
%     BAD_SID                 a cited block does not exist
%     PORT_NOT_COVERED        a root port is not mentioned
%     NAME_NOT_COVERED        a name matching NamePattern is not mentioned
%     NO_OVERVIEW             README.md of the summary folder is missing
%     NOT_IN_OVERVIEW         README.md does not link the summary
%     ORPHAN                  summary of a model that no longer exists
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

    issues = checkOverview(scan);
    for k = 1:numel(scan.models)
        issues = [issues, checkModel(scan, scan.models{k})]; %#ok<AGROW>
    end
    issues = [issues, findOrphans(scan)];

    result = struct('schemaVersion', 1, 'status', 'PASS', ...
        'summaryFolder', scan.summaryFolder, 'models', numel(scan.models), ...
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

function issues = checkOverview(scan)
    file = fullfile(scan.summaryFolder, 'README.md');
    if ~isfile(file)
        issues = {issue('README.md', 'NO_OVERVIEW', '')};
        return
    end
    text = fileread(file, 'Encoding', 'UTF-8');
    issues = checkPlaceholders('README.md', text);
    issues = [issues, checkCitations(scan, 'README.md', text)];
    for k = 1:numel(scan.models)
        m = scan.models{k};
        link = strrep(m.summary, ' ', '%20');
        if ~strcmp(m.state, 'UNREADABLE') && ~contains(text, ['(' link ')'])
            issues{end + 1} = issue('README.md', 'NOT_IN_OVERVIEW', ...
                link); %#ok<AGROW>
        end
    end
end

function issues = checkModel(scan, m)
    switch m.state
        case 'UNREADABLE'
            issues = {issue(m.file, 'UNREADABLE', m.error)};
            return
        case 'NEW'
            issues = {issue(m.summary, 'NO_SUMMARY', '')};
            return
        case 'UNCHANGED'
            issues = {};
        otherwise
            issues = {issue(m.summary, 'OUTDATED', m.state)};
    end
    if any(strcmp(m.session, {'UNSAVED', 'OTHER_FILE'}))
        issues{end + 1} = issue(m.file, m.session, '');
    end

    text = fileread(fullfile(scan.summaryFolder, m.summary), ...
        'Encoding', 'UTF-8');
    issues = [issues, checkPlaceholders(m.summary, text), ...
        checkCitations(scan, m.summary, text)];
    if isempty(findSids(text))
        issues{end + 1} = issue(m.summary, 'NO_CITATION', '');
    end
    ports = [reshape(m.inports, 1, []), reshape(m.outports, 1, [])];
    issues = [issues, ...
        checkMentioned(m.summary, text, ports, 'PORT_NOT_COVERED'), ...
        checkMentioned(m.summary, text, m.names, 'NAME_NOT_COVERED')];
end

function issues = checkMentioned(file, text, names, code)
    names = unique(names);
    lost = names(~cellfun(@(n) contains(text, ['`' n '`']), names));
    issues = cellfun(@(n) issue(file, code, n), reshape(lost, 1, []), ...
        'UniformOutput', false);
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

function issues = findOrphans(scan)
    issues = cell(1, 0);
    [ok, folder] = fileattrib(scan.summaryFolder);
    if ~ok
        return
    end
    known = cellfun(@(m) m.summary, scan.models, 'UniformOutput', false);
    found = dir(fullfile(folder.Name, '**', '*.md'));
    for k = 1:numel(found)
        full = fullfile(found(k).folder, found(k).name);
        relative = strrep(full(numel(folder.Name) + 2:end), '\', '/');
        front = readFrontMatter(full);
        if ~isempty(front.model) && ~any(strcmp(relative, known))
            issues{end + 1} = issue(relative, 'ORPHAN', ...
                front.file); %#ok<AGROW>
        end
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
