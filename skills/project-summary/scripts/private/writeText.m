function writeText(file, text)
%WRITETEXT Write TEXT as UTF-8.
    fid = fopen(file, 'w', 'n', 'UTF-8');
    if fid < 0
        error('projectSummary:cannotWrite', 'Cannot write %s', file);
    end
    closeFile = onCleanup(@() fclose(fid));
    fprintf(fid, '%s\n', text);
end
