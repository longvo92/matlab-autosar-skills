function front = readFrontMatter(file)
%READFRONTMATTER Read "key: value" lines between the leading --- markers.
%   Missing keys are returned as ''.
    front = struct('model', '', 'file', '', 'source', '', 'fingerprint', '');
    text = strrep(fileread(file, 'Encoding', 'UTF-8'), sprintf('\r\n'), newline);
    block = regexp(text, '^\xFEFF?---\n(.*?)\n---(\n|$)', 'tokens', 'once');
    if isempty(block)
        return
    end
    pairs = regexp(block{1}, '^(\w+):[ \t]*(.*?)[ \t]*$', 'tokens', ...
        'lineanchors', 'dotexceptnewline');
    for k = 1:numel(pairs)
        front.(pairs{k}{1}) = pairs{k}{2};
    end
end
