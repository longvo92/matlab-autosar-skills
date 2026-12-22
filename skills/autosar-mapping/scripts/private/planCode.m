function [first, last, issues] = planCode(props, map, spec)
%PLANCODE Plan SwAddrMethods (FIRST, others refer to them) and the
%   component-wide code settings (LAST).
    first = {};
    last = {};
    issues = {};
    paths = reshape(props.find([], 'SwAddrMethod', 'PathType', 'FullyQualified'), 1, []);
    for w = spec.swAddrMethods
        same = paths(strcmp(lastPart(paths), lastPart({w.path})));
        if isempty(same)
            first{end + 1} = makeAction('addSwAddrMethod', w.path, '', w.sectionType); %#ok<*AGROW>
            paths{end + 1} = w.path;
        elseif ~any(strcmp(same, w.path))
            issues{end + 1} = makeIssue('error', 'SWADDRMETHOD_CONFLICT', w.path, ...
                sprintf('The short name is already used by %s.', same{1}));
        elseif ~strcmp(props.get(w.path, 'SectionType'), w.sectionType)
            issues{end + 1} = makeIssue('error', 'SWADDRMETHOD_CONFLICT', w.path, ...
                sprintf('It exists with section type %s.', props.get(w.path, 'SectionType')));
        end
    end

    % mapParameter and others accept unknown SwAddrMethods without an error.
    known = lastPart(paths);
    wanted = {};
    for item = {spec.runnables, spec.parameters, spec.measurements, spec.dataStores}
        wanted = [wanted, {item{1}.swAddrMethod}];
    end
    wanted = [wanted, {spec.runnables.internalDataSwAddrMethod}];
    for name = setdiff(unique(wanted), [known, {''}])
        if ~isempty(name) && ~isempty(name{1})
            issues{end + 1} = makeIssue('error', 'SWADDRMETHOD_NOT_FOUND', name{1}, ...
                sprintf('Known: %s. Add it to swAddrMethods.', strjoin(known, ', ')));
        end
    end

    for w = spec.code
        now = map.getInternalDataPackaging();
        if ~strcmp(now, w.value)
            last{end + 1} = makeAction('setInternalDataPackaging', w.setting, now, w.value);
        end
    end
end
