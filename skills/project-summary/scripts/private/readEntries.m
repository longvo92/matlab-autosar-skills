function [entries, text] = readEntries(file)
%READENTRIES Read the model entries of the summary file.
%   ENTRIES is a struct array with the fields file, source, fingerprint and
%   text. An entry starts at its marker and ends at the next marker or at the
%   next heading of level 1 to 3. TEXT is the whole file. Both are empty when
%   FILE does not exist. The marker is one line:
%     <!-- model file="models/A.slx" source="..." fingerprint="..." -->
    entries = struct('file', {}, 'source', {}, 'fingerprint', {}, 'text', {});
    text = '';
    if ~isfile(file)
        return
    end
    text = strrep(fileread(file, 'Encoding', 'UTF-8'), sprintf('\r\n'), newline);
    [tokens, first, last] = regexp(text, ['<!--\s*model file="([^"]*)" ' ...
        'source="([^"]*)" fingerprint="([^"]*)"\s*-->'], ...
        'tokens', 'start', 'end');
    stops = [first, regexp(text, '^#{1,3} ', 'lineanchors'), numel(text) + 1];
    for k = 1:numel(tokens)
        stop = min(stops(stops > last(k)));
        entries(k) = struct('file', tokens{k}{1}, 'source', tokens{k}{2}, ...
            'fingerprint', tokens{k}{3}, 'text', text(last(k) + 1:stop - 1));
    end
end
