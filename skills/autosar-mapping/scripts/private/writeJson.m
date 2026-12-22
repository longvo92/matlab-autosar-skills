function writeJson(file, data)
%WRITEJSON Write DATA as UTF-8 JSON.
    fid = fopen(file, 'w', 'n', 'UTF-8');
    if fid < 0
        error('mapAutosarSwc:cannotWrite', 'Cannot write %s', file);
    end
    closeFile = onCleanup(@() fclose(fid));
    fprintf(fid, '%s\n', jsonencode(data, 'PrettyPrint', true));
end
