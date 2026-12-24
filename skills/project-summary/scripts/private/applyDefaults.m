function opts = applyDefaults(opts, defaults)
%APPLYDEFAULTS Fill missing options; reject unknown ones.
    unknown = setdiff(fieldnames(opts), fieldnames(defaults));
    if ~isempty(unknown)
        error('projectSummary:unknownOption', 'Unknown option: %s', ...
              strjoin(unknown, ', '));
    end
    names = fieldnames(defaults);
    for k = 1:numel(names)
        if ~isfield(opts, names{k})
            opts.(names{k}) = defaults.(names{k});
        end
    end
end
