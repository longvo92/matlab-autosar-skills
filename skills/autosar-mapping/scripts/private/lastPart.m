function names = lastPart(paths)
%LASTPART Short names of AUTOSAR paths as a row cell array.
    names = reshape(regexprep(cellstr(paths), '^.*/', ''), 1, []);
    names(cellfun(@isempty, names)) = [];
end
