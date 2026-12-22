function writeMappingSpec(file, spec)
%WRITEMAPPINGSPEC Write a specification as .json or .xlsx; never overwrite.
    if isfile(file)
        error('mapAutosarSwc:exists', '%s already exists.', file);
    end
    [~, ~, ext] = fileparts(file);
    switch lower(ext)
        case '.json'
            writeJson(file, spec);
        case '.xlsx'
            full = readMappingSpec(spec);
            sections = specSections();
            for s = 1:size(sections, 1)
                key = sections{s, 1};
                items = full.(key);
                cells = fieldnames(items).';
                for k = 1:numel(items)
                    cells(end + 1, :) = struct2cell(items(k)).'; %#ok<AGROW>
                end
                writecell(cells, file, 'Sheet', [upper(key(1)) key(2:end)]);
            end
        otherwise
            error('mapAutosarSwc:format', 'Use a .json or .xlsx file.');
    end
end
