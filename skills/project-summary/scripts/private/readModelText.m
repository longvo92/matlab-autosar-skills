function texts = readModelText(file)
%READMODELTEXT Text parts of a model file, without loading the model.
%   For .slx these are the block diagram, system and Stateflow XML files.
    if ~endsWith(file, '.slx', 'IgnoreCase', true)
        texts = {fileread(file)};
        return
    end
    folder = tempname;
    mkdir(folder);
    removeFolder = onCleanup(@() rmdir(folder, 's'));
    parts = unzip(file, folder);
    wanted = regexp(strrep(parts, '\', '/'), ...
        '/simulink/(blockdiagram|stateflow|systems/.+|stateflow/.+)\.xml$', ...
        'once');
    parts = parts(~cellfun(@isempty, wanted));
    texts = cellfun(@(p) fileread(p, 'Encoding', 'UTF-8'), parts, ...
        'UniformOutput', false);
end
