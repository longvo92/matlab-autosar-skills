function spec = readMappingSpec(source)
%READMAPPINGSPEC Read and normalize an AUTOSAR mapping specification.
%   SPEC = READMAPPINGSPEC(SOURCE) accepts a .json file, an .xlsx file with the
%   sheets named like the sections below, or a struct. SPEC always has every
%   section as a struct array. Unknown columns, missing required values and an
%   empty specification are errors. See references/mapping-spec.md.

    sections = specSections();
    if isstruct(source)
        raw = source;
    else
        source = char(source);
        [~, ~, ext] = fileparts(source);
        if ~isfile(source)
            error('readMappingSpec:notFound', 'File not found: %s', source);
        end
        switch lower(ext)
            case '.json'
                raw = jsondecode(fileread(source, 'Encoding', 'UTF-8'));
            case '.xlsx'
                raw = readWorkbook(source, sections(:, 1));
            otherwise
                error('readMappingSpec:format', 'Use a .json or .xlsx file.');
        end
    end

    unknown = setdiff(fieldnames(raw), [sections(:, 1); {'schemaVersion'}]);
    if ~isempty(unknown)
        error('readMappingSpec:unknownSection', 'Unknown section: %s', ...
              strjoin(unknown, ', '));
    end
    if isfield(raw, 'schemaVersion') && ~isequal(raw.schemaVersion, 1)
        error('readMappingSpec:version', 'Only schemaVersion 1 is supported.');
    end

    spec = struct();
    total = 0;
    for s = 1:size(sections, 1)
        key = sections{s, 1};
        items = {};
        if isfield(raw, key)
            items = toCells(raw.(key));
        end
        spec.(key) = normalize(items, key, sections{s, 2}, sections{s, 3});
        total = total + numel(items);
    end
    if total == 0
        error('readMappingSpec:empty', 'The specification has no entries.');
    end
    for k = 1:numel(spec.runnables)
        if isempty(spec.runnables(k).symbol)
            spec.runnables(k).symbol = spec.runnables(k).name;
        end
    end
end

function raw = readWorkbook(file, names)
    raw = struct();
    sheets = cellstr(sheetnames(file));
    for k = 1:numel(names)
        hit = strcmpi(sheets, names{k});
        if ~any(hit)
            continue
        end
        cells = readcell(file, 'Sheet', sheets{hit});
        cells(cellfun(@(c) isa(c, 'missing'), cells)) = {''};
        if isempty(cells)
            continue
        end
        header = strtrim(cellfun(@(c) char(string(c)), cells(1, :), ...
                                 'UniformOutput', false));
        items = {};
        for r = 2:size(cells, 1)
            row = cells(r, :);
            if all(cellfun(@isempty, row))
                continue
            end
            item = struct();
            for c = 1:numel(header)
                if ~isempty(header{c})
                    item.(matlab.lang.makeValidName(header{c}, ...
                        'ReplacementStyle', 'hex')) = row{c};
                elseif ~isempty(row{c})
                    error('readMappingSpec:header', ...
                        'Sheet %s has a value below an empty header.', names{k});
                end
            end
            items{end + 1} = item; %#ok<AGROW>
        end
        raw.(names{k}) = items;
    end
end

function items = toCells(value)
    % jsondecode returns a cell array when the objects differ in fields.
    if isempty(value)
        items = {};
    elseif isstruct(value)
        items = num2cell(reshape(value, 1, []));
    elseif iscell(value) && all(cellfun(@isstruct, value(:)))
        items = reshape(value, 1, []);
    else
        error('readMappingSpec:section', 'Each section must be a list of objects.');
    end
end

function out = normalize(items, section, required, optional)
    fields = [required, optional];
    template = cell2struct(repmat({''}, numel(fields), 1), fields, 1);
    out = repmat(template, 1, numel(items));
    for k = 1:numel(items)
        item = items{k};
        where = sprintf('%s(%d)', section, k);
        unknown = setdiff(fieldnames(item), fields);
        if ~isempty(unknown)
            error('readMappingSpec:unknownField', '%s: unknown field %s', ...
                  where, strjoin(unknown, ', '));
        end
        for f = fields
            value = '';
            if isfield(item, f{1})
                value = item.(f{1});
            end
            if strcmp(f{1}, 'periodMs')
                if ~isempty(value) && ~(isnumeric(value) && isscalar(value) && value > 0)
                    error('readMappingSpec:period', ...
                          '%s: periodMs must be a positive number.', where);
                end
            elseif islogical(value) && isscalar(value)
                value = char(string(value));
            elseif isnumeric(value) && ~isempty(value)
                error('readMappingSpec:text', '%s: %s must be text.', where, f{1});
            else
                value = strtrim(char(value));
            end
            if isempty(value) && any(strcmp(required, f{1}))
                error('readMappingSpec:missing', '%s: %s is required.', where, f{1});
            end
            out(k).(f{1}) = value;
        end
    end
end
