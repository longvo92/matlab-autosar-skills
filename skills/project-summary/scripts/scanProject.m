function scan = scanProject(root, opts)
%SCANPROJECT List the Simulink models of a project and what needs a summary.
%   SCAN = SCANPROJECT(ROOT) scans the folder ROOT for .slx and .mdl files.
%   SCAN = SCANPROJECT(ROOT, OPTS) accepts a struct with the fields:
%     SummaryFile    the summary, one Markdown file
%                                              default ROOT/docs/model-summary.md
%     OutputFile     JSON file to write ('' = do not write)       default ''
%     Exclude        cell array of folder names to skip           default {}
%
%   Only file metadata is read: no model is loaded, changed or saved.
%   SCAN.models is ordered so that a model comes after everything it uses.
%
%   models{k}.state:
%     NEW                 the summary has no entry for it yet
%     CHANGED             the model file changed after its entry was written
%     DEPENDENCY_CHANGED  only something the model uses has changed
%     UNCHANGED           the entry is up to date
%     UNREADABLE          the file is not a readable model
%   SCAN.status is 'PARTIAL' when a file is unreadable, else 'OK'.
%
%   Example:
%     s = scanProject('C:/work/Vehicle', struct('OutputFile', 'scan.json'));
%
%   Requires Simulink. See also CHECKSUMMARY.

    if nargin < 2
        opts = struct();
    end
    root = absoluteFolder(char(root));
    opts = applyDefaults(opts, struct( ...
        'SummaryFile', fullfile(root, 'docs', 'model-summary.md'), ...
        'OutputFile', '', 'Exclude', {{}}));

    files = listModelFiles(root, cellstr(opts.Exclude));
    models = cellfun(@(f) readModel(root, f), files, 'UniformOutput', false);
    names = cellfun(@(m) m.name, models, 'UniformOutput', false);

    for k = 1:numel(models)
        models{k}.uses = cellfun(@(u) resolveUse(u, names, models), ...
            models{k}.uses, 'UniformOutput', false);
        models{k}.duplicateName = nnz(strcmp(names, names{k})) > 1;
    end
    [models, order] = addFingerprints(models, names);
    models = addUsedBy(models(order));
    entries = readEntries(char(opts.SummaryFile));
    models = cellfun(@(m) addState(m, entries), models, 'UniformOutput', false);

    states = cellfun(@(m) m.state, models, 'UniformOutput', false);
    scan = struct( ...
        'schemaVersion', 2, ...
        'status', 'OK', ...
        'root', slashes(root), ...
        'projectFiles', {listProjectFiles(root)}, ...
        'summaryFile', slashes(char(opts.SummaryFile)), ...
        'models', {models});
    if any(strcmp(states, 'UNREADABLE'))
        scan.status = 'PARTIAL';
    end

    if ~isempty(opts.OutputFile)
        writeText(char(opts.OutputFile), ...
            jsonencode(scan, 'PrettyPrint', true));
    end
    printScan(scan);
end

function files = listModelFiles(root, exclude)
    found = [dir(fullfile(root, '**', '*.slx')); ...
             dir(fullfile(root, '**', '*.mdl'))];
    found = found(~[found.isdir]);
    files = cell(1, 0);
    for k = 1:numel(found)
        full = fullfile(found(k).folder, found(k).name);
        folders = strsplit(slashes(found(k).folder(numel(root) + 1:end)), '/');
        skip = strcmp(folders, 'slprj') | endsWith(folders, '_rtw') ...
            | startsWith(folders, '.') | ismember(folders, exclude);
        if ~any(skip)
            files{end + 1} = full; %#ok<AGROW>
        end
    end
    files = sort(files);
end

function files = listProjectFiles(root)
    found = dir(fullfile(root, '*.prj'));
    files = {found.name};
end

