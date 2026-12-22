function spec = dataSpec()
%DATASPEC Data mapping template; it matches the model from buildDataSwc.
    root = fileparts(fileparts(mfilename('fullpath')));
    spec = jsondecode(fileread(fullfile(root, 'skills', 'autosar-mapping', ...
        'templates', 'data_mapping_template.json')));
end
