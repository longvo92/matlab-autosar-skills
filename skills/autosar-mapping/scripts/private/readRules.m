function rules = readRules(file)
%READRULES Read and check the rules file.
    texts = {'namingSeverity', 'receiverPortPattern', 'senderPortPattern', ...
             'clientPortPattern', 'serverPortPattern', 'parameterPortPattern', ...
             'interfacePattern', 'runnablePattern', 'irvPattern', ...
             'parameterPattern', 'variablePattern', ...
             'calibrationPattern', 'measurementPattern', 'measurementRole'};
    lists = {'receiverAccessModes', 'senderAccessModes', 'readOnlyPackages'};
    rules = jsondecode(fileread(file));
    difference = setxor(fieldnames(rules), [texts, lists, {'draft'}]);
    if ~isempty(difference)
        error('mapAutosarSwc:rules', 'Missing or unknown rule in %s: %s', ...
              file, strjoin(difference, ', '));
    end
    names = {'interfacePackage', 'receiverPort', 'senderPort', 'clientPort', ...
             'serverPort', 'interface', 'initRunnable', 'periodicRunnable', ...
             'otherRunnable', 'irv', 'receiverAccessMode', 'senderAccessMode'};
    difference = setxor(fieldnames(rules.draft), names);
    if ~isempty(difference)
        error('mapAutosarSwc:rules', 'Missing or unknown draft rule in %s: %s', ...
              file, strjoin(difference, ', '));
    end
    if ~any(strcmp(rules.namingSeverity, {'error', 'warning'}))
        error('mapAutosarSwc:rules', 'namingSeverity must be error or warning.');
    end
    for k = 1:numel(lists)
        value = rules.(lists{k});
        if isempty(value)
            value = {};  % jsondecode turns [] into a double
        elseif ~iscellstr(value)
            error('mapAutosarSwc:rules', '%s must be a list of texts.', lists{k});
        end
        rules.(lists{k}) = reshape(value, 1, []);
    end
end