function m = readModel(root, file)
    [~, name] = fileparts(file);
    m = struct( ...
        'name', name, ...
        'file', slashes(file(numel(root) + 2:end)), ...
        'kind', '', ...
        'description', '', ...
        'release', '', ...
        'inports', {{}}, ...
        'outports', {{}}, ...
        'uses', {{}}, ...
        'usesKnown', true, ...
        'usedBy', {{}}, ...
        'session', sessionState(name, file), ...
        'source', hashBytes(readBytes(file)), ...
        'fingerprint', '', ...
        'duplicateName', false, ...
        'state', '', ...
        'error', '');
    try
        info = Simulink.MDLInfo(file);
        m.kind = info.BlockDiagramType;  % empty when the file is not a model
        if isempty(m.kind)
            m.error = 'Not a readable Simulink file';
            return
        end
        m.description = info.Description;
        m.release = info.ReleaseName;
        if info.IsLibrary  % MDLInfo has no interface and no links for these
            [m.uses, m.usesKnown] = readLibraryUses(file, name);
            return
        end
        m.inports = {info.Interface.Inports.Name};
        m.outports = {info.Interface.Outports.Name};
        m.uses = readUses(info.Interface.ExternalFileReference, name);
    catch err
        m.kind = '';
        m.usesKnown = false;
        m.error = err.message;
    end
end

function uses = readUses(refs, owner)
    types = struct('Model_Block', 'model', 'Library_Link', 'library', ...
                   'SubsystemReference_Block', 'subsystem');
    uses = cell(1, numel(refs));
    for k = 1:numel(refs)
        type = refs(k).Type;
        if isfield(types, type)
            type = types.(type);
        end
        target = strtok(refs(k).Reference, '/');
        uses{k} = makeUse(type, target, refs(k).Reference, refs(k).Path, ...
            [owner ':' refs(k).SID]);
    end
end

function [uses, known] = readLibraryUses(file, owner)
    uses = cell(1, 0);
    known = endsWith(file, '.slx', 'IgnoreCase', true);
    if ~known
        return
    end
    texts = readModelText(file);
    types = struct('SourceBlock', 'library', 'ModelNameDialog', 'model', ...
                   'ReferencedSubsystem', 'subsystem');
    for k = 1:numel(texts)
        blocks = strsplit(texts{k}, '<Block ');
        for n = 2:numel(blocks)
            link = regexp(blocks{n}, ['<P Name="(SourceBlock|' ...
                'ModelNameDialog|ReferencedSubsystem)">([^<]+)</P>'], ...
                'tokens', 'once');
            if isempty(link)
                continue
            end
            id = regexp(blocks{n}, 'SID="([\d:]+)"', 'tokens', 'once');
            title = regexp(blocks{n}, 'Name="([^"]*)"', 'tokens', 'once');
            reference = unescape(link{2});
            uses{end + 1} = makeUse(types.(link{1}), ...
                strtok(reference, '/'), reference, unescape(title{1}), ...
                [owner ':' id{1}]); %#ok<AGROW>
        end
    end
end

function use = makeUse(type, target, reference, block, sid)
    use = struct( ...
        'type', type, ...
        'name', regexprep(target, '\.(slx|mdl|slxp|mdlp)$', ''), ...
        'reference', reference, ...
        'block', block, ...
        'sid', sid, ...
        'location', '', ...
        'file', '');
end

function text = unescape(text)
    text = strrep(text, '&#xA;', newline);
    text = strrep(strrep(text, '&lt;', '<'), '&gt;', '>');
    text = strrep(strrep(text, '&quot;', '"'), '&amp;', '&');
end

function use = resolveUse(use, names, models)
    hit = find(strcmp(names, use.name));
    if ~isempty(hit)
        use.location = 'PROJECT';
        if isscalar(hit)
            use.file = models{hit}.file;
        end
        return
    end
    onPath = which(use.name);
    if isempty(onPath)
        use.location = 'MISSING';
    else
        use.location = 'EXTERNAL';
        use.file = slashes(onPath);
    end
end

function state = sessionState(name, file)
% The MCP tools read the loaded model, the hash is taken from the file.
    if ~bdIsLoaded(name)
        state = 'NOT_LOADED';
    elseif ~strcmpi(slashes(get_param(name, 'FileName')), slashes(file))
        state = 'OTHER_FILE';
    elseif bdIsDirty(name)
        state = 'UNSAVED';
    else
        state = 'LOADED';
    end
end

