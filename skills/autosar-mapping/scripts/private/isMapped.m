function yes = isMapped(name)
%ISMAPPED True if the model has an AUTOSAR component mapping.
    yes = true;
    try
        autosar.api.getSimulinkMapping(name).find('Inports');
    catch err
        if ~strcmp(err.identifier, ...
                   'Simulink:Engine:RTWCGAutosarEmptyConfigurationError')
            if strcmp(get_param(name, 'SystemTargetFile'), 'autosar.tlc')
                rethrow(err);
            end
        end
        yes = false;
    end
end
