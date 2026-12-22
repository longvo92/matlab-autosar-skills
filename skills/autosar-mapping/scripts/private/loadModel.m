function [name, file, loadedHere] = loadModel(model)
%LOADMODEL Load a model by name or path; refuse a shadowed one.
    [~, name] = fileparts(model);
    loadedHere = ~bdIsLoaded(name);
    if loadedHere
        load_system(model);
    end
    file = get_param(name, 'FileName');
    if isempty(file)
        error('mapAutosarSwc:noFile', 'Model ''%s'' has never been saved.', name);
    end
    if ~loadedHere && any(model == '/' | model == '\' | model == '.')
        wanted = dir(model);
        if isempty(wanted)
            error('mapAutosarSwc:notFound', 'Model not found: %s', model);
        end
        if ~strcmpi(fullfile(wanted(1).folder, wanted(1).name), file)
            error('mapAutosarSwc:shadowed', ...
                'A different model named ''%s'' is already loaded from ''%s''.', ...
                name, file);
        end
    end
end