function [models, order] = addFingerprints(models, names)
% Depth-first: a fingerprint covers the model and everything below it.
    order = zeros(1, 0);
    visited = false(1, numel(models));
    for k = 1:numel(models)
        visit(k);
    end

    function visit(k)
        if visited(k)
            return
        end
        visited(k) = true;
        used = unique(cellfun(@(u) u.name, models{k}.uses, ...
            'UniformOutput', false));
        parts = cell(1, 0);
        for n = 1:numel(used)
            hits = find(strcmp(names, used{n}));
            for h = reshape(hits, 1, [])
                visit(h);
                part = models{h}.fingerprint;
                if isempty(part)  % reference cycle
                    part = models{h}.source;
                end
                parts{end + 1} = part; %#ok<AGROW>
            end
            if isempty(hits)
                parts{end + 1} = used{n}; %#ok<AGROW>
            end
        end
        models{k}.fingerprint = hashBytes(unicode2native( ...
            strjoin([{models{k}.source}, parts], '|'), 'UTF-8'));
        order(end + 1) = k;
    end
end

function models = addUsedBy(models)
    for k = 1:numel(models)
        users = cellfun(@(m) any(cellfun( ...
            @(u) strcmp(u.name, models{k}.name), m.uses)), models);
        models{k}.usedBy = cellfun(@(m) m.name, models(users), ...
            'UniformOutput', false);
    end
end

function m = addState(m, entries)
    if isempty(m.kind)
        m.state = 'UNREADABLE';
        return
    end
    entry = entries(strcmp({entries.file}, m.file));
    if isempty(entry)
        m.state = 'NEW';
    elseif ~strcmp(entry(1).source, m.source)
        m.state = 'CHANGED';
    elseif ~strcmp(entry(1).fingerprint, m.fingerprint)
        m.state = 'DEPENDENCY_CHANGED';
    else
        m.state = 'UNCHANGED';
    end
end

function printScan(scan)
    fprintf('scanProject: %s status=%s models=%d\n', scan.root, ...
        scan.status, numel(scan.models));
    for k = 1:numel(scan.models)
        m = scan.models{k};
        notes = {};
        if ~m.usesKnown
            notes{end + 1} = 'USES_UNKNOWN'; %#ok<AGROW>
        end
        if m.duplicateName
            notes{end + 1} = 'DUPLICATE_NAME'; %#ok<AGROW>
        end
        if any(strcmp(m.session, {'UNSAVED', 'OTHER_FILE'}))
            notes{end + 1} = m.session; %#ok<AGROW>
        end
        missing = m.uses(cellfun(@(u) strcmp(u.location, 'MISSING'), m.uses));
        if ~isempty(missing)
            lost = unique(cellfun(@(u) u.name, missing, ...
                'UniformOutput', false));
            notes{end + 1} = ['MISSING ' strjoin(lost, ',')]; %#ok<AGROW>
        end
        fprintf('  %-18s %-12s %s  source=%s fingerprint=%s  %s\n', ...
            m.state, m.kind, m.file, m.source, m.fingerprint, ...
            strjoin(notes, '; '));
    end
end

function folder = absoluteFolder(folder)
    [ok, attributes] = fileattrib(folder);
    if ~ok || ~attributes.directory
        error('scanProject:notAFolder', 'Not a folder: %s', folder);
    end
    folder = attributes.Name;
end

function text = slashes(text)
    text = strrep(text, '\', '/');
end

function bytes = readBytes(file)
    fid = fopen(file, 'r');
    if fid < 0
        error('scanProject:cannotRead', 'Cannot read %s', file);
    end
    closeFile = onCleanup(@() fclose(fid));
    bytes = fread(fid, Inf, '*uint8');
end

function text = hashBytes(bytes)
% First 12 hex digits of SHA-256: short enough to copy into a summary.
    if usejava('jvm')
        digest = java.security.MessageDigest.getInstance('SHA-256');
        digest.update(bytes(:));
        raw = typecast(digest.digest(), 'uint8');
    elseif ispc
        raw = uint8(System.Security.Cryptography.SHA256.Create() ...
            .ComputeHash(bytes(:)'));
    else
        error('scanProject:noHash', 'SHA-256 needs a MATLAB with Java.');
    end
    text = lower(reshape(dec2hex(raw(1:6), 2)', 1, []));
end
