function closeIfNeeded(name, loadedHere)
%CLOSEIFNEEDED Close a model that this call loaded.
    if loadedHere && bdIsLoaded(name)
        close_system(name, 0);
    end
end
